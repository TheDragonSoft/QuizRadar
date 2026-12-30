import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'gmail_message_filter.dart';
import 'gmail_sync_helpers.dart';

class GmailSyncResult {
  const GmailSyncResult({
    required this.payload,
    required this.newChangeEvents,
    required this.seenIds,
    required this.checkedEpoch,
    this.errorKind = ConnectorErrorKind.none,
    this.advanceCursor = true,
  });

  final SyncPayload payload;
  final List<ChangeEvent> newChangeEvents;
  final List<String> seenIds;
  final int checkedEpoch;
  final ConnectorErrorKind errorKind;
  final bool advanceCursor;

  bool get isAuthExpired =>
      errorKind == ConnectorErrorKind.authExpired ||
      errorKind == ConnectorErrorKind.invalidToken ||
      payload.isAuthExpired;
}

/// Resilient Gmail REST API v1 academic scanner (`UC-06.1`–`06.3`).
class GmailClient {
  GmailClient({Dio? dio, AnnouncementParser? parser})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://gmail.googleapis.com/gmail/v1/users/me',
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 20),
            ),
          ),
      _parser = parser ?? const AnnouncementParser();

  final Dio _dio;
  final AnnouncementParser _parser;

  Future<String?> fetchProfileEmail(
    String accessToken, {
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/profile',
      options: _auth(accessToken),
      cancelToken: cancelToken,
    );
    return res.data?['emailAddress'] as String?;
  }

  Future<GmailSyncResult> syncAcademic({
    required String accessToken,
    required ScheduleData schedule,
    required DateTime nowUtc,
    String? studentEmail,
    String? universityDomain,
    int? lastCheckedEpoch,
    List<String> previousSeenIds = const [],
    bool isBaseline = false,
    CancelToken? cancelToken,
  }) async {
    void checkCancel() {
      if (cancelToken?.isCancelled ?? false) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: '/messages'),
          reason: 'Gmail sync cancelled',
        );
      }
    }

    checkCancel();
    final nowEpoch = nowUtc.millisecondsSinceEpoch ~/ 1000;
    final sinceEpoch = lastCheckedEpoch != null
        ? (lastCheckedEpoch - 300).clamp(0, nowEpoch)
        : nowEpoch - (60 * 86400);

    final query = GmailMessageFilter.buildAcademicQuery(
      sinceEpoch: sinceEpoch,
      schedule: schedule,
    );

    final messageIds = <String>[];
    try {
      final listRes = await _dio.get<Map<String, dynamic>>(
        '/messages',
        queryParameters: {'q': query, 'maxResults': 50},
        options: _auth(accessToken),
        cancelToken: cancelToken,
      );
      for (final m in (listRes.data?['messages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final id = m['id']?.toString();
        if (id != null && id.isNotEmpty) messageIds.add(id);
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      final kind = GmailSyncHelpers.classifyError(e);
      return _earlyFail(kind, previousSeenIds, lastCheckedEpoch ?? nowEpoch);
    } catch (e) {
      final kind = GmailSyncHelpers.classifyError(e);
      return _earlyFail(kind, previousSeenIds, lastCheckedEpoch ?? nowEpoch);
    }

    checkCancel();
    final batch = await GmailSyncHelpers.fetchMessagesBounded(
      dio: _dio,
      messageIds: messageIds,
      authOptions: _auth(accessToken),
      cancelToken: cancelToken,
    );
    checkCancel();
    if (batch.abortKind == ConnectorErrorKind.authExpired) {
      return _earlyFail(
        ConnectorErrorKind.authExpired,
        previousSeenIds,
        lastCheckedEpoch ?? nowEpoch,
      );
    }

    final seenSet = previousSeenIds.toSet();
    final fetchedEmails = <RawEmail>[];
    final changeEvents = <ChangeEvent>[];
    final processedIds = <String>[];
    final threadUrlById = <String, String>{};
    final staffEmails = schedule.courses
        .map((c) => c.instructorEmail?.toLowerCase())
        .whereType<String>()
        .toSet();

    for (var i = 0; i < messageIds.length; i++) {
      final msg = batch.messages[i];
      if (msg == null) continue;
      final id = messageIds[i];
      processedIds.add(id);

      final threadId = msg['threadId']?.toString() ?? id;
      final labels = (msg['labelIds'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final payload = msg['payload'] as Map<String, dynamic>? ?? const {};
      final headers = GmailMessageFilter.extractHeaders(payload);
      final from = headers['from'] ?? '';
      final subject = headers['subject'] ?? '(No Subject)';
      final date = headers['date'] ?? '';

      final isUniOrStaff =
          (universityDomain != null &&
              universityDomain.isNotEmpty &&
              from.toLowerCase().contains(universityDomain.toLowerCase())) ||
          staffEmails.any((s) => from.toLowerCase().contains(s));

      final body = GmailMessageFilter.stripQuotedReply(
        GmailMessageFilter.extractBody(payload),
      );
      if (GmailMessageFilter.shouldDropMessage(
        from: from,
        subject: subject,
        body: body,
        labels: labels,
        isUniOrStaff: isUniOrStaff,
        studentEmail: studentEmail,
      )) {
        continue;
      }

      threadUrlById[id] = 'https://mail.google.com/mail/u/0/#inbox/$threadId';
      fetchedEmails.add(
        RawEmail(
          id: id,
          subject: subject,
          from: from,
          date: date,
          body: body,
          snippet: msg['snippet']?.toString(),
        ),
      );

      if (!isBaseline && !seenSet.contains(id) && isUniOrStaff) {
        changeEvents.add(
          ChangeEvent(
            id: 'chg:gmail:$id',
            kind: ChangeKind.professorEmail,
            title: subject,
            summary: 'From ${GmailMessageFilter.shortSender(from)}',
            detail: body.length > 320 ? '${body.substring(0, 320)}…' : body,
            entityId: 'gmail:$id',
            detectedAtIso: nowUtc.toUtc().toIso8601String(),
          ),
        );
      }
    }

    final parsed = await _parser.parseBatchAsync(
      fetchedEmails,
      schedule: schedule,
      refDate: nowUtc.toLocal(),
    );
    final enriched = [
      for (final a in parsed.assessments) _attachThreadUrl(a, threadUrlById),
    ];

    final nextSeen = <String>{...previousSeenIds, ...processedIds}.toList();
    final boundedSeen = nextSeen.length > 500
        ? nextSeen.sublist(nextSeen.length - 500)
        : nextSeen;
    final canAdvance =
        batch.errors.isEmpty && batch.abortKind == ConnectorErrorKind.none;

    return GmailSyncResult(
      payload: SyncPayload(
        assessments: enriched,
        errors: batch.errors,
        errorKind: batch.abortKind,
      ),
      newChangeEvents: changeEvents,
      seenIds: boundedSeen,
      checkedEpoch: canAdvance ? nowEpoch : (lastCheckedEpoch ?? nowEpoch),
      errorKind: batch.abortKind,
      advanceCursor: canAdvance,
    );
  }

  GmailSyncResult _earlyFail(
    ConnectorErrorKind kind,
    List<String> previousSeenIds,
    int checkedEpoch,
  ) => GmailSyncResult(
    payload: SyncPayload(
      errors: [GmailSyncHelpers.friendlyError(kind, isMessageLevel: false)],
      errorKind: kind,
    ),
    newChangeEvents: const [],
    seenIds: previousSeenIds,
    checkedEpoch: checkedEpoch,
    errorKind: kind,
    advanceCursor: false,
  );

  Assessment _attachThreadUrl(Assessment a, Map<String, String> urls) {
    if (a.sourceUrl != null && a.sourceUrl!.isNotEmpty) return a;
    for (final e in urls.entries) {
      if (a.id.contains(e.key)) return a.copyWith(sourceUrl: e.value);
    }
    return a;
  }

  Options _auth(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});
}
