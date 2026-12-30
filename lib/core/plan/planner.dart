import '../models/models.dart';

export 'conflict_detector.dart';

final _topicWhitespaceRe = RegExp(r'\s+');

/// Content-addressed topic key (`h<fnv1a64>`) so reordering topics never
/// corrupts user checkmarks.
String topicKeyFor(String assessmentId, String topicText) {
  final normalized =
      '$assessmentId::${topicText.trim().toLowerCase().replaceAll(_topicWhitespaceRe, ' ')}';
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
int priorityScore(Assessment a, DateTime refDate) =>
    _priorityScoreForDays(a, a.daysUntil(refDate));

int _priorityScoreForDays(Assessment a, int? d) {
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

/// 5-tier Radar ordering (`UC-04.2`, `UC-04.7`):
/// 1. Active conflicted items
/// 2. Active pinned items
/// 3. Upcoming dated items (soonest, highest priority, title)
/// 4. Undated items (`dateIso == null`)
/// 5. Past / completed items (most recent first)
/// Uses a Schwartzian transform so `dateIso` parsing, tier classification, and
/// priority scoring run O(N) times instead of O(N log N).
List<Assessment> sortForRadar(List<Assessment> items, DateTime refDate) {
  if (items.length <= 1) return List<Assessment>.from(items);

  final refUtc = DateTime.utc(refDate.year, refDate.month, refDate.day);
  final decorated = List<({Assessment item, int tier, int? days, int priority})>.generate(
    items.length,
    (i) {
      final a = items[i];
      int? d;
      if (a.dateIso != null) {
        final parsed = DateTime.tryParse(a.dateIso!);
        if (parsed != null) {
          d = DateTime.utc(parsed.year, parsed.month, parsed.day)
              .difference(refUtc)
              .inDays;
        }
      }
      final st = a.effectiveLifecycleState;
      final isClosed = st == AssessmentLifecycleState.dismissed ||
          st == AssessmentLifecycleState.submitted ||
          st == AssessmentLifecycleState.archived ||
          a.lifecycleState == AssessmentLifecycleState.graded ||
          a.submissionStatus == SubmissionStatus.submitted ||
          a.submissionStatus == SubmissionStatus.graded;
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
      return (
        item: a,
        tier: tier,
        days: d,
        priority: _priorityScoreForDays(a, d),
      );
    },
    growable: false,
  );

  decorated.sort((a, b) {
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

  return [for (final entry in decorated) entry.item];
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
