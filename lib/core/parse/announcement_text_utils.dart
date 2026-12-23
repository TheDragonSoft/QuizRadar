/// Pure text-sanitization, forwarded-header stripping, topic extraction,
/// and email-date helpers for `AnnouncementParser`.
class AnnouncementTextUtils {
  static const int maxTopics = 32;

  static final _months = <String, int>{
    'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3,
    'apr': 4, 'april': 4, 'may': 5, 'jun': 6, 'june': 6, 'jul': 7, 'july': 7,
    'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9,
    'oct': 10, 'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
  };

  static List<String> extractTopics(String cleanBody, String fallbackTitle) {
    final topics = <String>[];
    final lines = cleanBody.split('\n');
    var inBlock = false;
    for (var i = 0; i < lines.length; i++) {
      final raw = lines[i].trim();
      if (raw.isEmpty) {
        if (topics.isNotEmpty) inBlock = false;
        continue;
      }
      final inline = RegExp(
        r'^(?:topics?\s*(?:covered|included)?|.*covers)\s*:\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(raw);
      if (inline != null) {
        for (final part in inline.group(1)!.trim().split(
          RegExp(r'\s*,\s*and\s+|\s*,\s*|\s+and\s+', caseSensitive: false),
        )) {
          final c = _sanitizeTopic(part);
          if (c != null) topics.add(c);
        }
        inBlock = true;
        continue;
      }
      if (RegExp(r'^topics?\b.*:?$', caseSensitive: false).hasMatch(raw)) {
        inBlock = true;
        continue;
      }
      if (inBlock && RegExp(r'^[-•*]\s+').hasMatch(raw)) {
        var text = raw.replaceFirst(RegExp(r'^[-•*]\s+'), '');
        while (i + 1 < lines.length &&
            lines[i + 1].startsWith('  ') &&
            !lines[i + 1].trim().startsWith('-')) {
          text = '$text ${lines[++i].trim()}';
        }
        final c = _sanitizeTopic(text);
        if (c != null) topics.add(c);
      }
    }
    final deduped = topics.take(maxTopics).toList();
    return deduped.isEmpty ? [fallbackTitle] : deduped;
  }

  static String? _sanitizeTopic(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'\*\*|__|`|✨|🚀|📝|📌|✅'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.length < 2) return null;
    if (RegExp(
      r'^(please\s+|you are allowed|bring your|no calculators|late students|make sure)',
      caseSensitive: false,
    ).hasMatch(cleaned)) {
      return null;
    }
    return cleaned;
  }

  static List<String> extractWarnings(String text) =>
      RegExp(r'\b(print|printed).{0,25}template\b', caseSensitive: false).hasMatch(text)
          ? ['Bring printed quiz template']
          : const [];

  static String? extractLmsUrl(String raw) =>
      RegExp(r'''href=["'](https?://[^"'\s]+(?:quiz|assign|moodle|lms|e-learning)[^"'\s]*)["']''',
              caseSensitive: false)
          .firstMatch(raw)
          ?.group(1) ??
      RegExp(r'https?://[^\s<>"]+(?:mod/quiz|mod/assign|e-learning|lms)[^\s<>"]*',
              caseSensitive: false)
          .firstMatch(raw)
          ?.group(0);

  static String? extractInstructor(String from) {
    final trimmed = from.trim();
    if (trimmed.isEmpty || trimmed == '(Unknown Sender)') return null;
    final lt = trimmed.indexOf('<');
    if (lt > 0) {
      final name = trimmed.substring(0, lt).replaceAll('"', '').trim();
      return name.isNotEmpty ? name : null;
    }
    return trimmed.contains('@') ? null : trimmed;
  }

  static String cleanSubject(String s) =>
      s.replaceFirst(RegExp(r'^(?:re|fwd?)\s*:\s*', caseSensitive: false), '').trim();

  static String stripForwardedHeaders(String text) {
    final out = <String>[];
    var skip = false;
    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.contains('Forwarded message') || t.startsWith('----------')) {
        skip = true;
        continue;
      }
      if (skip) {
        if (RegExp(r'^(From|Date|Subject|To|Cc)\s*:', caseSensitive: false).hasMatch(t)) {
          continue;
        }
        if (t.isEmpty) {
          skip = false;
          continue;
        }
      }
      out.add(line);
    }
    return out.join('\n');
  }

  static String stripHtmlAndDecode(String input) => input
      .replaceAll(RegExp(r'</li>\s*<li[^>]*>', caseSensitive: false), '\n- ')
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n- ')
      .replaceAll(RegExp(r'<(?:br\s*/?|/p|/div|/li)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&rsquo;', "'").replaceAll('&lsquo;', "'").replaceAll('&ndash;', '-')
      .replaceAll('&mdash;', '-').replaceAll('&amp;', '&').replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  static DateTime? parseEmailDate(String raw) {
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})').firstMatch(raw);
    if (m != null) {
      final month = _months[m.group(2)!.toLowerCase()];
      if (month != null) {
        return DateTime.utc(int.parse(m.group(3)!), month, int.parse(m.group(1)!));
      }
    }
    return DateTime.tryParse(raw);
  }
}
