import 'dart:convert';
import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/announcement_parser.dart';
import '../connector.dart';

class GmailSyncResult {
  const GmailSyncResult({
    required this.payload,
    required this.newChangeEvents,
    required this.seenIds,
    required this.checkedEpoch,
  });

  final SyncPayload payload;
  final List<ChangeEvent> newChangeEvents;
  final List<String> seenIds;
  final int checkedEpoch;
}

/// Clean Gmail REST API v1 academic scanner.
///
/// Mirrors the high-signal incremental strategy from `poll_gmail.py`:
/// - `after:<lastEpoch - 300>` overlap window + bounded `seenIds` (500)
/// - Drops self-sent messages and non-university promotions/social mail
/// - Strips quoted reply chains before feeding into [AnnouncementParser]
class GmailClient {
  GmailClient({Dio? dio, AnnouncementParser? parser})
    : _dio = dio ??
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

    final query =
        'after:$sinceEpoch (quiz OR exam OR midterm OR final OR assignment OR lab OR makeup OR rescheduled OR moodle OR e-learning)';

    final errors = <String>[];
    final messageIds = <String>[];
    try {
      final listRes = await _dio.get<Map<String, dynamic>>(
        '/messages',
        queryParameters: {'q': query, 'maxResults': 50},
        options: _auth(accessToken),
      );
      final msgs = (listRes.data?['messages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>();
      for (final m in msgs) {
        final id = m['id']?.toString();
        if (id != null && id.isNotEmpty) messageIds.add(id);
      }
    } catch (e) {
      errors.add('Gmail list failed: $e');
      return GmailSyncResult(
        payload: SyncPayload(errors: errors),
        newChangeEvents: const [],
        seenIds: previousSeenIds,
        checkedEpoch: nowEpoch,
      );
    }

    final seenSet = previousSeenIds.toSet();
    final fetchedEmails = <RawEmail>[];
    final changeEvents = <ChangeEvent>[];
    final staffEmails = schedule.courses
        .map((c) => c.instructorEmail?.toLowerCase())
        .whereType<String>()
        .toSet();

    for (final id in messageIds) {
      try {
        final msgRes = await _dio.get<Map<String, dynamic>>(
          '/messages/$id',
          queryParameters: {'format': 'full'},
          options: _auth(accessToken),
        );
        final msg = msgRes.data;
        if (msg == null) continue;
        final labels = (msg['labelIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toSet();
        final payload = msg['payload'] as Map<String, dynamic>? ?? const {};
        final headers = _extractHeaders(payload);
        final from = headers['from'] ?? '';
        final subject = headers['subject'] ?? '(No Subject)';
        final date = headers['date'] ?? '';

        if (studentEmail != null &&
            from.toLowerCase().contains(studentEmail.toLowerCase())) {
          continue;
        }
        final isUniOrStaff = (universityDomain != null &&
                from.toLowerCase().contains(universityDomain.toLowerCase())) ||
            staffEmails.any((s) => from.toLowerCase().contains(s));
        final isPromo = labels.contains('CATEGORY_PROMOTIONS') ||
            labels.contains('CATEGORY_SOCIAL');
        if (isPromo && !isUniOrStaff) continue;

        final body = _stripQuotedReply(_extractBody(payload));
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
              summary: 'From ${_shortSender(from)}',
              detail: body.length > 320 ? '${body.substring(0, 320)}…' : body,
              entityId: 'gmail:$id',
              detectedAtIso: nowUtc.toUtc().toIso8601String(),
            ),
          );
        }
      } catch (e) {
        errors.add('Gmail msg $id: $e');
      }
    }

    final parsed = _parser.parseBatch(
      fetchedEmails,
      schedule: schedule,
      refDate: nowUtc.toLocal(),
    );

    final nextSeen = <String>{...previousSeenIds, ...messageIds}.toList();
    final boundedSeen =
        nextSeen.length > 500 ? nextSeen.sublist(nextSeen.length - 500) : nextSeen;

    return GmailSyncResult(
      payload: SyncPayload(
        assessments: parsed.assessments,
        errors: errors,
      ),
      newChangeEvents: changeEvents,
      seenIds: boundedSeen,
      checkedEpoch: nowEpoch,
    );
  }

  Options _auth(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});

  Map<String, String> _extractHeaders(Map<String, dynamic> payload) {
    final map = <String, String>{};
    final list = (payload['headers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    for (final h in list) {
      final k = h['name']?.toString().toLowerCase();
      final v = h['value']?.toString();
      if (k != null && v != null) map[k] = v;
    }
    return map;
  }

  String _extractBody(Map<String, dynamic> payload) {
    String? plain;
    String? html;

    void walk(Map<String, dynamic> part) {
      final mime = part['mimeType']?.toString().toLowerCase() ?? '';
      final bodyData = (part['body'] as Map<String, dynamic>?)?['data']?.toString();
      if (bodyData != null && bodyData.isNotEmpty) {
        final decoded = _decodeBase64Url(bodyData);
        if (mime == 'text/plain' && plain == null) plain = decoded;
        if (mime == 'text/html' && html == null) html = decoded;
      }
      final parts = (part['parts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>();
      for (final p in parts) {
        walk(p);
      }
    }

    walk(payload);
    if (plain != null && plain!.trim().isNotEmpty) return plain!;
    if (html != null && html!.trim().isNotEmpty) return html!;
    return '';
  }

  String _decodeBase64Url(String raw) {
    final normalized = base64Url.normalize(raw.replaceAll('-', '+').replaceAll('_', '/'));
    try {
      return utf8.decode(base64Decode(normalized), allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  static String _stripQuotedReply(String body) {
    final lines = body.replaceAll('\r\n', '\n').split('\n');
    final out = <String>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('-----Original Message-----') ||
          RegExp(r'^On .+ wrote:$').hasMatch(trimmed)) {
        break;
      }
      if (trimmed.startsWith('>')) continue;
      out.add(line);
    }
    return out.join('\n').trim();
  }

  static String _shortSender(String from) {
    final idx = from.indexOf('<');
    return (idx > 0 ? from.substring(0, idx) : from).replaceAll('"', '').trim();
  }
}
