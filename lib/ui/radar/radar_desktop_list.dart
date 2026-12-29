import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../schedule/schedule_unscheduled_shelf.dart';
import 'radar_assessment_card.dart';
import 'radar_desktop_row.dart';
import 'radar_filters_helper.dart';
import 'radar_grouping_helper.dart';
import 'radar_mobile_filters.dart';

/// Builds grouped assessment sections for Desktop (native compact horizontal
/// rows in hairline containers) and Tablet (tactile cards), plus the
/// collapsible unscheduled shelf for undated items.
List<Widget> buildRadarDesktopGroups({
  required BuildContext context,
  required AppState appState,
  required List<RadarAssessmentGroup> groups,
  required List<Assessment> undated,
  required bool isReadOnly,
  required bool useDenseRows,
  required String? selectedId,
  required bool unscheduledExpanded,
  required Map<String, GlobalKey> rowKeys,
  required ValueChanged<bool> onUnscheduledExpandedChanged,
  required ValueChanged<Assessment> onSelectAssessment,
  required ValueChanged<Assessment> onToggleDone,
  required ValueChanged<Assessment> onDismissOrRestore,
  required ValueChanged<Assessment> onTogglePin,
  required ValueChanged<Assessment> onEdit,
}) {
  final c = context.obs;

  Widget itemWidget(Assessment a) {
    final (doneTopics, totalTopics) = topicProgressFor(a, appState);
    final hasOv = appState.overrides[a.id]?.overriddenFields.isNotEmpty ?? false;
    final course = appState.schedule.findCourse(a.courseId);
    final key = rowKeys.putIfAbsent(a.id, GlobalKey.new);
    if (useDenseRows) {
      return RadarDesktopRow(
        key: key,
        assessment: a,
        course: course,
        isSelected: selectedId == a.id,
        isReadOnly: isReadOnly,
        hasOverride: hasOv,
        completedTopicsCount: doneTopics,
        totalTopicsCount: totalTopics,
        onTap: () => onSelectAssessment(a),
        onToggleDone: () => onToggleDone(a),
        onDismissOrRestore: () => onDismissOrRestore(a),
        onTogglePin: () => onTogglePin(a),
        onEdit: () => onEdit(a),
      );
    }
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 10),
      child: RadarAssessmentCard(
        assessment: a,
        course: course,
        isSelected: selectedId == a.id,
        isCompact: false,
        isReadOnly: isReadOnly,
        hasOverride: hasOv,
        completedTopicsCount: doneTopics,
        totalTopicsCount: totalTopics,
        onTap: () => onSelectAssessment(a),
        onToggleDone: () => onToggleDone(a),
        onDismissOrRestore: () => onDismissOrRestore(a),
        onTogglePin: () => onTogglePin(a),
        onEdit: () => onEdit(a),
      ),
    );
  }

  final out = <Widget>[];
  for (final group in groups) {
    out.add(MobileDateSplitter(
      label: group.label,
      count: group.items.length,
      dotColor: group.dotColor,
      padding: const EdgeInsets.fromLTRB(2, 12, 2, 7),
    ));
    if (useDenseRows) {
      out.add(Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: ObservatoryRadius.card,
          border: Border.all(color: c.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < group.items.length; i++) ...[
              if (i > 0) Divider(height: 1, color: c.hairline),
              itemWidget(group.items[i]),
            ],
          ],
        ),
      ));
    } else {
      out.addAll(group.items.map(itemWidget));
    }
  }
  if (undated.isNotEmpty) {
    out.add(Padding(
      padding: const EdgeInsets.only(top: 10),
      child: ScheduleUnscheduledShelf(
        assessments: undated,
        schedule: appState.schedule,
        isReadOnly: isReadOnly,
        expanded: unscheduledExpanded,
        onExpandedChanged: onUnscheduledExpandedChanged,
        onSelectAssessment: onSelectAssessment,
        onSetDate: onEdit,
      ),
    ));
  }
  return out;
}
