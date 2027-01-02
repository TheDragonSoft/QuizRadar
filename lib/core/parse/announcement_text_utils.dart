/// Pure text-sanitization, forwarded-header stripping, topic extraction,
/// and email-date helpers for `AnnouncementParser`.
class AnnouncementTextUtils {
  static const int maxTopics = 32;

  static final _inlineTopicRe = RegExp(
    r'^(?:topics?\s*(?:covered|included)?|.*covers)\s*:\s*(.+)$',
    caseSensitive: false,
  );
  static final _topicSplitRe = RegExp(
    r'\s*,\s*and\s+|\s*,\s*|\s+and\s+',
    caseSensitive: false,
  );
  static final _topicHeaderRe = RegExp(r'^topics?\b.*:?$', caseSensitive: false);
  static final _bulletRe = RegExp(r'^[-•*]\s+');
  static final _topicDecorRe = RegExp(r'\*\*|__|`|✨|🚀|📝|📌|✅');
  static final _wsRe = RegExp(r'\s+');
  static final _nonTopicPrefixRe = RegExp(
    r'^(please\s+|you are allowed|bring your|no calculators|late students|make sure)',
    caseSensitive: false,
  );
  static final _warningTemplateRe = RegExp(
    r'\b(print|printed).{0,25}template\b',
    caseSensitive: false,
  );
  static final _lmsHrefRe = RegExp(
    r'''href=["'](https?://[^"'\s]+(?:quiz|assign|moodle|lms|e-learning)[^"'\s]*)["']''',
    caseSensitive: false,
  );
  static final _lmsUrlRe = RegExp(
    r'https?://[^\s<>"]+(?:mod/quiz|mod/assign|e-learning|lms)[^\s<>"]*',
    caseSensitive: false,
  );
  static final _subjectPrefixRe = RegExp(
    r'^(?:re|fwd?)\s*:\s*',
    caseSensitive: false,
  );
  static final _fwdHeaderRe = RegExp(
    r'^(From|Date|Subject|To|Cc)\s*:',
    caseSensitive: false,
  );
  static final _liBetweenRe = RegExp(r'</li>\s*<li[^>]*>', caseSensitive: false);
  static final _liOpenRe = RegExp(r'<li[^>]*>', caseSensitive: false);
  static final _blockBreakRe = RegExp(
    r'<(?:br\s*/?|/p|/div|/li)>',
    caseSensitive: false,
  );
  static final _htmlTagRe = RegExp(r'<[^>]+>');
  static final _entityRe = RegExp(
    r'&(?:rsquo|lsquo|ndash|mdash|amp|nbsp|lt|gt|quot|#39);',
  );
  static final _trailingSpaceNewlineRe = RegExp(r'[ \t]+\n');
  static final _multiNewlineRe = RegExp(r'\n{3,}');
  static final _emailDateRe = RegExp(r'(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{4})');

  static const _entities = <String, String>{
    '&rsquo;': "'", '&lsquo;': "'", '&ndash;': '-', '&mdash;': '-',
    '&amp;': '&', '&nbsp;': ' ', '&lt;': '<', '&gt;': '>',
    '&quot;': '"', '&#39;': "'",
  };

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
      final inline = _inlineTopicRe.firstMatch(raw);
      if (inline != null) {
        for (final part in inline.group(1)!.trim().split(_topicSplitRe)) {
          final c = _sanitizeTopic(part);
          if (c != null) topics.add(c);
        }
        inBlock = true;
        continue;
      }
      if (_topicHeaderRe.hasMatch(raw)) {
        inBlock = true;
        continue;
      }
      if (inBlock && _bulletRe.hasMatch(raw)) {
        var text = raw.replaceFirst(_bulletRe, '');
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
        .replaceAll(_topicDecorRe, '')
        .replaceAll(_wsRe, ' ')
        .trim();
    if (cleaned.length < 2) return null;
    if (_nonTopicPrefixRe.hasMatch(cleaned)) return null;
    return cleaned;
  }

  static List<String> extractWarnings(String text) =>
      _warningTemplateRe.hasMatch(text)
          ? ['Bring printed quiz template']
          : const [];

  static String? extractLmsUrl(String raw) {
    if (!raw.contains('http') && !raw.contains('HTTP')) return null;
    return _lmsHrefRe.firstMatch(raw)?.group(1) ??
        _lmsUrlRe.firstMatch(raw)?.group(0);
  }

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
      s.replaceFirst(_subjectPrefixRe, '').trim();

  static String stripForwardedHeaders(String text) {
    if (!text.contains('Forwarded message') && !text.contains('----------')) {
      return text;
    }
    final out = <String>[];
    var skip = false;
    for (final line in text.split('\n')) {
      final t = line.trim();
      if (t.contains('Forwarded message') || t.startsWith('----------')) {
        skip = true;
        continue;
      }
      if (skip) {
        if (_fwdHeaderRe.hasMatch(t)) continue;
        if (t.isEmpty) {
          skip = false;
          continue;
        }
      }
      out.add(line);
    }
    return out.join('\n');
  }

  static String stripHtmlAndDecode(String input) {
    var out = input;
    if (out.contains('<')) {
      out = out
          .replaceAll(_liBetweenRe, '\n- ')
          .replaceAll(_liOpenRe, '\n- ')
          .replaceAll(_blockBreakRe, '\n')
          .replaceAll(_htmlTagRe, ' ');
    }
    if (out.contains('&')) {
      out = out.replaceAllMapped(_entityRe, (m) => _entities[m.group(0)!]!);
    }
    return out
        .replaceAll(_trailingSpaceNewlineRe, '\n')
        .replaceAll(_multiNewlineRe, '\n\n')
        .trim();
  }

  static DateTime? parseEmailDate(String raw) {
    final m = _emailDateRe.firstMatch(raw);
    if (m != null) {
      final month = _months[m.group(2)!.toLowerCase()];
      if (month != null) {
        return DateTime.utc(int.parse(m.group(3)!), month, int.parse(m.group(1)!));
      }
    }
    return DateTime.tryParse(raw);
  }
}
