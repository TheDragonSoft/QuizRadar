import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';

/// Native desktop-density horizontal assessment row (`54–58px`) for grouped
/// hairline containers: `3px` subject color bar, 2-line subject-first stack,
/// aligned mono Date/Time & responsive Room, status/topic pill, hover/focus
/// quick actions, and right-click context menu.
class RadarDesktopRow extends StatefulWidget {
  const RadarDesktopRow({
    super.key,
    required this.assessment,
    required this.course,
    required this.isSelected,
    required this.hasOverride,
    required this.isReadOnly,
    required this.onTap,
    required this.onToggleDone,
    required this.onDismissOrRestore,
    required this.onTogglePin,
    required this.onEdit,
    this.completedTopicsCount = 0,
    this.totalTopicsCount = 0,
  });

  final Assessment assessment;
  final Course? course;
  final bool isSelected, hasOverride, isReadOnly;
  final int completedTopicsCount, totalTopicsCount;
  final VoidCallback onTap, onToggleDone, onDismissOrRestore, onTogglePin, onEdit;

  @override
  State<RadarDesktopRow> createState() => _RadarDesktopRowState();
}

class _RadarDesktopRowState extends State<RadarDesktopRow> {
  bool _hovered = false;
  bool _focused = false;

  Future<void> _showContextMenu(Offset globalPos) async {
    if (widget.isReadOnly) return;
    final a = widget.assessment;
    final life = a.effectiveLifecycleState;
    final isDone = life == AssessmentLifecycleState.submitted || life == AssessmentLifecycleState.graded;
    final isDismissed = life == AssessmentLifecycleState.dismissed;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(globalPos & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(value: 'done', child: Text(isDone ? 'Mark active' : 'Mark done')),
        const PopupMenuItem(value: 'edit', child: Text('Edit')),
        PopupMenuItem(value: 'pin', child: Text(a.isPinned ? 'Unpin' : 'Pin')),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'dismiss', child: Text(isDismissed ? 'Restore' : 'Dismiss')),
      ],
    );
    if (!mounted || chosen == null) return;
    switch (chosen) {
      case 'done': widget.onToggleDone();
      case 'edit': widget.onEdit();
      case 'pin': widget.onTogglePin();
      case 'dismiss': widget.onDismissOrRestore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final a = widget.assessment;
    final now = DateTime.now();
    final subjectColor = parseHexColor(widget.course?.colorHex ?? kDefaultCourseColorHex);
    final subjectLabel = widget.course?.displayName ?? a.courseName ?? a.type.label;
    final life = a.effectiveLifecycleState;
    final isDone = life == AssessmentLifecycleState.submitted || life == AssessmentLifecycleState.graded;
    final isDismissed = life == AssessmentLifecycleState.dismissed;
    final isConflict = life == AssessmentLifecycleState.conflicted ||
        a.effectiveConfidence == ConfidenceTier.conflicted;
    final timeKind = classifyAssessmentTime(a);
    final timeBadge = formatAssessmentTimeBadge(a);
    final datePart = timeKind == EventTimeKind.undated
        ? 'Date TBA'
        : formatInlineCardMeta([formatHumanDate(a.dateIso, now: now, useRelative: true), timeBadge]);
    final roomPart = formatRoomLabel(a.room);
    final hasRoom = roomPart != kUnknownDisplay;
    final showQuickActions = !widget.isReadOnly && (_hovered || _focused || widget.isSelected);
    final secondaryInk = isDark ? c.inkSecondary : c.inkMuted;

    final (String? statusText, Color statusFg, Color statusBg) = isConflict
        ? ('Conflict', c.critical, c.critical.withValues(alpha: 0.14))
        : isDone
            ? (life.label, c.calm, c.calm.withValues(alpha: 0.14))
            : a.submissionStatus == SubmissionStatus.notSubmitted
                ? ('Not submitted', c.solarGold, c.solarGold.withValues(alpha: 0.14))
                : (null, secondaryInk, Colors.transparent);

    final bg = widget.isSelected
        ? c.accentSoft
        : (_hovered ? c.surfaceHover : Colors.transparent);

    return Semantics(
      selected: widget.isSelected,
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (d) => _showContextMenu(d.globalPosition),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (v) { if (_focused != v) setState(() => _focused = v); },
            child: Material(
              color: bg,
              child: InkWell(
                onTap: widget.onTap,
                hoverColor: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  decoration: BoxDecoration(border: _focused ? Border.all(color: c.accent, width: 1.5) : null),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
                      final effW = box.maxWidth / scale;
                      final showInlineActions = showQuickActions && effW >= 540;
                      final showRoomCol = hasRoom && effW >= 540;
                      final showTopicCol = widget.totalTopicsCount > 0 && effW >= (showInlineActions ? 620 : 480);
                      return Row(
                        children: [
                          Container(
                            width: 3, height: 34,
                            decoration: BoxDecoration(
                              color: isDismissed ? c.inkMuted : (isConflict ? c.critical : subjectColor),
                              borderRadius: ObservatoryRadius.pill,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(children: [
                                  if (a.isPinned) ...[Icon(Icons.push_pin_rounded, size: 12, color: c.solarGold), const SizedBox(width: 4)],
                                  Flexible(
                                    child: Text(
                                      subjectLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5, fontWeight: FontWeight.w700,
                                        color: isDark ? Color.lerp(subjectColor, Colors.white, 0.36)! : Color.lerp(subjectColor, Colors.black, 0.14)!,
                                      ),
                                    ),
                                  ),
                                  if (widget.hasOverride) ...[const SizedBox(width: 6), _MicroBadge('Edited', c.accent)]
                                  else if (!isConflict && a.effectiveConfidence == ConfidenceTier.inferred) ...[const SizedBox(width: 6), _MicroBadge('Inferred', c.high)],
                                ]),
                                const SizedBox(height: 2),
                                Text(
                                  a.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5, fontWeight: FontWeight.w700,
                                    color: isDismissed ? c.inkMuted : c.ink,
                                    decoration: isDone ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: effW < 480 ? 150 : 220),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  datePart, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w600,
                                      color: timeKind == EventTimeKind.timeTba ? c.solarGold : secondaryInk),
                                ),
                                if (showRoomCol) ...[
                                  const SizedBox(height: 2),
                                  Text(roomPart, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: ObservatoryType.mono(context, size: 10.5, color: c.inkMuted)),
                                ],
                              ],
                            ),
                          ),
                          if (statusText != null && effW >= 440) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: statusBg, borderRadius: ObservatoryRadius.pill),
                              child: Text(statusText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusFg)),
                            ),
                          ],
                          if (showTopicCol) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(color: c.surfaceElevated, borderRadius: ObservatoryRadius.pill, border: Border.all(color: c.hairline)),
                              child: Text('${widget.completedTopicsCount}/${widget.totalTopicsCount}',
                                  style: ObservatoryType.mono(context, size: 10.5, weight: FontWeight.w700, color: c.inkMuted)),
                            ),
                          ],
                          if (showInlineActions) ...[
                            const SizedBox(width: 6),
                            _RowIconBtn(tooltip: isDone ? 'Mark active' : 'Mark done', icon: isDone ? Icons.undo_rounded : Icons.check_circle_outline_rounded, color: isDone ? c.calm : c.inkMuted, onPressed: widget.onToggleDone),
                            _RowIconBtn(tooltip: a.isPinned ? 'Unpin' : 'Pin', icon: a.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: a.isPinned ? c.solarGold : c.inkMuted, onPressed: widget.onTogglePin),
                            _RowIconBtn(tooltip: 'Edit', icon: Icons.edit_outlined, color: c.inkMuted, onPressed: widget.onEdit),
                          ] else if (showQuickActions) ...[
                            const SizedBox(width: 4),
                            _RowIconBtn(tooltip: isDone ? 'Mark active' : 'Mark done', icon: isDone ? Icons.undo_rounded : Icons.check_circle_outline_rounded, color: isDone ? c.calm : c.inkMuted, onPressed: widget.onToggleDone),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MicroBadge extends StatelessWidget {
  const _MicroBadge(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: ObservatoryRadius.pill),
    child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
  );
}

class _RowIconBtn extends StatelessWidget {
  const _RowIconBtn({required this.tooltip, required this.icon, required this.color, required this.onPressed});
  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip, constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    padding: EdgeInsets.zero, onPressed: onPressed, icon: Icon(icon, size: 16, color: color),
  );
}
