import '../models/models.dart';
import 'reconciliation_models.dart';

/// Pure matching, similarity, and date-proximity helpers for `ReconciliationEngine`.
class ReconciliationMatcher {
  const ReconciliationMatcher();

  static final _seqRe = RegExp(
    r'\b(?:quiz|assignment|assign|lab|exam|hw|homework|sheet|midterm|test)\s*#?\s*(\d{1,2})\b',
    caseSensitive: false,
  );

  /// Finds the best existing assessment matching [incoming] + [incomingEvidence],
  /// strictly respecting [splitExclusions] and sequence-number separation.
  Assessment? findMatch({
    required Assessment incoming,
    required AssessmentEvidence incomingEvidence,
    required List<Assessment> existingAssessments,
    required List<AssessmentEvidence> existingEvidence,
    required Set<String> splitExclusions,
  }) {
    final evByAssessment = <String, List<AssessmentEvidence>>{};
    for (final e in existingEvidence) {
      evByAssessment.putIfAbsent(e.assessmentId, () => []).add(e);
    }

    final incomingExt = evidenceIdentityKey(incomingEvidence);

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
    Assessment? best;
    var bestScore = 0.0;
    final inSeq = extractSequenceNumber(incoming.title);

    for (final existing in existingAssessments) {
      if (existing.semesterId != incoming.semesterId) continue;
      if (existing.source == incoming.source) continue;
      if (!_sameCourse(existing.courseId, incoming.courseId)) continue;
      if (!_compatibleTypes(existing.type, incoming.type)) continue;
      if (_isExcluded(incomingExt, evByAssessment[existing.id] ?? const [], splitExclusions)) {
        continue;
      }

      final exSeq = extractSequenceNumber(existing.title);
      if (inSeq != null && exSeq != null && inSeq != exSeq) {
        // Hard false-merge guard: Quiz 1 never merges with Quiz 2.
        continue;
      }

      if (!_withinDateWindow(existing.dateIso, incoming.dateIso, maxDays: 14)) {
        continue;
      }

      final sim = titleTokenSimilarity(existing.title, incoming.title);
      final seqExact = inSeq != null && exSeq != null && inSeq == exSeq;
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
    final trailing = RegExp(r'\b(\d{1,2})\s*$').firstMatch(title.trim());
    return trailing != null ? int.tryParse(trailing.group(1)!) : null;
  }

  static const _genericSingleTokens = {
    'quiz', 'assignment', 'assign', 'exam', 'lab', 'midterm',
    'final', 'homework', 'hw', 'sheet', 'test', 'online', 'class',
  };

  static double titleTokenSimilarity(String a, String b) {
    final ta = _tokens(a);
    final tb = _tokens(b);
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    final inter = ta.intersection(tb).length;
    final union = ta.union(tb).length;
    if (union == 0) return 0.0;
    final jaccard = inter / union;
    final shorter = ta.length < tb.length ? ta : tb;
    if (shorter.length == 1 &&
        ta.length != tb.length &&
        _genericSingleTokens.contains(shorter.first)) {
      return jaccard;
    }
    final containment = inter / shorter.length;
    return jaccard > containment * 0.85 ? jaccard : containment * 0.85;
  }

  static Set<String> _tokens(String raw) {
    const stop = {'the', 'of', 'in', 'on', 'for', 'and', 'to', 'a', 'an', 'course', 'class'};
    final cleaned = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF\s]+'), ' ');
    return cleaned
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && !stop.contains(t))
        .toSet();
  }

  static bool _sameCourse(String? a, String? b) {
    if (a == null || b == null) return false;
    return Course.normalizeCourseCode(a) == Course.normalizeCourseCode(b);
  }

  static bool _compatibleTypes(AssessmentType a, AssessmentType b) {
    if (a == b) return true;
    const quizFamily = {AssessmentType.classQuiz, AssessmentType.onlineQuiz};
    if (quizFamily.contains(a) && quizFamily.contains(b)) return true;
    return false;
  }

  static bool _withinDateWindow(String? isoA, String? isoB, {required int maxDays}) {
    if (isoA == null || isoB == null) return true;
    final a = DateTime.tryParse(isoA);
    final b = DateTime.tryParse(isoB);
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
