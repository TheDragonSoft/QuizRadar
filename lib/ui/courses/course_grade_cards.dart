import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Returns true when a coursework grade belongs to continuous assessment
/// (Labs, Quizzes, Portfolio, Assignments, Sheets, Tutorials, Projects).
bool isBundledCourseworkItem(GradeItem item) {
  final n = item.name.toLowerCase();
  return RegExp(
    r'\b(lab|labs|experiment|experiments|participation|quiz|quizzes|portfolio|profolio|assign|assignment|homework|hw|sheet|tutorial|project|task)\b',
  ).hasMatch(n);
}

/// Expandable card merging Labs, Quizzes & Portfolio under one item that unfolds on tap.
class BundledCourseworkCard extends StatefulWidget {
  const BundledCourseworkCard({super.key, required this.items});
  final List<GradeItem> items;

  @override
  State<BundledCourseworkCard> createState() => _BundledCourseworkCardState();
}

class _BundledCourseworkCardState extends State<BundledCourseworkCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scored = widget.items.where((g) => g.rawScore != null && (g.maxScore ?? 0) > 0).toList();
    final earned = scored.fold<double>(0, (s, g) => s + g.rawScore!);
    final maxPts = scored.fold<double>(0, (s, g) => s + g.maxScore!);
    final pct = maxPts > 0 ? (earned / maxPts) * 100.0 : null;
    final scoreLabel = maxPts > 0
        ? '${_fmtNum(earned)} / ${_fmtNum(maxPts)}'
        : kUnknownDisplay;
    final pctLabel = pct != null ? '${pct.toStringAsFixed(1)}%' : kUnknownDisplay;
    final countNoun = widget.items.length == 1 ? 'item' : 'items';

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: isCompact ? ObservatoryTouch.mobileMin : 0,
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Labs, Quizzes & Portfolio',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.items.length} $countNoun · ${_expanded ? 'Tap to collapse' : 'Tap to unfold'}',
                          style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    scoreLabel,
                    style: ObservatoryType.mono(context, size: 13, weight: FontWeight.w700, color: c.ink),
                  ),
                  const SizedBox(width: 8),
                  Text(pctLabel, style: ObservatoryType.mono(context, size: 12, color: c.inkMuted)),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 20,
                    color: c.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: c.hairline),
            for (var i = 0; i < widget.items.length; i++) ...[
              _SubGradeRow(item: widget.items[i]),
              if (i < widget.items.length - 1) Divider(height: 1, indent: 14, endIndent: 14, color: c.hairline),
            ],
          ],
        ],
      ),
    );
  }
}

class _SubGradeRow extends StatelessWidget {
  const _SubGradeRow({required this.item});
  final GradeItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scoreText = formatGradeItemScore(item);
    final pctText = item.computedPercent != null
        ? '${item.computedPercent!.toStringAsFixed(1)}%'
        : kUnknownDisplay;

    return Container(
      color: c.surfaceElevated.withValues(alpha: 0.45),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  scoreText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: ObservatoryType.mono(context, size: 12.5, weight: FontWeight.w600, color: c.ink),
                ),
              ),
              const SizedBox(width: 8),
              Text(pctText, style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted)),
            ],
          ),
          if (item.feedback != null && item.feedback!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(item.feedback!.trim(), style: TextStyle(fontSize: 12, color: c.inkMuted)),
          ],
        ],
      ),
    );
  }
}

/// Honest Total Coursework summary row displayed directly beneath coursework items.
class TotalCourseworkCard extends StatelessWidget {
  const TotalCourseworkCard({super.key, required this.coursework});
  final List<GradeItem> coursework;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scored = coursework.where((g) => g.rawScore != null && (g.maxScore ?? 0) > 0).toList();
    final earned = scored.fold<double>(0, (s, g) => s + g.rawScore!);
    final maxPts = scored.fold<double>(0, (s, g) => s + g.maxScore!);
    final pctOnly = coursework.where((g) => g.computedPercent != null).toList();

    final String scoreText;
    final String pctText;
    if (maxPts > 0) {
      scoreText = '${_fmtNum(earned)} / ${_fmtNum(maxPts)}';
      pctText = '${((earned / maxPts) * 100.0).toStringAsFixed(1)}%';
    } else if (pctOnly.isNotEmpty) {
      final avg = pctOnly.fold<double>(0, (s, g) => s + g.computedPercent!) / pctOnly.length;
      scoreText = kUnknownDisplay;
      pctText = '${avg.toStringAsFixed(1)}%';
    } else {
      scoreText = kUnknownDisplay;
      pctText = kUnknownDisplay;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: c.accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total Coursework',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.ink),
                ),
                Text(
                  scored.isEmpty ? 'No graded points yet' : '${scored.length} graded ${scored.length == 1 ? 'item' : 'items'}',
                  style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: Text(
              scoreText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: ObservatoryType.mono(context, size: 13.5, weight: FontWeight.w800, color: c.ink),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.accent.withValues(alpha: 0.32)),
            ),
            child: Text(
              pctText,
              style: ObservatoryType.mono(context, size: 12, weight: FontWeight.w800, color: c.accent),
            ),
          ),
        ],
      ),
    );
  }
}

/// Formats a grade item's score cleanly, falling back to non-dash scale/letter
/// `formattedGrade` text when `rawScore` is null (`UC-02.8`).
String formatGradeItemScore(GradeItem item) {
  if (item.rawScore != null) {
    final raw = _fmtNum(item.rawScore!);
    final max = item.maxScore != null ? _fmtNum(item.maxScore!) : kUnknownDisplay;
    return '$raw / $max';
  }
  final fmt = item.formattedGrade?.trim() ?? '';
  if (fmt.isNotEmpty && fmt != '-' && fmt != kUnknownDisplay) return fmt;
  return kUnknownDisplay;
}

String _fmtNum(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
