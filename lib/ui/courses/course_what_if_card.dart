import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_haptics.dart';

/// Honest What-If target grade calculator (`UC-02.10`) with tactile integer
/// step detents and transparent math that never mutates SQLite `grade_items`.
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
  int _lastHapticStep = 85;

  static const _presets = [
    ('A (90%)', 90.0),
    ('B+ (85%)', 85.0),
    ('B (80%)', 80.0),
    ('Pass (60%)', 60.0),
  ];

  void _selectPreset(double value) {
    final step = value.round();
    if (step != _lastHapticStep) {
      _lastHapticStep = step;
      ObservatoryHaptics.selection();
    }
    setState(() => _targetPercent = value);
  }

  void _onSliderChanged(double value) {
    final step = value.round();
    if (step != _lastHapticStep) {
      _lastHapticStep = step;
      ObservatoryHaptics.detent();
    }
    setState(() => _targetPercent = value);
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
                'Try a score',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Add weights to calculate average and see what score you need on remaining coursework.',
                style: TextStyle(fontSize: 13, color: c.inkMuted),
              ),
            ],
          ),
        ),
      );
    }

    final gradedParts = <({double scorePercent, double weightPercent})>[];
    var completedWeight = 0.0;
    for (final sw in weights) {
      final match = widget.courseworkGrades.cast<GradeItem?>().firstWhere(
        (g) =>
            g != null &&
            g.computedPercent != null &&
            (g.id == sw.linkedGradeItemId ||
                g.name.toLowerCase().contains(sw.label.toLowerCase())),
        orElse: () => null,
      );
      if (match != null && match.computedPercent != null) {
        completedWeight += sw.weightPercent;
        gradedParts.add((
          scorePercent: match.computedPercent!,
          weightPercent: sw.weightPercent,
        ));
      }
    }

    final res = calculateWhatIf(
      gradedParts: gradedParts,
      targetPercent: _targetPercent,
    );
    final currentAvg =
        completedWeight > 0 ? (res.earnedPercent / completedWeight) * 100.0 : null;

    final String verdict;
    final Color verdictColor;
    final req = res.requiredScorePercent;
    if (res.remainingWeight <= 0.01 || req == null) {
      verdict =
          'All coursework is graded. Final standing: ${res.earnedPercent.toStringAsFixed(1)}%.';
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
                    'Try a score',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: ObservatoryRadius.pill,
                    border: Border.all(
                      color: c.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    'Target ${_targetPercent.toStringAsFixed(0)}%',
                    style: ObservatoryType.mono(
                      context,
                      size: 12.5,
                      weight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (label, val) in _presets)
                  ChoiceChip(
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    label: Text(label),
                    selected: (_targetPercent - val).abs() < 0.5,
                    onSelected: (_) => _selectPreset(val),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Slider(
              min: 50,
              max: 100,
              divisions: 50,
              value: _targetPercent,
              label: '${_targetPercent.toStringAsFixed(0)}%',
              semanticFormatterCallback: (double v) =>
                  '${v.round()} percent target',
              onChanged: _onSliderChanged,
            ),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  currentAvg != null
                      ? 'Current average: ${currentAvg.toStringAsFixed(1)}%'
                      : 'Current average: $kUnknownDisplay',
                  style: ObservatoryType.mono(
                    context,
                    size: 12,
                    color: c.inkMuted,
                  ),
                ),
                Text(
                  'Earned: ${res.earnedPercent.toStringAsFixed(1)} / ${completedWeight.toStringAsFixed(0)}% · Left: ${res.remainingWeight.toStringAsFixed(0)}%',
                  style: ObservatoryType.mono(
                    context,
                    size: 12,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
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
