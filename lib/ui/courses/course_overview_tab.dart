import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/util/external_url_guard.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../schedule/slot_editor_sheet.dart';
import '../shared/external_link_launcher.dart';

/// Overview tab (`UC-02.6`, `UC-02.7`): weekly slots, instructor metadata,
/// aliases/section, and Moodle Link/Unlink control.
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
    final slots = appState.schedule.slotsForCourse(course.id);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _MetaRow('Code', course.id.startsWith('course_') ? kUnknownDisplay : course.id),
                _MetaRow('Section', course.studentSection ?? kUnknownDisplay),
                _MetaRow('Credits', course.credits?.toString() ?? kUnknownDisplay),
                _MetaRow('Instructor', course.instructorName ?? kUnknownDisplay),
                _MetaRow('Email', course.instructorEmail ?? kUnknownDisplay),
                _MetaRow('Aliases', course.aliases.isEmpty ? kUnknownDisplay : course.aliases.join(', ')),
                _MetaRow('Moodle link', course.moodleId != null ? 'Linked (#${course.moodleId})' : 'Local only'),
              ],
            ),
          ),
        ),
        if (!isReadOnly && course.moodleId != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => ref
                  .read(coursesNotifierProvider.notifier)
                  .unlinkCourseFromMoodle(course.id),
              icon: const Icon(Icons.link_off_rounded, size: 17),
              label: const Text('Unlink from Moodle'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('Weekly classes (${slots.length})', style: Theme.of(context).textTheme.titleMedium)),
            if (!isReadOnly)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => showSlotEditor(
                  context,
                  appState: appState,
                  onSave: (s, {newCourseName}) =>
                      ref.read(coursesNotifierProvider.notifier).saveSlot(s, newCourseName: newCourseName),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add slot'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (slots.isEmpty)
          Text('No weekly classes set for this course.', style: TextStyle(fontSize: 13, color: c.inkMuted))
        else
          for (final s in slots)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                title: Text(
                  '${_dayNames[s.dayIndex.clamp(0, 6)]} ${s.startTime}–${s.endTime}',
                  style: ObservatoryType.mono(context, size: 13, weight: FontWeight.w600, color: c.ink),
                ),
                subtitle: Text(
                  '${s.slotType ?? 'Class'} · ${formatRoomLabel(s.room)}${s.weekParity != WeekParity.every ? ' · ${s.weekParity.label}' : ''}',
                  style: TextStyle(fontSize: 12, color: c.inkMuted),
                ),
                trailing: isReadOnly
                    ? null
                    : IconButton(
                        tooltip: 'Edit class slot',
                        onPressed: () => showSlotEditor(
                          context,
                          appState: appState,
                          existing: s,
                          onSave: (u, {newCourseName}) =>
                              ref.read(coursesNotifierProvider.notifier).saveSlot(u, newCourseName: newCourseName),
                          onDelete: (d) => ref.read(coursesNotifierProvider.notifier).deleteSlot(d.id),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
              ),
            ),
      ],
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
  void dispose() {
    _qCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final q = _qCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.posts
        : widget.posts.where((p) => p.subject.toLowerCase().contains(q) || p.message.toLowerCase().contains(q)).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        if (widget.posts.isNotEmpty) ...[
          TextField(
            controller: _qCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Search announcements…',
              prefixIcon: Icon(Icons.search_rounded, size: 18),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (filtered.isEmpty)
          Text(
            widget.posts.isEmpty
                ? 'No announcements synced for this course.'
                : 'No announcements match your search.',
            style: TextStyle(fontSize: 13, color: c.inkMuted),
          )
        else
          for (final p in filtered)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(p.subject, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink)),
                        ),
                        if (p.url != null)
                          IconButton(
                            tooltip: 'Open announcement',
                            onPressed: () => launchSafeExternalUrl(context, p.url),
                            icon: Icon(Icons.open_in_new_rounded, size: 16, color: c.accent),
                          ),
                      ],
                    ),
                    if (p.author != null)
                      Text(p.author!, style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
                    const SizedBox(height: 6),
                    Text(p.message, style: TextStyle(fontSize: 13, height: 1.4, color: c.ink)),
                  ],
                ),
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
        children: [
          SizedBox(width: 96, child: Text(label, style: TextStyle(fontSize: 12.5, color: c.inkMuted))),
          Expanded(child: Text(value, style: ObservatoryType.mono(context, size: 12.5, color: c.ink))),
        ],
      ),
    );
  }
}
