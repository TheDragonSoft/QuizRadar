import '../models/models.dart';
import 'parse_models.dart';

class SectionFilterResult {
  const SectionFilterResult({
    required this.suppressed,
    this.mentionedSections = const [],
    this.diagnosticNote,
  });

  final bool suppressed;
  final List<String> mentionedSections;
  final String? diagnosticNote;
}

/// Detects English & Arabic section/group qualifiers (`Group A`, `Sec 2`,
/// `Lab B`, `مجموعة أ`, `سكشن 2`) and suppresses notices explicitly targeting
/// other sections when `Course.studentSection` is configured (`UC-08.1`).
class SectionFilter {
  const SectionFilter();

  static final _enSectionRe = RegExp(
    r'\b(?:group|grp|section|sec|lab|tutorial|tut|class)\s*#?\s*([A-Z]\d?|\d{1,2}[A-Z]?)\b',
    caseSensitive: false,
  );
  static final _enGroupPairRe = RegExp(
    r'\b(?:groups?|sections?|secs?)\s+([A-Z]|\d{1,2})\s*(?:&|and|,|/)\s*([A-Z]|\d{1,2})\b',
    caseSensitive: false,
  );
  static final _arSectionRe = RegExp(
    r'(?:مجموعه|مجموعات|سكشن|فوج|شعبه|معمل)\s*([أابجدهوز]|\d{1,2}|[A-Za-z])',
  );
  static final _singleDigitRe = RegExp(r'^[1-9]$');
  static final _labPrefixRe = RegExp(r'\b(for|only|section|group)\s*$');
  static final _arTokenRe = RegExp(
    r'(?:مجموعه|مجموعات|سكشن|فوج|شعبه|معمل)\s*([ابجدهوز]|\d+|[A-Za-z])',
  );
  static final _enPrefixStripRe = RegExp(
    r'^(?:group|grp|section|sec|lab|tutorial|tut|class)\s*#?\s*',
    caseSensitive: false,
  );
  static final _digitsOnlyRe = RegExp(r'^\d+$');

  static const _arabicLetterMap = <String, String>{
    'ا': 'A',
    'ب': 'B',
    'ج': 'C',
    'د': 'D',
    'ه': 'E',
    'و': 'F',
    'ز': 'G',
  };

  /// Evaluates whether [text] targets a different section than [course].
  SectionFilterResult evaluate({
    required String text,
    required Course? course,
    bool alreadyNormalized = false,
  }) {
    final studentSec = course?.studentSection?.trim();
    if (studentSec == null || studentSec.isEmpty) {
      return const SectionFilterResult(suppressed: false);
    }

    final mentioned = extractMentionedSections(
      text,
      alreadyNormalized: alreadyNormalized,
    );
    if (mentioned.isEmpty) {
      return const SectionFilterResult(suppressed: false);
    }

    final studentToken = normalizeSectionToken(studentSec);
    final matchesStudent = mentioned.any(
      (m) => normalizeSectionToken(m) == studentToken,
    );
    if (matchesStudent) {
      return SectionFilterResult(
        suppressed: false,
        mentionedSections: mentioned,
      );
    }

    final targets = mentioned.join(', ');
    return SectionFilterResult(
      suppressed: true,
      mentionedSections: mentioned,
      diagnosticNote:
          'Skipped for your section ($studentSec): notice targets $targets.',
    );
  }

  /// Extracts readable section labels mentioned in [rawText].
  List<String> extractMentionedSections(
    String rawText, {
    bool alreadyNormalized = false,
  }) {
    final norm = alreadyNormalized ? rawText : normalizeBilingualText(rawText);
    final found = <String>[];
    final seenTokens = <String>{};

    void addMatch(String label) {
      final token = normalizeSectionToken(label);
      if (token.isNotEmpty && seenTokens.add(token)) {
        found.add(label.trim());
      }
    }

    for (final m in _enGroupPairRe.allMatches(norm)) {
      addMatch('Group ${m.group(1)!.toUpperCase()}');
      addMatch('Group ${m.group(2)!.toUpperCase()}');
    }
    for (final m in _enSectionRe.allMatches(norm)) {
      final full = m.group(0)!.trim();
      final lowerFull = full.toLowerCase();
      // Ignore "Lab 1", "Lab 2", "Lab 3" when it clearly means an assignment/lab number
      // unless preceded by "for" / "only" or matching section-style letter/0-padded code.
      final val = m.group(1)!;
      if (lowerFull.startsWith('lab') && _singleDigitRe.hasMatch(val)) {
        final start = m.start;
        final prefix = norm.substring(start > 16 ? start - 16 : 0, start).toLowerCase();
        if (!_labPrefixRe.hasMatch(prefix)) {
          continue;
        }
      }
      addMatch(full);
    }
    for (final m in _arSectionRe.allMatches(norm)) {
      final rawVal = m.group(1)!;
      final mapped = _arabicLetterMap[rawVal] ?? rawVal.toUpperCase();
      addMatch('Group $mapped');
    }
    return found;
  }

  /// Normalizes `"Group B"`, `"Sec B"`, `"Lab 02"`, `"مجموعة ب"` -> `"B"` / `"2"`.
  static String normalizeSectionToken(String raw) {
    final norm = normalizeBilingualText(raw).trim();
    final ar = _arTokenRe.firstMatch(norm);
    if (ar != null) {
      final v = ar.group(1)!;
      final mapped = _arabicLetterMap[v] ?? v;
      return _stripLeadingZeros(mapped.toUpperCase());
    }
    final stripped = norm
        .replaceFirst(_enPrefixStripRe, '')
        .trim()
        .toUpperCase();
    return _stripLeadingZeros(stripped);
  }

  static String _stripLeadingZeros(String s) {
    if (_digitsOnlyRe.hasMatch(s)) return int.parse(s).toString();
    return s;
  }
}
