import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';
import 'gmail_message_filter.dart';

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
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
            ),
          ),
      _parser = parser ?? const AnnouncementParser();

  final Dio _dio;
  final AnnouncementParser _parser;

  Future<String?> fetchProfileEmail(String accessToken) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/profile',
      options: _auth(accessToken),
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
  }) async {
    final nowEpoch = nowUtc.millisecondsSinceEpoch ~/ 1000;
    final sinceEpoch = lastCheckedEpoch != null
        ? (lastCheckedEpoch - 300).clamp(0, nowEpoch)
        : nowEpoch - (60 * 86400);

    final query = GmailMessageFilter.buildAcademicQuery(
      sinceEpoch: sinceEpoch,
      schedule: schedule,
    );

    final errors = <String>[];
    final messageIds = <String>[];
    try {
      final listRes = await _dio.get<Map<String, dynamic>>(
        '/messages',
        queryParameters: {'q': query, 'maxResults': 50},
        options: _auth(accessToken),
      );
      for (final m in (listRes.data?['messages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final id = m['id']?.toString();
        if (id != null && id.isNotEmpty) messageIds.add(id);
      }
    } catch (e) {
      final kind = _classifyError(e);
      return GmailSyncResult(
        payload: SyncPayload(
          errors: [_friendlyError(kind, isMessageLevel: false)],
          errorKind: kind,
        ),
        newChangeEvents: const [],
        seenIds: previousSeenIds,
        checkedEpoch: lastCheckedEpoch ?? nowEpoch,
        errorKind: kind,
        advanceCursor: false,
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

    var abortKind = ConnectorErrorKind.none;
    for (final id in messageIds) {
      try {
        final msgRes = await _dio.get<Map<String, dynamic>>(
          '/messages/$id',
          queryParameters: {'format': 'full'},
          options: _auth(accessToken),
        );
        final msg = msgRes.data;
        if (msg == null) continue;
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
      } catch (e) {
        final kind = _classifyError(e);
        if (kind == ConnectorErrorKind.authExpired) {
          return GmailSyncResult(
            payload: SyncPayload(
              errors: [_friendlyError(kind, isMessageLevel: false)],
              errorKind: kind,
            ),
            newChangeEvents: const [],
            seenIds: previousSeenIds,
            checkedEpoch: lastCheckedEpoch ?? nowEpoch,
            errorKind: kind,
            advanceCursor: false,
          );
        }
        if (kind == ConnectorErrorKind.rateLimited) {
          abortKind = kind;
          errors.add(
            'Gmail rate limit reached; remaining messages will retry next sync.',
          );
          break;
        }
        errors.add(_friendlyError(kind, isMessageLevel: true));
      }
    }

    final parsed = _parser.parseBatch(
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
    final canAdvance = errors.isEmpty && abortKind == ConnectorErrorKind.none;

    return GmailSyncResult(
      payload: SyncPayload(
        assessments: enriched,
        errors: errors,
        errorKind: abortKind,
      ),
      newChangeEvents: changeEvents,
      seenIds: boundedSeen,
      checkedEpoch: canAdvance ? nowEpoch : (lastCheckedEpoch ?? nowEpoch),
      errorKind: abortKind,
      advanceCursor: canAdvance,
    );
  }

  Assessment _attachThreadUrl(Assessment a, Map<String, String> urls) {
    if (a.sourceUrl != null && a.sourceUrl!.isNotEmpty) return a;
    for (final e in urls.entries) {
      if (a.id.contains(e.key)) return a.copyWith(sourceUrl: e.value);
    }
    return a;
  }

  ConnectorErrorKind _classifyError(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403) return ConnectorErrorKind.authExpired;
      if (status == 429) return ConnectorErrorKind.rateLimited;
      final body = error.response?.data?.toString().toLowerCase() ?? '';
      if (body.contains('invalid_grant') || body.contains('invalid credentials')) {
        return ConnectorErrorKind.authExpired;
      }
      if (error.error is SocketException ||
          error.type == DioExceptionType.connectionError) {
        return ConnectorErrorKind.offline;
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.badCertificate) {
        return ConnectorErrorKind.tlsOrNetwork;
      }
    }
    return ConnectorErrorKind.transient;
  }

  String _friendlyError(
    ConnectorErrorKind kind, {
    required bool isMessageLevel,
  }) => switch (kind) {
    ConnectorErrorKind.authExpired =>
      'Google session expired. Reconnect in Settings.',
    ConnectorErrorKind.rateLimited =>
      'Gmail rate limit reached. Sync will retry automatically.',
    ConnectorErrorKind.offline => 'No network connection while reaching Gmail.',
    ConnectorErrorKind.tlsOrNetwork =>
      'Could not reach Gmail securely or the connection timed out. Try again shortly.',
    _ => isMessageLevel
        ? 'Could not read one Gmail message. Sync will retry next time.'
        : 'Could not load Gmail messages. Try syncing again.',
  };

  Options _auth(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});
}
