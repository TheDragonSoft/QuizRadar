import '../models/models.dart';
import '../util/iso_date_fast.dart';

export 'conflict_detector.dart';

final RegExp _topicWsRe = RegExp(r'\s+');
const int _fnvOffsetBasis64 = 0xcbf29ce484222325;
const int _fnvPrime64 = 0x100000001b3;

bool _isAsciiWs(int c) => c == 0x20 || (c >= 0x09 && c <= 0x0D);

/// Content-addressed topic key (`h<fnv1a64>`) so reordering topics never
/// corrupts user checkmarks.
String topicKeyFor(String assessmentId, String topicText) {
  var hash = _fnvOffsetBasis64;
  for (var i = 0; i < assessmentId.length; i++) {
    hash = (hash ^ assessmentId.codeUnitAt(i)) * _fnvPrime64;
  }
  hash = (hash ^ 0x3A) * _fnvPrime64;
  hash = (hash ^ 0x3A) * _fnvPrime64;

  var start = 0;
  var end = topicText.length;
  while (start < end && _isAsciiWs(topicText.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isAsciiWs(topicText.codeUnitAt(end - 1))) {
    end--;
  }
  var isAscii = true;
  for (var i = start; i < end; i++) {
    if (topicText.codeUnitAt(i) > 0x7F) {
      isAscii = false;
      break;
    }
  }
  if (isAscii) {
    var inSpace = false;
    for (var i = start; i < end; i++) {
      final c = topicText.codeUnitAt(i);
      if (_isAsciiWs(c)) {
        if (!inSpace) {
          hash = (hash ^ 0x20) * _fnvPrime64;
          inSpace = true;
        }
      } else {
        inSpace = false;
        final lower = (c >= 0x41 && c <= 0x5A) ? c + 32 : c;
        hash = (hash ^ lower) * _fnvPrime64;
      }
    }
  } else {
    final norm = topicText.trim().toLowerCase().replaceAll(_topicWsRe, ' ');
    for (var i = 0; i < norm.length; i++) {
      hash = (hash ^ norm.codeUnitAt(i)) * _fnvPrime64;
    }
  }
  final hi = (hash >>> 32).toRadixString(16).padLeft(8, '0');
  final lo = (hash & 0xffffffff).toRadixString(16).padLeft(8, '0');
  return 'h$hi$lo';
}

int _priorityFromDays(Assessment a, int? d) {
  final urgencyBase = switch (d) {
    null => 28,
    < 0 => 0,
    0 => 82,
    1 => 76,
    2 => 70,
    <= 5 => 58,
    <= 10 => 44,
    <= 14 => 36,
    _ => 22,
  };
  final typeBonus = switch (a.type) {
    AssessmentType.finalExam => 16,
    AssessmentType.midtermExam => 13,
    AssessmentType.labAssessment => 8,
    AssessmentType.classQuiz => 7,
    AssessmentType.onlineQuiz => 6,
    AssessmentType.assignment => 5,
  };
  final unsubmittedBonus =
      a.submissionStatus == SubmissionStatus.notSubmitted && (d != null && d <= 3)
          ? 6
          : 0;
  return (urgencyBase + typeBonus + unsubmittedBonus).clamp(0, 100);
}

/// Computes composite priority (0..100) for radar ordering.
int priorityScore(Assessment a, DateTime refDate) =>
    _priorityFromDays(a, a.daysUntil(refDate));

/// 5-tier Radar ordering (`UC-04.2`, `UC-04.7`):
/// 1. Active conflicted items
/// 2. Active pinned items
/// 3. Upcoming dated items (soonest, highest priority, title)
/// 4. Undated items (`dateIso == null`)
/// 5. Past / completed items (most recent first)
List<Assessment> sortForRadar(List<Assessment> items, DateTime refDate) {
  if (items.length <= 1) return List<Assessment>.of(items);
  final refDay = daysFromCivil(refDate.year, refDate.month, refDate.day);

  final keyed = List<({Assessment item, int tier, int? days, int priority})>.generate(
    items.length,
    (i) {
      final a = items[i];
      final st = a.effectiveLifecycleState;
      final isClosed = st == AssessmentLifecycleState.dismissed ||
          st == AssessmentLifecycleState.submitted ||
          st == AssessmentLifecycleState.archived ||
          a.lifecycleState == AssessmentLifecycleState.graded ||
          a.submissionStatus == SubmissionStatus.submitted ||
          a.submissionStatus == SubmissionStatus.graded;
      final iso = a.dateIso;
      int? d;
      if (iso != null) {
        final targetDay = parseIsoDateDays(iso);
        d = targetDay != null ? (targetDay - refDay) : a.daysUntil(refDate);
      }
      final int tier;
      if (isClosed || (d != null && d < 0)) {
        tier = 4;
      } else if (st == AssessmentLifecycleState.conflicted) {
        tier = 0;
      } else if (a.isPinned) {
        tier = 1;
      } else if (d != null) {
        tier = 2;
      } else {
        tier = 3;
      }
      final priority = tier == 4 ? 0 : _priorityFromDays(a, d);
      return (item: a, tier: tier, days: d, priority: priority);
    },
    growable: false,
  );

  keyed.sort((a, b) {
    if (a.tier != b.tier) return a.tier.compareTo(b.tier);
    final da = a.days;
    final db = b.days;
    if (a.tier == 4) {
      if (da != null && db == null) return -1;
      if (da == null && db != null) return 1;
      if (da != null && db != null && da != db) return db.compareTo(da);
      return a.item.title.compareTo(b.item.title);
    }
    if (da != null && db != null && da != db) return da.compareTo(db);
    if (da != null && db == null) return -1;
    if (da == null && db != null) return 1;
    if (a.priority != b.priority) return b.priority.compareTo(a.priority);
    return a.item.title.compareTo(b.item.title);
  });

  return List<Assessment>.generate(keyed.length, (i) => keyed[i].item);
}

class ConflictAlert {
  const ConflictAlert({
    required this.first,
    required this.second,
    required this.gapHours,
  });

  final Assessment first;
  final Assessment second;
  final int gapHours;
}

/// Legacy pairwise 48h conflict detector (kept for compatibility alongside `ConflictDetector`).
List<ConflictAlert> detectConflicts(List<Assessment> items, DateTime refDate) {
  final dated = <(Assessment, DateTime)>[];
  for (final a in items) {
    final st = a.effectiveLifecycleState;
    if (st == AssessmentLifecycleState.dismissed ||
        st == AssessmentLifecycleState.submitted ||
        st == AssessmentLifecycleState.archived ||
        a.lifecycleState == AssessmentLifecycleState.graded ||
        a.submissionStatus == SubmissionStatus.submitted ||
        a.submissionStatus == SubmissionStatus.graded) {
      continue;
    }
    if ((a.daysUntil(refDate) ?? -1) < 0) continue;
    final dt = _assessmentDateTime(a);
    if (dt != null) dated.add((a, dt));
  }
  dated.sort((a, b) => a.$2.compareTo(b.$2));

  final alerts = <ConflictAlert>[];
  for (var i = 0; i < dated.length - 1; i++) {
    final gap = dated[i + 1].$2.difference(dated[i].$2).inHours.abs();
    if (gap <= 48) {
      alerts.add(ConflictAlert(first: dated[i].$1, second: dated[i + 1].$1, gapHours: gap));
    }
  }
  return alerts;
}

DateTime? _assessmentDateTime(Assessment a) {
  final iso = a.dateIso;
  if (iso == null) return null;
  final d = parseIsoDatePrefixLocal(iso) ?? DateTime.tryParse(iso);
  if (d == null) return null;
  final mins = parseClockMinutesStrict(a.startTime);
  final hour = mins != null ? mins ~/ 60 : 9;
  final minute = mins != null ? mins % 60 : 0;
  return DateTime(d.year, d.month, d.day, hour, minute);
}

class ReadinessSummary {
  const ReadinessSummary({
    required this.completedTopics,
    required this.totalTopics,
  });

  final int completedTopics;
  final int totalTopics;

  bool get hasItems => totalTopics > 0;

  /// Honest percentage (`INV-01`): `null` when 0 prep items exist (never fabricates 100%).
  double? get percent =>
      totalTopics == 0 ? null : (completedTopics / totalTopics) * 100.0;

  String get displayLabel => totalTopics == 0
      ? 'No prep items yet'
      : '$completedTopics / $totalTopics checked';
}

ReadinessSummary computeReadiness(
  List<Assessment> upcoming,
  Set<String> completedKeys,
) {
  var total = 0;
  var done = 0;
  for (final a in upcoming) {
    for (final t in a.topics) {
      total++;
      if (completedKeys.contains(topicKeyFor(a.id, t))) done++;
    }
  }
  return ReadinessSummary(completedTopics: done, totalTopics: total);
}

class WhatIfResult {
  const WhatIfResult({
    required this.earnedPercent,
    required this.remainingWeight,
    required this.requiredScorePercent,
    required this.achievable,
  });

  final double earnedPercent;
  final double remainingWeight;
  final double? requiredScorePercent;
  final bool achievable;
}

/// Computes what percentage you need on the remaining weight (e.g. Final 40%)
/// to hit `targetPercent` overall.
WhatIfResult calculateWhatIf({
  required List<({double scorePercent, double weightPercent})> gradedParts,
  required double targetPercent,
}) {
  var earned = 0.0;
  var usedWeight = 0.0;
  for (final part in gradedParts) {
    earned += (part.scorePercent / 100.0) * part.weightPercent;
    usedWeight += part.weightPercent;
  }
  final remaining = (100.0 - usedWeight).clamp(0.0, 100.0);
  if (remaining <= 0.01) {
    return WhatIfResult(
      earnedPercent: earned,
      remainingWeight: 0,
      requiredScorePercent: null,
      achievable: earned >= targetPercent,
    );
  }
  final needed = ((targetPercent - earned) / remaining) * 100.0;
  return WhatIfResult(
    earnedPercent: earned,
    remainingWeight: remaining,
    requiredScorePercent: needed,
    achievable: needed <= 100.0,
  );
}

/// Week parity helper: anchored to [weekAAnchorIso] when provided, or ISO-8601
/// week parity fallback (odd = Week A, even = Week B).
WeekParity weekParityForDate(DateTime date, {String? weekAAnchorIso}) =>
    weekParityForSemesterDate(date, weekAAnchorIso: weekAAnchorIso);
