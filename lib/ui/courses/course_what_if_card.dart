import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../theme/tokens.dart';

/// Honest What-If target grade calculator (`UC-02.10`) with transparent math
/// that never mutates SQLite `grade_items`.
class CourseWhatIfCard extends StatefulWidget {
  const CourseWhatIfCard({
    super.key,
    required this.course,
    required this.courseworkGrades,
  });

  final Course course;
  final List<GradeItem> courseworkGrades;

  @override
  State<CourseWhatIfCard> createState() => _CourseWhatIfCardState();
}

class _CourseWhatIfCardState extends State<CourseWhatIfCard> {
  double _targetPercent = 85.0;
  List<({double scorePercent, double weightPercent})> _gradedParts = const [];
  double _completedWeight = 0.0;

  static const _presets = [
    ('A (90%)', 90.0),
    ('B+ (85%)', 85.0),
    ('B (80%)', 80.0),
    ('Pass (60%)', 60.0),
  ];

  @override
  void initState() {
    super.initState();
    _recomputeGradedParts();
  }

  @override
  void didUpdateWidget(covariant CourseWhatIfCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.course.syllabusWeights, widget.course.syllabusWeights) ||
        !identical(oldWidget.courseworkGrades, widget.courseworkGrades)) {
      _recomputeGradedParts();
    }
  }

  void _recomputeGradedParts() {
    final weights = widget.course.syllabusWeights;
    if (weights.isEmpty) {
      _gradedParts = const [];
      _completedWeight = 0.0;
      return;
    }
    final gradedParts = <({double scorePercent, double weightPercent})>[];
    var completedWeight = 0.0;
    for (final sw in weights) {
      final needle = sw.label.toLowerCase();
      GradeItem? match;
      for (final g in widget.courseworkGrades) {
        if (g.computedPercent != null &&
            (g.id == sw.linkedGradeItemId || g.name.toLowerCase().contains(needle))) {
          match = g;
          break;
        }
      }
      if (match != null && match.computedPercent != null) {
        completedWeight += sw.weightPercent;
        gradedParts.add((
          scorePercent: match.computedPercent!,
          weightPercent: sw.weightPercent,
        ));
      }
    }
    _gradedParts = gradedParts;
    _completedWeight = completedWeight;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final weights = widget.course.syllabusWeights;

    if (weights.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What-If target calculator',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Add syllabus weights above to calculate the score you need on remaining coursework.',
                style: TextStyle(fontSize: 13, color: c.inkMuted),
              ),
            ],
          ),
        ),
      );
    }

    final res = calculateWhatIf(
      gradedParts: _gradedParts,
      targetPercent: _targetPercent,
    );
    final completedWeight = _completedWeight;

    final String verdict;
    final Color verdictColor;
    final req = res.requiredScorePercent;
    if (res.remainingWeight <= 0.01 || req == null) {
      verdict =
          'All coursework is graded. Current standing: ${res.earnedPercent.toStringAsFixed(1)}%.';
      verdictColor = res.achievable ? c.calm : c.high;
    } else if (req <= 0) {
      verdict =
          'Target ${_targetPercent.toStringAsFixed(0)}% is already secured.';
      verdictColor = c.calm;
    } else if (!res.achievable) {
      final maxPossible = res.earnedPercent + res.remainingWeight;
      verdict =
          '${_targetPercent.toStringAsFixed(0)}% is unreachable with ${res.remainingWeight.toStringAsFixed(0)}% remaining (max possible: ${maxPossible.toStringAsFixed(1)}%).';
      verdictColor = c.critical;
    } else {
      verdict =
          'You need ${req.toStringAsFixed(1)}% on remaining work (${res.remainingWeight.toStringAsFixed(0)}%) to reach ${_targetPercent.toStringAsFixed(0)}%.';
      verdictColor = c.ink;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'What-If target calculator',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  '${_targetPercent.toStringAsFixed(0)}%',
                  style: ObservatoryType.mono(
                    context,
                    size: 14,
                    weight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (label, val) in _presets)
                  ChoiceChip(
                    label: Text(label),
                    selected: (_targetPercent - val).abs() < 0.5,
                    onSelected: (_) => setState(() => _targetPercent = val),
                  ),
              ],
            ),
            Slider(
              min: 50,
              max: 100,
              divisions: 50,
              value: _targetPercent,
              label: '${_targetPercent.toStringAsFixed(0)}%',
              onChanged: (v) => setState(() => _targetPercent = v),
            ),
            Text(
              'Earned so far: ${res.earnedPercent.toStringAsFixed(1)} / ${completedWeight.toStringAsFixed(0)}% · Remaining: ${res.remainingWeight.toStringAsFixed(0)}%',
              style: ObservatoryType.mono(context, size: 12),
            ),
            const SizedBox(height: 6),
            Text(
              verdict,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: verdictColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
