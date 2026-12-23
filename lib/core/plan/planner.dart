import '../models/models.dart';

/// Content-addressed topic key (`h<fnv1a64>`) so reordering topics never
/// corrupts user checkmarks.
String topicKeyFor(String assessmentId, String topicText) {
  final normalized =
      '$assessmentId::${topicText.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final code in normalized.codeUnits) {
    hash ^= BigInt.from(code);
    hash = (hash * prime) & mask;
  }
  return 'h${hash.toRadixString(16).padLeft(16, '0')}';
}

/// Computes composite priority (0..100) for radar ordering.
int priorityScore(Assessment a, DateTime refDate) {
  final d = a.daysUntil(refDate);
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

/// Orders upcoming assessments first (soonest + highest priority), undated
/// next, and past assessments last (most recent first).
List<Assessment> sortForRadar(List<Assessment> items, DateTime refDate) {
  final sorted = List<Assessment>.from(items);
  sorted.sort((a, b) {
    final da = a.daysUntil(refDate);
    final db = b.daysUntil(refDate);
    final aPast = da != null && da < 0;
    final bPast = db != null && db < 0;
    if (aPast != bPast) return aPast ? 1 : -1;
    if (aPast && bPast) return db.compareTo(da);
    if (da == null && db != null) return 1;
    if (da != null && db == null) return -1;
    if (da != null && db != null && da != db) return da.compareTo(db);
    final pa = priorityScore(a, refDate);
    final pb = priorityScore(b, refDate);
    if (pa != pb) return pb.compareTo(pa);
    return a.title.compareTo(b.title);
  });
  return sorted;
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

/// Detects pairs of upcoming assessments within 48 hours of each other.
List<ConflictAlert> detectConflicts(List<Assessment> items, DateTime refDate) {
  final dated = items
      .where((a) => a.dateIso != null && (a.daysUntil(refDate) ?? -1) >= 0)
      .toList()
    ..sort((a, b) => a.dateIso!.compareTo(b.dateIso!));

  final alerts = <ConflictAlert>[];
  for (var i = 0; i < dated.length - 1; i++) {
    final a = dated[i];
    final b = dated[i + 1];
    final dtA = _assessmentDateTime(a);
    final dtB = _assessmentDateTime(b);
    if (dtA == null || dtB == null) continue;
    final gap = dtB.difference(dtA).inHours.abs();
    if (gap <= 48) {
      alerts.add(ConflictAlert(first: a, second: b, gapHours: gap));
    }
  }
  return alerts;
}

DateTime? _assessmentDateTime(Assessment a) {
  if (a.dateIso == null) return null;
  final d = DateTime.tryParse(a.dateIso!);
  if (d == null) return null;
  var hour = 9;
  var minute = 0;
  if (a.startTime != null && a.startTime!.contains(':')) {
    final parts = a.startTime!.split(':');
    hour = int.tryParse(parts[0]) ?? 9;
    minute = int.tryParse(parts[1]) ?? 0;
  }
  return DateTime(d.year, d.month, d.day, hour, minute);
}

class ReadinessSummary {
  const ReadinessSummary({
    required this.completedTopics,
    required this.totalTopics,
  });

  final int completedTopics;
  final int totalTopics;

  double get percent =>
      totalTopics == 0 ? 100.0 : (completedTopics / totalTopics) * 100.0;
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

/// ISO week parity helper: odd ISO weeks = Week A, even ISO weeks = Week B.
WeekParity weekParityForDate(DateTime date) {
  final dayOfYear = date.difference(DateTime(date.year, 1, 1)).inDays + 1;
  final isoWeek = ((dayOfYear - date.weekday + 10) / 7).floor();
  return isoWeek.isOdd ? WeekParity.weekA : WeekParity.weekB;
}
