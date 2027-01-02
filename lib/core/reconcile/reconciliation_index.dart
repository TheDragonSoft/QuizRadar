import '../models/models.dart';
import '../util/iso_date_fast.dart';
import 'reconciliation_matcher.dart';

/// Cached semantic matching metadata for a single [Assessment].
class AssessmentSemanticMeta {
  const AssessmentSemanticMeta({
    required this.title,
    required this.dateIso,
    required this.tokens,
    required this.seqNum,
    required this.dateDays,
    required this.parsedDate,
  });

  final String title;
  final String? dateIso;
  final Set<String> tokens;
  final int? seqNum;
  final int? dateDays;
  final DateTime? parsedDate;
}

/// O(1) lookup and per-course bucket index for [ReconciliationEngine] and
/// [ReconciliationMatcher], eliminating O(N × (M + E)) scans during batch sync.
class ReconciliationIndex {
  ReconciliationIndex({
    Iterable<Assessment> assessments = const [],
    Iterable<AssessmentEvidence> evidence = const [],
  }) {
    for (final a in assessments) {
      upsertAssessment(a);
    }
    for (final e in evidence) {
      upsertEvidence(e);
    }
  }

  final Map<String, Assessment> _byId = {};
  final Map<(String, int), List<Assessment>> _byMoodleAssignId = {};
  final Map<(String, int), List<Assessment>> _byMoodleCmid = {};
  final Map<(String, String), List<Assessment>> _bySemesterCourse = {};
  final Map<String, AssessmentSemanticMeta> _semanticMeta = {};

  final Map<String, AssessmentEvidence> _evidenceById = {};
  final Map<String, List<AssessmentEvidence>> _evidenceByAssessment = {};
  final Map<(AssessmentSource, String), List<String>> _assessmentIdsByExt = {};

  Assessment? assessmentById(String id) => _byId[id];

  AssessmentEvidence? evidenceById(String id) => _evidenceById[id];

  List<Assessment> byMoodleAssignId(String semesterId, int assignId) =>
      _byMoodleAssignId[(semesterId, assignId)] ?? const [];

  List<Assessment> byMoodleCmid(String semesterId, int cmid) =>
      _byMoodleCmid[(semesterId, cmid)] ?? const [];

  List<String> assessmentIdsByExternalId(
    AssessmentSource source,
    String externalId,
  ) => _assessmentIdsByExt[(source, externalId)] ?? const [];

  List<Assessment> candidatesForCourse(
    String semesterId,
    String normalizedCourseCode,
  ) => _bySemesterCourse[(semesterId, normalizedCourseCode)] ?? const [];

  List<AssessmentEvidence> evidenceFor(String assessmentId) =>
      _evidenceByAssessment[assessmentId] ?? const [];

  AssessmentSemanticMeta semanticMetaFor(Assessment a) {
    final existing = _semanticMeta[a.id];
    if (existing != null &&
        existing.title == a.title &&
        existing.dateIso == a.dateIso) {
      return existing;
    }
    final meta = _buildMeta(a);
    _semanticMeta[a.id] = meta;
    return meta;
  }

  /// Incrementally inserts or replaces [assessment] in O(1) amortized time.
  void upsertAssessment(Assessment assessment) {
    final prev = _byId[assessment.id];
    _byId[assessment.id] = assessment;

    if (prev == null) {
      _addToBuckets(assessment);
    } else {
      _updateBuckets(prev, assessment);
    }

    final prevMeta = _semanticMeta[assessment.id];
    if (prevMeta != null &&
        (prevMeta.title != assessment.title ||
            prevMeta.dateIso != assessment.dateIso)) {
      _semanticMeta.remove(assessment.id);
    }
  }

  /// Incrementally inserts or replaces [evidence] in O(1) amortized time.
  void upsertEvidence(AssessmentEvidence evidence) {
    final prev = _evidenceById[evidence.id];
    _evidenceById[evidence.id] = evidence;

    if (prev != null) {
      final oldList = _evidenceByAssessment[prev.assessmentId];
      if (oldList != null) {
        if (prev.assessmentId == evidence.assessmentId) {
          final idx = oldList.indexWhere((e) => e.id == evidence.id);
          if (idx >= 0) {
            oldList[idx] = evidence;
          } else {
            oldList.add(evidence);
          }
        } else {
          oldList.removeWhere((e) => e.id == evidence.id);
          if (oldList.isEmpty) _evidenceByAssessment.remove(prev.assessmentId);
          (_evidenceByAssessment[evidence.assessmentId] ??= []).add(evidence);
        }
      } else {
        (_evidenceByAssessment[evidence.assessmentId] ??= []).add(evidence);
      }

      if (prev.externalId != null &&
          (prev.externalId != evidence.externalId ||
              prev.source != evidence.source ||
              prev.assessmentId != evidence.assessmentId)) {
        final oldKey = (prev.source, prev.externalId!);
        final ids = _assessmentIdsByExt[oldKey];
        if (ids != null) {
          final stillHas =
              (_evidenceByAssessment[prev.assessmentId] ?? const []).any(
                (e) =>
                    e.source == prev.source && e.externalId == prev.externalId,
              );
          if (!stillHas) {
            ids.remove(prev.assessmentId);
            if (ids.isEmpty) _assessmentIdsByExt.remove(oldKey);
          }
        }
      }
    } else {
      (_evidenceByAssessment[evidence.assessmentId] ??= []).add(evidence);
    }

    if (evidence.externalId != null) {
      final key = (evidence.source, evidence.externalId!);
      final ids = _assessmentIdsByExt.putIfAbsent(key, () => []);
      if (!ids.contains(evidence.assessmentId)) {
        ids.add(evidence.assessmentId);
      }
    }
  }

  void _addToBuckets(Assessment a) {
    if (a.moodleAssignId != null) {
      _byMoodleAssignId
          .putIfAbsent((a.semesterId, a.moodleAssignId!), () => [])
          .add(a);
    }
    if (a.moodleCmid != null) {
      _byMoodleCmid
          .putIfAbsent((a.semesterId, a.moodleCmid!), () => [])
          .add(a);
    }
    if (a.courseId != null) {
      final normCourse = Course.normalizeCourseCode(a.courseId!);
      if (normCourse.isNotEmpty) {
        _bySemesterCourse
            .putIfAbsent((a.semesterId, normCourse), () => [])
            .add(a);
      }
    }
  }

  void _updateBuckets(Assessment prev, Assessment next) {
    final prevAssign = prev.moodleAssignId != null
        ? (prev.semesterId, prev.moodleAssignId!)
        : null;
    final nextAssign = next.moodleAssignId != null
        ? (next.semesterId, next.moodleAssignId!)
        : null;
    _moveOrReplace(_byMoodleAssignId, prevAssign, nextAssign, next);

    final prevCmid = prev.moodleCmid != null
        ? (prev.semesterId, prev.moodleCmid!)
        : null;
    final nextCmid = next.moodleCmid != null
        ? (next.semesterId, next.moodleCmid!)
        : null;
    _moveOrReplace(_byMoodleCmid, prevCmid, nextCmid, next);

    final prevCourseNorm = prev.courseId != null
        ? Course.normalizeCourseCode(prev.courseId!)
        : '';
    final nextCourseNorm = next.courseId != null
        ? Course.normalizeCourseCode(next.courseId!)
        : '';
    final prevCourse = prevCourseNorm.isNotEmpty
        ? (prev.semesterId, prevCourseNorm)
        : null;
    final nextCourse = nextCourseNorm.isNotEmpty
        ? (next.semesterId, nextCourseNorm)
        : null;
    _moveOrReplace(_bySemesterCourse, prevCourse, nextCourse, next);
  }

  static void _moveOrReplace<K>(
    Map<K, List<Assessment>> map,
    K? prevKey,
    K? nextKey,
    Assessment next,
  ) {
    if (prevKey == nextKey) {
      if (nextKey == null) return;
      final list = map[nextKey];
      if (list == null) {
        map[nextKey] = [next];
        return;
      }
      final idx = list.indexWhere((a) => a.id == next.id);
      if (idx >= 0) {
        list[idx] = next;
      } else {
        list.add(next);
      }
      return;
    }
    if (prevKey != null) {
      final oldList = map[prevKey];
      oldList?.removeWhere((a) => a.id == next.id);
      if (oldList != null && oldList.isEmpty) map.remove(prevKey);
    }
    if (nextKey != null) {
      map.putIfAbsent(nextKey, () => []).add(next);
    }
  }

  static AssessmentSemanticMeta _buildMeta(Assessment a) {
    final iso = a.dateIso;
    final days = iso != null ? parseIsoDateDays(iso) : null;
    final dt = (iso != null && days == null) ? DateTime.tryParse(iso) : null;
    return AssessmentSemanticMeta(
      title: a.title,
      dateIso: iso,
      tokens: ReconciliationMatcher.tokenizeTitle(a.title),
      seqNum: ReconciliationMatcher.extractSequenceNumber(a.title),
      dateDays: days,
      parsedDate: dt,
    );
  }
}
