import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Collapsible `Unscheduled (N)` shelf for undated assessments (`dateIso == null`),
/// shared cleanly across Desktop Schedule side panel and Mobile Schedule view.
class ScheduleUnscheduledShelf extends StatefulWidget {
  const ScheduleUnscheduledShelf({
    super.key,
    required this.assessments,
    required this.schedule,
    required this.isReadOnly,
    required this.onSelectAssessment,
    required this.onSetDate,
    this.initiallyExpanded = false,
    this.expanded,
    this.onExpandedChanged,
  });

  final List<Assessment> assessments;
  final ScheduleData schedule;
  final bool isReadOnly;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<Assessment> onSetDate;
  final bool initiallyExpanded;
  final bool? expanded;
  final ValueChanged<bool>? onExpandedChanged;

  @override
  State<ScheduleUnscheduledShelf> createState() => _ScheduleUnscheduledShelfState();
}

class _ScheduleUnscheduledShelfState extends State<ScheduleUnscheduledShelf> {
  late bool _localExpanded = widget.initiallyExpanded;
  bool get _expanded => widget.expanded ?? _localExpanded;

  void _toggle() {
    final next = !_expanded;
    if (widget.onExpandedChanged != null) {
      widget.onExpandedChanged!(next);
    } else {
      setState(() => _localExpanded = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.assessments.isEmpty) return const SizedBox.shrink();
    final c = context.obs;
    final count = widget.assessments.length;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: c.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _expanded,
            label: 'Unscheduled ($count)',
            child: InkWell(
              onTap: _toggle,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: isCompact ? ObservatoryTouch.mobileMin : 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.event_busy_rounded, size: 15, color: c.solarGold),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Unscheduled ($count)',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.ink),
                        ),
                      ),
                      Text(
                        'Date TBA',
                        style: ObservatoryType.mono(context, size: 10.5, color: c.inkMuted),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: c.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (ObservatoryMotion.isReduced(context))
            if (_expanded)
              Column(
                children: [
                  Divider(height: 1, color: c.hairline),
                  for (var i = 0; i < widget.assessments.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: 13, endIndent: 13, color: c.hairline),
                    _UnscheduledRow(
                      assessment: widget.assessments[i],
                      course: widget.schedule.findCourse(widget.assessments[i].courseId),
                      isReadOnly: widget.isReadOnly,
                      onTap: () => widget.onSelectAssessment(widget.assessments[i]),
                      onSetDate: () => widget.onSetDate(widget.assessments[i]),
                    ),
                  ],
                ],
              )
            else
              const SizedBox.shrink()
          else
            AnimatedCrossFade(
              duration: ObservatoryMotion.fast,
              sizeCurve: ObservatoryMotion.enterCurve,
              crossFadeState: _expanded ? CrossFadeState.showFirst : CrossFadeState.showSecond,
              firstChild: Column(
                children: [
                  Divider(height: 1, color: c.hairline),
                  for (var i = 0; i < widget.assessments.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: 13, endIndent: 13, color: c.hairline),
                    _UnscheduledRow(
                      assessment: widget.assessments[i],
                      course: widget.schedule.findCourse(widget.assessments[i].courseId),
                      isReadOnly: widget.isReadOnly,
                      onTap: () => widget.onSelectAssessment(widget.assessments[i]),
                      onSetDate: () => widget.onSetDate(widget.assessments[i]),
                    ),
                  ],
                ],
              ),
              secondChild: const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }
}

class _UnscheduledRow extends StatelessWidget {
  const _UnscheduledRow({
    required this.assessment,
    required this.course,
    required this.isReadOnly,
    required this.onTap,
    required this.onSetDate,
  });

  final Assessment assessment;
  final Course? course;
  final bool isReadOnly;
  final VoidCallback onTap;
  final VoidCallback onSetDate;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final subject = course?.displayName ?? assessment.courseName ?? assessment.type.label;

    return ObservatoryHoverTile(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      padding: const EdgeInsets.fromLTRB(13, 9, 8, 9),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  assessment.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.ink),
                ),
                const SizedBox(height: 1.5),
                Text(
                  subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                ),
              ],
            ),
          ),
          if (!isReadOnly) ...[
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: Size(0, MediaQuery.sizeOf(context).width < 600 ? ObservatoryTouch.mobileMin : 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MediaQuery.sizeOf(context).width < 600
                    ? MaterialTapTargetSize.padded
                    : MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onSetDate,
              child: const Text('Set date', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}
