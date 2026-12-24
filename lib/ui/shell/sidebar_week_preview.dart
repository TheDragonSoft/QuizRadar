import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Compact Semester switcher pill for the desktop sidebar (`UC-01.5`).
class SemesterSwitcherPill extends ConsumerWidget {
  const SemesterSwitcherPill({super.key, required this.onManageSemesters});

  final VoidCallback onManageSemesters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.obs;
    final semState = ref.watch(semesterNotifierProvider).valueOrNull;
    if (semState == null) return const SizedBox.shrink();
    final viewing = semState.viewingSemester;

    return PopupMenuButton<String>(
      tooltip: 'Switch semester',
      onSelected: (val) async {
        if (val == '__manage__') {
          onManageSemesters();
          return;
        }
        final target = semState.semesters.firstWhere((s) => s.id == val);
        final notifier = ref.read(semesterNotifierProvider.notifier);
        if (target.isArchived) {
          notifier.inspectSemester(target.id);
        } else {
          await notifier.switchActiveSemester(target.id);
        }
      },
      itemBuilder: (_) => [
        for (final s in semState.semesters)
          PopupMenuItem(
            value: s.id,
            child: Row(
              children: [
                Icon(
                  s.isArchived
                      ? Icons.archive_outlined
                      : (s.isActive ? Icons.check_circle_rounded : Icons.radio_button_unchecked),
                  size: 16,
                  color: s.isActive ? c.accent : c.inkMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.isArchived ? '${s.name} (Archived)' : s.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '__manage__',
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 16),
              SizedBox(width: 8),
              Text('Manage semesters'),
            ],
          ),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: ObservatoryRadius.chip,
          border: Border.all(color: c.hairline),
        ),
        child: Row(
          children: [
            Icon(
              viewing.isArchived ? Icons.archive_outlined : Icons.calendar_today_outlined,
              size: 14,
              color: viewing.isArchived ? c.high : c.accent,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                viewing.name,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.unfold_more_rounded, size: 15, color: c.inkMuted),
          ],
        ),
      ),
    );
  }
}

/// Compact "Week's Assessments" preview for the desktop sidebar.
class WeekSidebarPreview extends StatelessWidget {
  const WeekSidebarPreview({
    super.key,
    required this.appState,
    required this.onSelectAssessment,
  });

  final AppState appState;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final allWeekItems = appState.radarAssessments(now).where((a) {
      final d = a.daysUntil(now);
      return d != null && d >= 0 && d <= 7;
    }).toList();
    final visibleItems = allWeekItems.take(4).toList();
    final overflowCount = allWeekItems.length - visibleItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.bolt_rounded, size: 14, color: c.accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                "Week's Assessments",
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (allWeekItems.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  '${allWeekItems.length}',
                  style: ObservatoryType.mono(context, size: 10.5, weight: FontWeight.w600, color: c.accent),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (visibleItems.isEmpty)
          Text('Nothing due in the next 7 days.', style: TextStyle(fontSize: 11.5, color: c.inkMuted))
        else ...[
          for (final a in visibleItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: _WeekMiniItem(
                assessment: a,
                course: appState.schedule.findCourse(a.courseId),
                onTap: () => onSelectAssessment(a),
              ),
            ),
          if (overflowCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('+$overflowCount more this week', style: TextStyle(fontSize: 11, color: c.inkMuted)),
            ),
        ],
      ],
    );
  }
}

class _WeekMiniItem extends StatelessWidget {
  const _WeekMiniItem({required this.assessment, required this.course, required this.onTap});

  final Assessment assessment;
  final Course? course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final dotColor = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    return Material(
      color: c.surface,
      borderRadius: ObservatoryRadius.chip,
      child: InkWell(
        onTap: onTap,
        borderRadius: ObservatoryRadius.chip,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: ObservatoryRadius.chip,
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      course?.displayName ?? assessment.courseName ?? assessment.type.label,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(assessment.title, style: TextStyle(fontSize: 11.5, color: c.inkMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(
                '${assessment.dateIso ?? kUnknownDisplay}${assessment.startTime != null ? ' · ${assessment.startTime}' : ''}',
                style: ObservatoryType.mono(context, size: 10),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
