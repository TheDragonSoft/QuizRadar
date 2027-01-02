import 'dart:convert';

import '../../core/models/models.dart';

/// Pure HTML sanitizer, bilingual reply-chain isolator, and academic filter
/// for Gmail messages (`UC-06.3`).
class GmailMessageFilter {
  static final _scriptStyleRe = RegExp(
    r'<(script|style|head)[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final _blockBreakRe = RegExp(
    r'</?(p|div|br|li|tr|h[1-6]|blockquote)\b[^>]*>',
    caseSensitive: false,
  );
  static final _tagRe = RegExp(r'<[^>]+>');

  static final _replyStartPatterns = <RegExp>[
    RegExp(r'^-{2,}\s*Original Message\s*-{2,}$', caseSensitive: false),
    RegExp(r'^-{2,}\s*Forwarded message\s*-{2,}$', caseSensitive: false),
    RegExp(r'^-{2,}\s*الرسالة الأصلية\s*-{2,}$'),
    RegExp(r'^On .+ wrote:\s*$', caseSensitive: false),
    RegExp(r'^في .+ كتب .+:\s*$'),
    RegExp(r'^_{8,}$'),
    RegExp(r'^Begin forwarded message:\s*$', caseSensitive: false),
  ];

  static final _outlookHeaderRe = RegExp(
    r'^(From|Sent|To|Subject|Date|من|تاريخ|إلى|الموضوع):\s+.+$',
    caseSensitive: false,
  );
  static final _outlookFromRe = RegExp(
    r'^(From|من):\s+.+$',
    caseSensitive: false,
  );
  static final _courseCodeRe = RegExp(r'^[A-Za-z]{2,5}\d{3,4}[A-Za-z]?$');
  static final _horizontalSpaceRe = RegExp(r'[ \t]+');

  static final _promoNoiseRe = RegExp(
    r'\b(unsubscribe|view in browser|black friday|promo code|limited time offer|newsletter|linkedin job alert)\b',
    caseSensitive: false,
  );

  static final _academicRescueRe = RegExp(
    r'(\b(quiz|exam|midterm|final|assignment|deadline|lab|viva|rescheduled|cancelled|postponed|moodle)\b|كويز|امتحان|اختبار|ميدتيرم|فاينل|تسليم|تأجيل|إلغاء|معمل)',
    caseSensitive: false,
  );

  /// Builds a targeted bilingual Gmail search query incorporating active
  /// course codes and instructor emails (`UC-06.3` Step 2).
  static String buildAcademicQuery({
    required int sinceEpoch,
    required ScheduleData schedule,
  }) {
    const coreKeywords =
        'quiz OR exam OR midterm OR final OR assignment OR lab OR makeup OR rescheduled OR cancelled OR moodle OR "كويز" OR "امتحان" OR "اختبار" OR "تسليم" OR "تأجيل"';

    final extraTerms = <String>[];
    for (final c in schedule.courses.take(8)) {
      final email = c.instructorEmail?.trim();
      if (email != null && email.contains('@')) {
        extraTerms.add('from:$email');
      }
      final code = c.id.trim();
      if (_courseCodeRe.hasMatch(code)) {
        extraTerms.add(code);
      }
    }
    final combined = extraTerms.isEmpty
        ? coreKeywords
        : '$coreKeywords OR ${extraTerms.join(' OR ')}';
    return 'after:$sinceEpoch ($combined)';
  }

  /// Strips quoted reply chains in English, Arabic, Outlook, Gmail, and Apple Mail
  /// so prior announcements in a thread are never re-extracted as new assessments.
  static String stripQuotedReply(String body) {
    final normalized = body.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final out = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (_replyStartPatterns.any((p) => p.hasMatch(trimmed))) {
        break;
      }
      // Outlook-style reply header block: "From: ..." followed closely by "Sent:/Date:/To:"
      if (out.isNotEmpty &&
          _outlookFromRe.hasMatch(trimmed) &&
          i + 1 < lines.length &&
          _outlookHeaderRe.hasMatch(lines[i + 1].trim())) {
        break;
      }
      // Multi-line Gmail attribution ("On Tue, Oct 12, 2026 at 10:00 AM\nDr. X wrote:")
      if (trimmed.startsWith('On ') &&
          i + 1 < lines.length &&
          lines[i + 1].trim().endsWith('wrote:')) {
        break;
      }
      if (trimmed.startsWith('>')) continue;
      out.add(lines[i]);
    }
    return out.join('\n').trim();
  }

  /// Converts HTML email bodies into clean plain text while preserving line breaks.
  static String htmlToPlainText(String html) {
    final stripped = html
        .replaceAll(_scriptStyleRe, ' ')
        .replaceAll(_blockBreakRe, '\n')
        .replaceAll(_tagRe, ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'");
    return stripped
        .split('\n')
        .map((l) => l.replaceAll(_horizontalSpaceRe, ' ').trim())
        .where((l) => l.isNotEmpty)
        .join('\n');
  }

  /// Returns true when a message should be dropped before parsing.
  static bool shouldDropMessage({
    required String from,
    required String subject,
    required String body,
    required Set<String> labels,
    required bool isUniOrStaff,
    String? studentEmail,
  }) {
    if (studentEmail != null &&
        studentEmail.isNotEmpty &&
        from.toLowerCase().contains(studentEmail.toLowerCase())) {
      return true;
    }
    final isPromo =
        labels.contains('CATEGORY_PROMOTIONS') ||
        labels.contains('CATEGORY_SOCIAL') ||
        labels.contains('SPAM') ||
        labels.contains('TRASH');
    if (isPromo && !isUniOrStaff) return true;

    if (!isUniOrStaff &&
        _promoNoiseRe.hasMatch('$subject $body') &&
        !_academicRescueRe.hasMatch('$subject $body')) {
      return true;
    }
    return false;
  }

  static String shortSender(String from) {
    final idx = from.indexOf('<');
    return (idx > 0 ? from.substring(0, idx) : from).replaceAll('"', '').trim();
  }

  static Map<String, String> extractHeaders(Map<String, dynamic> payload) {
    final map = <String, String>{};
    for (final h in (payload['headers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()) {
      final k = h['name']?.toString().toLowerCase();
      final v = h['value']?.toString();
      if (k != null && v != null) map[k] = v;
    }
    return map;
  }

  static String extractBody(Map<String, dynamic> payload) {
    String? plain;
    String? html;
    void walk(Map<String, dynamic> part) {
      final mime = part['mimeType']?.toString().toLowerCase() ?? '';
      final bodyData = (part['body'] as Map<String, dynamic>?)?['data']
          ?.toString();
      if (bodyData != null && bodyData.isNotEmpty) {
        final decoded = decodeBase64Url(bodyData);
        if (mime == 'text/plain' && plain == null) plain = decoded;
        if (mime == 'text/html' && html == null) html = decoded;
      }
      for (final p in (part['parts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        walk(p);
      }
    }

    walk(payload);
    if (plain != null && plain!.trim().isNotEmpty) return plain!;
    if (html != null && html!.trim().isNotEmpty) return htmlToPlainText(html!);
    return '';
  }

  static String decodeBase64Url(String raw) {
    final normalized = base64Url.normalize(
      raw.replaceAll('-', '+').replaceAll('_', '/'),
    );
    try {
      return utf8.decode(base64Decode(normalized), allowMalformed: true);
    } catch (_) {
      return '';
    }
  }
}
