import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../schedule/slot_editor_sheet.dart';
import '../shared/external_link_launcher.dart';

/// Overview tab (`UC-02.6`, `UC-02.7`): responsive 2-column summary (`>=720px`)
/// pairing Quick Glance + Course Details on the left with grouped Weekly Classes
/// on the right, stacking vertically on compact widths.
class CourseOverviewTab extends ConsumerWidget {
  const CourseOverviewTab({
    super.key,
    required this.course,
    required this.appState,
    required this.isReadOnly,
  });

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  final Course course;
  final AppState appState;
  final bool isReadOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.obs;
    final now = DateTime.now();
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final btnMinH = isCompact ? ObservatoryTouch.mobileMin : 38.0;
    final slots = appState.schedule.slotsForCourse(course.id);
    final upcoming = appState.assessments.where((a) {
      if (a.courseId != course.id) return false;
      final st = a.effectiveLifecycleState;
      final closed = st == AssessmentLifecycleState.dismissed ||
          st == AssessmentLifecycleState.submitted ||
          st == AssessmentLifecycleState.graded;
      return !closed && classifyAssessmentTime(a) != EventTimeKind.undated && a.isUpcomingAt(now);
    }).toList()
      ..sort((a, b) => a.dateIso!.trim().compareTo(b.dateIso!.trim()));
    final nextDue = upcoming.isEmpty ? null : upcoming.first;
    final attItems = appState.grades.where((g) => g.courseId == course.id && g.isAttendance && g.computedPercent != null).toList();
    final attPct = attItems.isEmpty ? null : attItems.first.computedPercent;
    final gradedCw = appState.grades.where((g) => g.courseId == course.id && !g.isAttendance && g.computedPercent != null).toList();
    final cwAvg = gradedCw.isEmpty ? null : gradedCw.fold<double>(0, (s, g) => s + g.computedPercent!) / gradedCw.length;

    BoxDecoration cardDeco() => BoxDecoration(
      color: c.surface, borderRadius: ObservatoryRadius.card, border: Border.all(color: c.hairline),
    );

    final glanceCard = Container(
      padding: const EdgeInsets.all(14), decoration: cardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Quick glance', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        _MetaRow(
          'Next due',
          nextDue == null
              ? kUnknownDisplay
              : formatInlineCardMeta([
                  nextDue.title,
                  formatHumanDate(nextDue.dateIso, now: now, useRelative: true),
                  formatAssessmentTimeBadge(nextDue),
                ]),
        ),
        _MetaRow('Coursework', cwAvg != null ? '${cwAvg.toStringAsFixed(1)}% (${gradedCw.length} graded)' : kUnknownDisplay),
        _MetaRow('Attendance', attPct != null ? '${attPct.toStringAsFixed(1)}% (target ${course.attendanceTargetPercent.toStringAsFixed(0)}%)' : kUnknownDisplay),
      ]),
    );

    final detailsCard = Container(
      padding: const EdgeInsets.all(14), decoration: cardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Course details', style: Theme.of(context).textTheme.titleMedium)),
              if (!isReadOnly && course.moodleId != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    minimumSize: Size(0, btnMinH),
                    tapTargetSize: isCompact ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => ref.read(coursesNotifierProvider.notifier).unlinkCourseFromMoodle(course.id),
                  icon: const Icon(Icons.link_off_rounded, size: 15),
                  label: const Text('Unlink', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _MetaRow('Code', course.id.startsWith('course_') ? kUnknownDisplay : course.id),
          _MetaRow('Section', course.studentSection ?? kUnknownDisplay),
          _MetaRow('Credits', course.credits?.toString() ?? kUnknownDisplay),
          _MetaRow('Instructor', course.instructorName ?? kUnknownDisplay),
          _MetaRow('Email', course.instructorEmail ?? kUnknownDisplay),
          _MetaRow('Aliases', course.aliases.isEmpty ? kUnknownDisplay : course.aliases.join(', ')),
          _MetaRow('Moodle link', course.moodleId != null ? 'Linked (#${course.moodleId})' : 'Local only'),
        ],
      ),
    );

    final classesCard = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: ObservatoryRadius.card,
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Weekly classes (${slots.length})', style: Theme.of(context).textTheme.titleMedium)),
              if (!isReadOnly)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: Size(0, btnMinH)),
                  onPressed: () => showSlotEditor(
                    context, appState: appState,
                    onSave: (s, {newCourseName}) =>
                        ref.read(coursesNotifierProvider.notifier).saveSlot(s, newCourseName: newCourseName),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Add slot'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (slots.isEmpty)
            Text('No weekly classes set for this course.', style: TextStyle(fontSize: 13, color: c.inkMuted))
          else
            for (var i = 0; i < slots.length; i++) ...[
              if (i > 0) Divider(height: 14, color: c.hairline),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_dayNames[slots[i].dayIndex.clamp(0, 6)]} ${slots[i].startTime}–${slots[i].endTime}',
                          style: ObservatoryType.mono(context, size: 13, weight: FontWeight.w600, color: c.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatInlineCardMeta([
                            slots[i].slotType ?? 'Class',
                            formatRoomLabel(slots[i].room),
                            if (slots[i].weekParity != WeekParity.every) slots[i].weekParity.label,
                          ]),
                          style: TextStyle(fontSize: 12, color: c.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  if (!isReadOnly)
                    SizedBox(
                      width: isCompact ? ObservatoryTouch.mobileMin : 40,
                      height: isCompact ? ObservatoryTouch.mobileMin : 40,
                      child: IconButton(
                        tooltip: 'Edit class slot',
                        onPressed: () => showSlotEditor(
                          context, appState: appState, existing: slots[i],
                          onSave: (u, {newCourseName}) =>
                              ref.read(coursesNotifierProvider.notifier).saveSlot(u, newCourseName: newCourseName),
                          onDelete: (d) => ref.read(coursesNotifierProvider.notifier).deleteSlot(d.id),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                    ),
                ],
              ),
            ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 720) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(children: [glanceCard, const SizedBox(height: 14), detailsCard])),
                  const SizedBox(width: 14),
                  Expanded(child: classesCard),
                ],
              ),
            ],
          );
        }
        final bottomPad = 28.0 + MediaQuery.paddingOf(context).bottom;
        return ListView(
          padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPad),
          children: [glanceCard, const SizedBox(height: 14), classesCard, const SizedBox(height: 14), detailsCard],
        );
      },
    );
  }
}

/// Course Announcements tab (`UC-02.7`) with instant local keyword search.
class CourseAnnouncementsTab extends StatefulWidget {
  const CourseAnnouncementsTab({super.key, required this.posts});
  final List<ForumPost> posts;

  @override
  State<CourseAnnouncementsTab> createState() => _CourseAnnouncementsTabState();
}

class _CourseAnnouncementsTabState extends State<CourseAnnouncementsTab> {
  final _qCtrl = TextEditingController();

  @override
  void dispose() { _qCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final q = _qCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.posts
        : widget.posts.where((p) => p.subject.toLowerCase().contains(q) || p.message.toLowerCase().contains(q)).toList();

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final bottomPad = 28.0 + MediaQuery.paddingOf(context).bottom;

    return ListView(
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPad),
      children: [
        if (widget.posts.isNotEmpty) ...[
          TextField(
            controller: _qCtrl, onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(isDense: true, hintText: 'Search announcements…', prefixIcon: Icon(Icons.search_rounded, size: 18)),
          ),
          const SizedBox(height: 12),
        ],
        if (filtered.isEmpty)
          Text(widget.posts.isEmpty ? 'No announcements synced for this course.' : 'No announcements match your search.',
              style: TextStyle(fontSize: 13, color: c.inkMuted))
        else
          for (final p in filtered)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(p.subject, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink))),
                    if (p.url != null)
                      SizedBox(
                        width: isCompact ? ObservatoryTouch.mobileMin : 40,
                        height: isCompact ? ObservatoryTouch.mobileMin : 40,
                        child: IconButton(
                          tooltip: 'Open announcement',
                          onPressed: () => launchSafeExternalUrl(context, p.url),
                          icon: Icon(Icons.open_in_new_rounded, size: 16, color: c.accent),
                        ),
                      ),
                  ]),
                  if (p.author != null) Text(p.author!, style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
                  const SizedBox(height: 6),
                  Text(p.message, style: TextStyle(fontSize: 13, height: 1.4, color: c.ink)),
                ]),
              ),
            ),
      ],
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 92, child: Text(label, style: TextStyle(fontSize: 12.5, color: c.inkMuted))),
          Expanded(child: Text(value, style: ObservatoryType.mono(context, size: 12.5, color: c.ink))),
        ],
      ),
    );
  }
}
