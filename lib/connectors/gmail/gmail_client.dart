import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'gmail_history_cursor.dart';
import 'gmail_message_filter.dart';
import 'gmail_sync_helpers.dart';

class GmailSyncResult {
  const GmailSyncResult({
    required this.payload,
    required this.newChangeEvents,
    required this.seenIds,
    required this.checkedEpoch,
    this.historyId,
    this.errorKind = ConnectorErrorKind.none,
    this.advanceCursor = true,
  });

  final SyncPayload payload;
  final List<ChangeEvent> newChangeEvents;
  final List<String> seenIds;
  final int checkedEpoch;
  final String? historyId;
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
    String? lastHistoryId,
    List<String> previousSeenIds = const [],
    bool isBaseline = false,
    bool useBatchApi = true,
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
    final authOpts = _auth(accessToken);
    final messageIds = <String>[];
    String? latestHistoryId;
    var usedHistory = false;

    if (!isBaseline && lastHistoryId != null && lastHistoryId.isNotEmpty) {
      final hist = await GmailHistoryCursor.listHistoryAdded(
        dio: _dio,
        startHistoryId: lastHistoryId,
        authOptions: authOpts,
        cancelToken: cancelToken,
      );
      if (hist.errorKind != ConnectorErrorKind.none) {
        return _earlyFail(hist.errorKind, previousSeenIds, lastCheckedEpoch ?? nowEpoch, historyId: lastHistoryId);
      }
      if (!hist.fallbackToSearch) {
        usedHistory = true;
        messageIds.addAll(hist.messageIds);
        latestHistoryId = GmailHistoryCursor.maxHistoryId(lastHistoryId, hist.historyId);
      }
    }

    if (!usedHistory) {
      final sinceEpoch = lastCheckedEpoch != null
          ? (lastCheckedEpoch - 300).clamp(0, nowEpoch)
          : nowEpoch - (60 * 86400);
      final query = GmailMessageFilter.buildAcademicQuery(sinceEpoch: sinceEpoch, schedule: schedule);
      try {
        messageIds.addAll(await GmailHistoryCursor.listMessagesPaginated(
          dio: _dio, query: query, authOptions: authOpts, cancelToken: cancelToken,
        ));
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) rethrow;
        return _earlyFail(GmailSyncHelpers.classifyError(e), previousSeenIds, lastCheckedEpoch ?? nowEpoch, historyId: lastHistoryId);
      } catch (e) {
        return _earlyFail(GmailSyncHelpers.classifyError(e), previousSeenIds, lastCheckedEpoch ?? nowEpoch, historyId: lastHistoryId);
      }
    }

    checkCancel();
    final seenSet = previousSeenIds.toSet();
    final unseenIds = <String>[];
    final unseenDedupe = <String>{};
    for (final id in messageIds) {
      if (!seenSet.contains(id) && unseenDedupe.add(id)) unseenIds.add(id);
    }

    final batch = await GmailSyncHelpers.fetchMessagesOptimized(
      dio: _dio,
      messageIds: unseenIds,
      authOptions: authOpts,
      useBatchApi: useBatchApi,
      cancelToken: cancelToken,
    );
    checkCancel();
    if (batch.abortKind == ConnectorErrorKind.authExpired) {
      return _earlyFail(ConnectorErrorKind.authExpired, previousSeenIds, lastCheckedEpoch ?? nowEpoch, historyId: lastHistoryId);
    }

    final fetchedEmails = <RawEmail>[];
    final changeEvents = <ChangeEvent>[];
    final processedIds = <String>[];
    final threadUrlById = <String, String>{};
    final staffEmails = schedule.courses
        .map((c) => c.instructorEmail?.toLowerCase())
        .whereType<String>()
        .toSet();

    for (var i = 0; i < unseenIds.length; i++) {
      final msg = batch.messages[i];
      if (msg == null) continue;
      final id = unseenIds[i];
      processedIds.add(id);
      latestHistoryId = GmailHistoryCursor.maxHistoryId(latestHistoryId, msg['historyId']?.toString());

      final threadId = msg['threadId']?.toString() ?? id;
      final labels = (msg['labelIds'] as List<dynamic>? ?? const []).map((e) => e.toString()).toSet();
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

      final body = GmailMessageFilter.stripQuotedReply(GmailMessageFilter.extractBody(payload));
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
      fetchedEmails.add(RawEmail(
        id: id,
        subject: subject,
        from: from,
        date: date,
        body: body,
        snippet: msg['snippet']?.toString(),
      ));

      if (!isBaseline && isUniOrStaff) {
        changeEvents.add(ChangeEvent(
          id: 'chg:gmail:$id',
          kind: ChangeKind.professorEmail,
          title: subject,
          summary: 'From ${GmailMessageFilter.shortSender(from)}',
          detail: body.length > 320 ? '${body.substring(0, 320)}…' : body,
          entityId: 'gmail:$id',
          detectedAtIso: nowUtc.toUtc().toIso8601String(),
        ));
      }
    }

    final parsed = _parser.parseBatch(fetchedEmails, schedule: schedule, refDate: nowUtc.toLocal());
    final enriched = [for (final a in parsed.assessments) _attachThreadUrl(a, threadUrlById)];

    final nextSeen = <String>{...previousSeenIds, ...processedIds}.toList();
    final boundedSeen = nextSeen.length > 500 ? nextSeen.sublist(nextSeen.length - 500) : nextSeen;
    final canAdvance = batch.errors.isEmpty && batch.abortKind == ConnectorErrorKind.none;

    if (canAdvance && latestHistoryId == null) {
      latestHistoryId = await GmailHistoryCursor.fetchProfileHistoryId(
        dio: _dio, authOptions: authOpts, cancelToken: cancelToken,
      );
    }

    return GmailSyncResult(
      payload: SyncPayload(assessments: enriched, errors: batch.errors, errorKind: batch.abortKind),
      newChangeEvents: changeEvents,
      seenIds: boundedSeen,
      checkedEpoch: canAdvance ? nowEpoch : (lastCheckedEpoch ?? nowEpoch),
      historyId: canAdvance ? (latestHistoryId ?? lastHistoryId) : lastHistoryId,
      errorKind: batch.abortKind,
      advanceCursor: canAdvance,
    );
  }

  GmailSyncResult _earlyFail(
    ConnectorErrorKind kind,
    List<String> previousSeenIds,
    int checkedEpoch, {
    String? historyId,
  }) => GmailSyncResult(
    payload: SyncPayload(
      errors: [GmailSyncHelpers.friendlyError(kind, isMessageLevel: false)],
      errorKind: kind,
    ),
    newChangeEvents: const [],
    seenIds: previousSeenIds,
    checkedEpoch: checkedEpoch,
    historyId: historyId,
    errorKind: kind,
    advanceCursor: false,
  );

  Assessment _attachThreadUrl(Assessment a, Map<String, String> urls) {
    if (a.sourceUrl != null && a.sourceUrl!.isNotEmpty) return a;
    var url = urls[a.id];
    if (url == null) {
      final colonIdx = a.id.lastIndexOf(':');
      if (colonIdx >= 0 && colonIdx + 1 < a.id.length) {
        url = urls[a.id.substring(colonIdx + 1)];
      }
    }
    return url != null ? a.copyWith(sourceUrl: url) : a;
  }

  Options _auth(String token) => Options(headers: {'Authorization': 'Bearer $token'});
}
