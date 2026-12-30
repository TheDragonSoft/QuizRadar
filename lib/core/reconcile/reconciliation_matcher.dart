import '../models/models.dart';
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
  static final _nonWordRe = RegExp(r'[^a-z0-9\u0600-\u06FF\s]+');
  static final _whitespaceRe = RegExp(r'\s+');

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

    final evByAssessment = <String, List<AssessmentEvidence>>{};
    for (final e in existingEvidence) {
      evByAssessment.putIfAbsent(e.assessmentId, () => []).add(e);
    }

    // 1. Exact ID or external ID match (moodleAssignId / moodleCmid / evidence externalId)
    for (final existing in existingAssessments) {
      if (existing.semesterId != incoming.semesterId) continue;
      if (_isExcluded(incomingExt, evByAssessment[existing.id] ?? const [], splitExclusions)) {
        continue;
      }
      if (existing.id == incoming.id) return existing;
      if (incoming.moodleAssignId != null &&
          existing.moodleAssignId == incoming.moodleAssignId) {
        return existing;
      }
      if (incoming.moodleCmid != null &&
          existing.moodleCmid == incoming.moodleCmid) {
        return existing;
      }
      if (incomingEvidence.externalId != null &&
          (evByAssessment[existing.id] ?? const []).any(
            (e) =>
                e.source == incomingEvidence.source &&
                e.externalId == incomingEvidence.externalId,
          )) {
        return existing;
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
    final inDate = incoming.dateIso != null ? DateTime.tryParse(incoming.dateIso!) : null;

    for (final existing in existingAssessments) {
      if (existing.semesterId != incoming.semesterId) continue;
      if (existing.source == incoming.source) continue;
      if (existing.courseId == null ||
          Course.normalizeCourseCode(existing.courseId!) != inNormCourse) {
        continue;
      }
      if (!_compatibleTypes(existing.type, incoming.type)) continue;
      if (_isExcluded(incomingExt, evByAssessment[existing.id] ?? const [], splitExclusions)) {
        continue;
      }

      final exSeq = extractSequenceNumber(existing.title);
      if (inSeq != null && exSeq != null && inSeq != exSeq) {
        continue;
      }

      final exDate = existing.dateIso != null ? DateTime.tryParse(existing.dateIso!) : null;
      if (!_withinDateWindowParsed(exDate, inDate, maxDays: 14)) {
        continue;
      }

      final sim = titleTokenSimilarityFromSets(tokenizeTitle(existing.title), inTokens);
      final seqExact = inSeq != null && exSeq != null && inSeq == exSeq;
      final score = seqExact ? (sim < 0.75 ? 0.85 : sim) : sim;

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
      for (final existing in index.byMoodleAssignId(
        incoming.semesterId,
        incoming.moodleAssignId!,
      )) {
        if (!_isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) {
          return existing;
        }
      }
    }

    if (incoming.moodleCmid != null) {
      for (final existing in index.byMoodleCmid(
        incoming.semesterId,
        incoming.moodleCmid!,
      )) {
        if (!_isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) {
          return existing;
        }
      }
    }

    if (incomingEvidence.externalId != null) {
      for (final id in index.assessmentIdsByExternalId(
        incomingEvidence.source,
        incomingEvidence.externalId!,
      )) {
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
    final inDate = incoming.dateIso != null ? DateTime.tryParse(incoming.dateIso!) : null;

    for (final existing in candidates) {
      if (existing.source == incoming.source) continue;
      if (!_compatibleTypes(existing.type, incoming.type)) continue;
      if (_isExcluded(incomingExt, index.evidenceFor(existing.id), splitExclusions)) {
        continue;
      }

      final meta = index.semanticMetaFor(existing);
      if (inSeq != null && meta.seqNum != null && inSeq != meta.seqNum) {
        continue;
      }

      if (!_withinDateWindowParsed(meta.parsedDate, inDate, maxDays: 14)) {
        continue;
      }

      final sim = titleTokenSimilarityFromSets(meta.tokens, inTokens);
      final seqExact = inSeq != null && meta.seqNum != null && inSeq == meta.seqNum;
      final score = seqExact ? (sim < 0.75 ? 0.85 : sim) : sim;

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
    final cleaned = raw.toLowerCase().replaceAll(_nonWordRe, ' ');
    return cleaned
        .split(_whitespaceRe)
        .where((t) => t.isNotEmpty && !_stopTokens.contains(t))
        .toSet();
  }

  static bool _compatibleTypes(AssessmentType a, AssessmentType b) {
    if (a == b) return true;
    const quizFamily = {AssessmentType.classQuiz, AssessmentType.onlineQuiz};
    if (quizFamily.contains(a) && quizFamily.contains(b)) return true;
    return false;
  }

  static bool _withinDateWindowParsed(
    DateTime? a,
    DateTime? b, {
    required int maxDays,
  }) {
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
