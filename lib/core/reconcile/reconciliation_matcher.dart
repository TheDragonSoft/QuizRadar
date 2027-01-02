import '../models/models.dart';
import '../util/iso_date_fast.dart';
import 'reconciliation_index.dart';
import 'reconciliation_models.dart';

/// Pure matching, similarity, and date-proximity helpers for `ReconciliationEngine`.
class ReconciliationMatcher {
  const ReconciliationMatcher();

  static final _seqRe = RegExp(
    r'\b(?:quiz|assignment|assign|lab|exam|hw|homework|sheet|midterm|test)\s*#?\s*(\d{1,2})\b',
    caseSensitive: false,
  );
  static final _trailingSeqRe = RegExp(r'\b(\d{1,2})\s*$');

  /// Finds the best existing assessment matching [incoming] + [incomingEvidence],
  /// strictly respecting [splitExclusions] and sequence-number separation.
  /// Pass [index] during batch reconciliation for O(1) lookups & cached tokens.
  Assessment? findMatch({
    required Assessment incoming,
    required AssessmentEvidence incomingEvidence,
    required List<Assessment> existingAssessments,
    required List<AssessmentEvidence> existingEvidence,
    required Set<String> splitExclusions,
    ReconciliationIndex? index,
  }) {
    final incomingExt = evidenceIdentityKey(incomingEvidence);
    if (index != null) {
      return _findMatchIndexed(
        incoming: incoming,
        incomingEvidence: incomingEvidence,
        incomingExt: incomingExt,
        index: index,
        splitExclusions: splitExclusions,
      );
    }

    Map<String, List<AssessmentEvidence>>? evByAssessment;
    if (existingEvidence.isNotEmpty &&
        (splitExclusions.isNotEmpty || incomingEvidence.externalId != null)) {
      evByAssessment = <String, List<AssessmentEvidence>>{};
      for (final e in existingEvidence) {
        (evByAssessment[e.assessmentId] ??= []).add(e);
      }
    }

    // 1. Exact ID or external ID match (moodleAssignId / moodleCmid / evidence externalId)
    for (final existing in existingAssessments) {
      if (existing.semesterId != incoming.semesterId) continue;
      if (splitExclusions.isNotEmpty &&
          _isExcluded(incomingExt, evByAssessment?[existing.id] ?? const [], splitExclusions)) {
        continue;
      }
      if (existing.id == incoming.id) return existing;
      if (incoming.moodleAssignId != null && existing.moodleAssignId == incoming.moodleAssignId) {
        return existing;
      }
      if (incoming.moodleCmid != null && existing.moodleCmid == incoming.moodleCmid) {
        return existing;
      }
      if (incomingEvidence.externalId != null) {
        final evs = evByAssessment?[existing.id];
        if (evs != null &&
            evs.any((e) => e.source == incomingEvidence.source && e.externalId == incomingEvidence.externalId)) {
          return existing;
        }
      }
    }

    // 2. Semantic cross-source match: same course, compatible type, sequence guard,
    // token similarity >= 0.70 (or matching explicit seq #), date proximity <= 14d (or undated).
    if (incoming.courseId == null) return null;
    final inNormCourse = Course.normalizeCourseCode(incoming.courseId!);
    if (inNormCourse.isEmpty) return null;

    Assessment? best;
    var bestScore = 0.0;
    final inSeq = extractSequenceNumber(incoming.title);
    final inTokens = tokenizeTitle(incoming.title);
    final (inDays, inDate) = _parseDateRef(incoming.dateIso);

    for (final existing in existingAssessments) {
      if (existing.semesterId != incoming.semesterId || existing.source == incoming.source) continue;
      if (existing.courseId == null || Course.normalizeCourseCode(existing.courseId!) != inNormCourse) continue;
      if (!_compatibleTypes(existing.type, incoming.type)) continue;
      if (splitExclusions.isNotEmpty &&
          _isExcluded(incomingExt, evByAssessment?[existing.id] ?? const [], splitExclusions)) {
        continue;
      }
      final exSeq = extractSequenceNumber(existing.title);
      if (inSeq != null && exSeq != null && inSeq != exSeq) continue;
      final (exDays, exDate) = _parseDateRef(existing.dateIso);
      if (!_withinDateWindow(exDays, exDate, inDays, inDate, maxDays: 14)) continue;

      final sim = titleTokenSimilarityFromSets(tokenizeTitle(existing.title), inTokens);
      final score = (inSeq != null && exSeq != null && inSeq == exSeq && sim < 0.75) ? 0.85 : sim;
      if (score >= 0.70 && score > bestScore) {
        bestScore = score;
        best = existing;
      }
    }
    return best;
  }

  Assessment? _findMatchIndexed({
    required Assessment incoming,
    required AssessmentEvidence incomingEvidence,
    required String incomingExt,
    required ReconciliationIndex index,
    required Set<String> splitExclusions,
  }) {
    final byId = index.assessmentById(incoming.id);
    if (byId != null &&
        byId.semesterId == incoming.semesterId &&
        !_isExcluded(incomingExt, index.evidenceFor(byId.id), splitExclusions)) {
      return byId;
    }

    if (incoming.moodleAssignId != null) {
      for (final existing in index.byMoodleAssignId(incoming.semesterId, incoming.moodleAssignId!)) {
        if (!_isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) return existing;
      }
    }
    if (incoming.moodleCmid != null) {
      for (final existing in index.byMoodleCmid(incoming.semesterId, incoming.moodleCmid!)) {
        if (!_isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) return existing;
      }
    }
    if (incomingEvidence.externalId != null) {
      for (final id in index.assessmentIdsByExternalId(incomingEvidence.source, incomingEvidence.externalId!)) {
        final existing = index.assessmentById(id);
        if (existing != null &&
            existing.semesterId == incoming.semesterId &&
            !_isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) {
          return existing;
        }
      }
    }

    if (incoming.courseId == null) return null;
    final inNormCourse = Course.normalizeCourseCode(incoming.courseId!);
    if (inNormCourse.isEmpty) return null;
    final candidates = index.candidatesForCourse(incoming.semesterId, inNormCourse);
    if (candidates.isEmpty) return null;

    Assessment? best;
    var bestScore = 0.0;
    final inSeq = extractSequenceNumber(incoming.title);
    final inTokens = tokenizeTitle(incoming.title);
    final (inDays, inDate) = _parseDateRef(incoming.dateIso);

    for (final existing in candidates) {
      if (existing.source == incoming.source || !_compatibleTypes(existing.type, incoming.type)) continue;
      if (splitExclusions.isNotEmpty &&
          _isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) {
        continue;
      }
      final meta = index.semanticMetaFor(existing);
      if (inSeq != null && meta.seqNum != null && inSeq != meta.seqNum) continue;
      if (!_withinDateWindow(meta.dateDays, meta.parsedDate, inDays, inDate, maxDays: 14)) continue;

      final sim = titleTokenSimilarityFromSets(meta.tokens, inTokens);
      final score = (inSeq != null && meta.seqNum != null && inSeq == meta.seqNum && sim < 0.75) ? 0.85 : sim;
      if (score >= 0.70 && score > bestScore) {
        bestScore = score;
        best = existing;
      }
    }
    return best;
  }

  static String evidenceIdentityKey(AssessmentEvidence e) =>
      '${e.source.name}:${e.externalId ?? e.id}';

  static int? extractSequenceNumber(String title) {
    final m = _seqRe.firstMatch(title);
    if (m != null) return int.tryParse(m.group(1)!);
    final trailing = _trailingSeqRe.firstMatch(title.trim());
    return trailing != null ? int.tryParse(trailing.group(1)!) : null;
  }

  static const _genericSingleTokens = {
    'quiz', 'assignment', 'assign', 'exam', 'lab', 'midterm',
    'final', 'homework', 'hw', 'sheet', 'test', 'online', 'class',
  };

  static const _stopTokens = {
    'the', 'of', 'in', 'on', 'for', 'and', 'to', 'a', 'an', 'course', 'class',
  };

  static double titleTokenSimilarity(String a, String b) =>
      titleTokenSimilarityFromSets(tokenizeTitle(a), tokenizeTitle(b));

  static double titleTokenSimilarityFromSets(Set<String> ta, Set<String> tb) {
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final smaller = ta.length <= tb.length ? ta : tb;
    final larger = ta.length <= tb.length ? tb : ta;
    var inter = 0;
    for (final t in smaller) {
      if (larger.contains(t)) inter++;
    }
    final union = ta.length + tb.length - inter;
    if (union == 0) return 0.0;
    final jaccard = inter / union;
    if (smaller.length == 1 &&
        ta.length != tb.length &&
        _genericSingleTokens.contains(smaller.first)) {
      return jaccard;
    }
    final containment = inter / smaller.length;
    return jaccard > containment * 0.85 ? jaccard : containment * 0.85;
  }

  static Set<String> tokenizeTitle(String raw) {
    final out = <String>{};
    final len = raw.length;
    var i = 0;
    while (i < len) {
      while (i < len && !_isTokenChar(raw.codeUnitAt(i))) {
        i++;
      }
      if (i >= len) break;
      final start = i;
      var hasUpper = false;
      while (i < len) {
        final c = raw.codeUnitAt(i);
        if (!_isTokenChar(c)) break;
        if (c >= 0x41 && c <= 0x5A) hasUpper = true;
        i++;
      }
      final sub = raw.substring(start, i);
      final token = hasUpper ? sub.toLowerCase() : sub;
      if (!_stopTokens.contains(token)) out.add(token);
    }
    return out;
  }

  static bool _isTokenChar(int c) =>
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x0600 && c <= 0x06FF);

  static bool _compatibleTypes(AssessmentType a, AssessmentType b) {
    if (a == b) return true;
    const quizFamily = {AssessmentType.classQuiz, AssessmentType.onlineQuiz};
    if (quizFamily.contains(a) && quizFamily.contains(b)) return true;
    return false;
  }

  static (int?, DateTime?) _parseDateRef(String? iso) {
    if (iso == null) return (null, null);
    final days = parseIsoDateDays(iso);
    return days != null ? (days, null) : (null, DateTime.tryParse(iso));
  }

  static bool _withinDateWindow(
    int? aDays,
    DateTime? aDt,
    int? bDays,
    DateTime? bDt, {
    required int maxDays,
  }) {
    if (aDays != null && bDays != null) return (aDays - bDays).abs() <= maxDays;
    final a = aDt ?? (aDays != null ? DateTime.utc(1970, 1, 1 + aDays) : null);
    final b = bDt ?? (bDays != null ? DateTime.utc(1970, 1, 1 + bDays) : null);
    if (a == null || b == null) return true;
    return a.difference(b).inDays.abs() <= maxDays;
  }

  static bool _isExcluded(
    String incomingKey,
    List<AssessmentEvidence> existingEvs,
    Set<String> splitExclusions,
  ) {
    if (splitExclusions.isEmpty) return false;
    for (final e in existingEvs) {
      final pair = canonicalSplitPairKey(incomingKey, evidenceIdentityKey(e));
      if (splitExclusions.contains(pair)) return true;
    }
    return false;
  }
}
