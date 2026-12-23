import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';

class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({
    super.key,
    required this.onSelectAssessment,
    required this.onSelectChange,
    required this.onOpenSettings,
    required this.onOpenSchedule,
    this.selectedId,
  });

  final String? selectedId;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ChangeEvent> onSelectChange;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSchedule;

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen> {
  String? _courseFilter;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final now = DateTime.now();

    final ordered = appState.radarAssessments(now).where((a) {
      if (_courseFilter != null && a.courseId != _courseFilter) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.toLowerCase();
        return a.title.toLowerCase().contains(q) ||
            (a.courseId?.toLowerCase().contains(q) ?? false) ||
            (a.courseName?.toLowerCase().contains(q) ?? false);
      }
      return true;
    }).toList();

    final upcoming = ordered.where((a) => a.isUpcomingAt(now)).toList();
    final nextUp = upcoming.isNotEmpty ? upcoming.first : null;
    final conflicts = appState.conflicts(now);
    final unseenChanges = appState.changes.where((e) => !e.seen).toList();

    final todayOrSoon = upcoming
        .where((a) {
          final d = a.daysUntil(now);
          return d != null && d <= 2;
        })
        .toList();
    final thisWeek = upcoming
        .where((a) {
          final d = a.daysUntil(now);
          return d != null && d > 2 && d <= 7;
        })
        .toList();
    final later = upcoming
        .where((a) {
          final d = a.daysUntil(now);
          return d == null || d > 7;
        })
        .toList();
    final past = ordered.where((a) => !a.isUpcomingAt(now)).take(12).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final paneWidth = constraints.maxWidth;
        final isCompact = paneWidth < 600;
        final showInlineSync = MediaQuery.sizeOf(context).width < 960 &&
            (appState.moodleConnected ||
                appState.gmailConnected ||
                appState.icsFeedUrls.isNotEmpty);

        return RefreshIndicator(
          onRefresh: () =>
              ref.read(appControllerProvider.notifier).syncAllSources(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              isCompact ? 16 : 24,
              20,
              isCompact ? 16 : 24,
              40,
            ),
            children: [
              // Responsive top action bar (zero overflow at 340px desktop-inspector & 360px mobile)
              if (isCompact) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Radar',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    _ThemeCycleButton(
                      mode: appState.themeMode,
                      onCycle: () => _cycleTheme(appState.themeMode),
                    ),
                    if (showInlineSync)
                      IconButton(
                        tooltip: 'Sync sources',
                        onPressed: appState.isSyncing
                            ? null
                            : () => ref
                                .read(appControllerProvider.notifier)
                                .syncAllSources(),
                        icon: appState.isSyncing
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: c.accent,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 20),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 38,
                        child: TextField(
                          onChanged: (v) => setState(() => _search = v),
                          style: const TextStyle(fontSize: 13.5),
                          decoration: InputDecoration(
                            hintText: 'Search assessments…',
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: c.inkMuted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(vertical: 0),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () => _showQuickAddDialog(context, appState),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
              ] else
                Row(
                  children: [
                    Text('Radar', style: Theme.of(context).textTheme.headlineSmall),
                    if (showInlineSync)
                      IconButton(
                        tooltip: 'Sync sources',
                        onPressed: appState.isSyncing
                            ? null
                            : () => ref
                                .read(appControllerProvider.notifier)
                                .syncAllSources(),
                        icon: appState.isSyncing
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: c.accent,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 20),
                      ),
                    const Spacer(),
                    SizedBox(
                      width: 230,
                      height: 38,
                      child: TextField(
                        onChanged: (v) => setState(() => _search = v),
                        style: const TextStyle(fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: 'Filter assessments…',
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: c.inkMuted,
                          ),
                          contentPadding: const EdgeInsets.symmetric(vertical: 0),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _ThemeCycleButton(
                      mode: appState.themeMode,
                      onCycle: () => _cycleTheme(appState.themeMode),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () => _showQuickAddDialog(context, appState),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
              const SizedBox(height: 18),

              // Focal Celestial Hero — v5's luminous glimmer/shine + v6 constellations
              CelestialSky(
                mode: appState.themeMode,
                child: Padding(
                  padding: EdgeInsets.all(isCompact ? 18 : 22),
                  child: nextUp == null
                      ? _EmptyNextUp(
                          connected:
                              appState.moodleConnected || appState.gmailConnected,
                          onConnect: widget.onOpenSettings,
                        )
                      : _NextUpBanner(
                          assessment: nextUp,
                          refDate: now,
                          course: appState.schedule.findCourse(nextUp.courseId),
                          isNarrow: paneWidth < 540,
                          onInspect: () => widget.onSelectAssessment(nextUp),
                          onOpenSchedule: widget.onOpenSchedule,
                        ),
                ),
              ),

        // Honest sync error bar (only if something actually failed)
        if (appState.syncErrors.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: c.critical.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.critical.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: c.critical),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    appState.syncErrors.first,
                    style: TextStyle(fontSize: 13, color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Live "What Changed" feed (Moodle grade diffs, attendance shifts, prof emails)
        if (unseenChanges.isNotEmpty) ...[
          const SizedBox(height: 20),
          _ChangesStrip(
            events: unseenChanges,
            onSelect: widget.onSelectChange,
            onMarkAllSeen: () =>
                ref.read(appControllerProvider.notifier).markAllChangesSeen(),
          ),
        ],

        // Conflict callout (only when 2 exams land within 48h)
        if (conflicts.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.high.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.high.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, size: 18, color: c.high),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${conflicts.first.first.title} and ${conflicts.first.second.title} are within ${conflicts.first.gapHours}h of each other.',
                    style: TextStyle(fontSize: 13, color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Course filter chips
        if (appState.courses.isNotEmpty) ...[
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('All courses'),
                selected: _courseFilter == null,
                onSelected: (_) => setState(() => _courseFilter = null),
              ),
              for (final course in appState.courses)
                FilterChip(
                  label: Text(course.id),
                  selected: _courseFilter == course.id,
                  avatar: CircleAvatar(
                    radius: 5,
                    backgroundColor: parseHexColor(course.colorHex),
                  ),
                  onSelected: (_) => setState(
                    () => _courseFilter =
                        _courseFilter == course.id ? null : course.id,
                  ),
                ),
            ],
          ),
        ],

        // Urgency-grouped assessment lists
        if (todayOrSoon.isNotEmpty) ...[
          const SizedBox(height: 22),
          _SectionGroup(
            title: 'Today & next 48 hours',
            items: todayOrSoon,
            refDate: now,
            schedule: appState.schedule,
            selectedId: widget.selectedId,
            onTap: widget.onSelectAssessment,
          ),
        ],
        if (thisWeek.isNotEmpty) ...[
          const SizedBox(height: 22),
          _SectionGroup(
            title: 'This week',
            items: thisWeek,
            refDate: now,
            schedule: appState.schedule,
            selectedId: widget.selectedId,
            onTap: widget.onSelectAssessment,
          ),
        ],
        if (later.isNotEmpty) ...[
          const SizedBox(height: 22),
          _SectionGroup(
            title: 'Upcoming',
            items: later,
            refDate: now,
            schedule: appState.schedule,
            selectedId: widget.selectedId,
            onTap: widget.onSelectAssessment,
          ),
        ],
        if (past.isNotEmpty) ...[
          const SizedBox(height: 22),
          _SectionGroup(
            title: 'Recent past',
            items: past,
            refDate: now,
            schedule: appState.schedule,
            selectedId: widget.selectedId,
            onTap: widget.onSelectAssessment,
          ),
        ],
            ],
          ),
        );
      },
    );
  }

  void _cycleTheme(AppThemeMode current) {
    final values = AppThemeMode.values;
    final next = values[(values.indexOf(current) + 1) % values.length];
    ref.read(appControllerProvider.notifier).setTheme(next);
  }

  Future<void> _showQuickAddDialog(BuildContext context, AppState state) async {
    final titleCtrl = TextEditingController();
    final dateCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    String? selectedCourse = state.courses.isNotEmpty ? state.courses.first.id : null;
    var selectedType = AssessmentType.classQuiz;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Add assessment'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'Title (e.g. Quiz 2)'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<AssessmentType>(
                      initialValue: selectedType,
                      decoration: const InputDecoration(labelText: 'Type'),
                      items: AssessmentType.values
                          .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedType = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: dateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Date (YYYY-MM-DD, optional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (state.courses.isNotEmpty)
                      DropdownButtonFormField<String?>(
                        initialValue: selectedCourse,
                        decoration: const InputDecoration(labelText: 'Course'),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('No course'),
                          ),
                          ...state.courses.map(
                            (c) => DropdownMenuItem<String?>(
                              value: c.id,
                              child: Text(
                                '${c.id} — ${c.name}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) => setDialogState(() => selectedCourse = v),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: roomCtrl,
                      decoration: const InputDecoration(labelText: 'Room (optional)'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final title = titleCtrl.text.trim();
                  if (title.isEmpty) return;
                  final course = state.schedule.findCourse(selectedCourse);
                  final a = Assessment(
                    id: 'manual:${DateTime.now().millisecondsSinceEpoch}',
                    courseId: course?.id,
                    courseName: course?.name,
                    title: title,
                    type: selectedType,
                    source: AssessmentSource.manual,
                    dateIso: dateCtrl.text.trim().isEmpty ? null : dateCtrl.text.trim(),
                    room: roomCtrl.text.trim().isEmpty ? null : roomCtrl.text.trim(),
                    provenanceNote: 'Added manually.',
                    updatedAtIso: DateTime.now().toUtc().toIso8601String(),
                  );
                  await ref
                      .read(appControllerProvider.notifier)
                      .upsertManualAssessment(a);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
    } finally {
      titleCtrl.dispose();
      dateCtrl.dispose();
      roomCtrl.dispose();
    }
  }
}

class _ThemeCycleButton extends StatelessWidget {
  const _ThemeCycleButton({required this.mode, required this.onCycle});

  final AppThemeMode mode;
  final VoidCallback onCycle;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final (icon, tooltip) = switch (mode) {
      AppThemeMode.solarDawn => (Icons.wb_sunny_outlined, 'Theme: Solar Dawn (tap to switch)'),
      AppThemeMode.obsidianNight => (Icons.nights_stay_outlined, 'Theme: Obsidian Night (tap to switch)'),
      AppThemeMode.pitchBlack => (Icons.auto_awesome_outlined, 'Theme: Pitch Black (tap to switch)'),
    };
    return IconButton(
      tooltip: tooltip,
      onPressed: onCycle,
      style: IconButton.styleFrom(
        backgroundColor: c.surfaceElevated,
        side: BorderSide(color: c.hairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: Icon(icon, size: 18, color: c.ink),
    );
  }
}

class _NextUpBanner extends StatelessWidget {
  const _NextUpBanner({
    required this.assessment,
    required this.refDate,
    required this.course,
    required this.isNarrow,
    required this.onInspect,
    required this.onOpenSchedule,
  });

  final Assessment assessment;
  final DateTime refDate;
  final Course? course;
  final bool isNarrow;
  final VoidCallback onInspect;
  final VoidCallback onOpenSchedule;

  @override
  Widget build(BuildContext context) {
    final days = assessment.daysUntil(refDate);
    final countdown = switch (days) {
      null => 'Date TBD',
      0 => 'Today',
      1 => 'Tomorrow',
      _ => 'In $days days',
    };
    final focusLine = assessment.warnings.isNotEmpty
        ? assessment.warnings.first
        : assessment.provenanceNote;

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ElevatedButton.icon(
          onPressed: onInspect,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF0F172A),
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: const Icon(Icons.menu_book_rounded, size: 16),
          label: const Text(
            'Inspect',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        OutlinedButton.icon(
          onPressed: onOpenSchedule,
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFF0F172A).withValues(alpha: 0.56),
            foregroundColor: Colors.white,
            side: BorderSide(color: Colors.white.withValues(alpha: 0.34)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: const Icon(Icons.calendar_today_rounded, size: 15),
          label: const Text(
            'Schedule',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ],
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // Iconic v5 warm gold "Up next" pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFACC15),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.bolt_rounded,
                    size: 14,
                    color: Color(0xFF0F172A),
                  ),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      'Up next · $countdown',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            // Translucent dark-glass course + type pill (blocks star bleed-through)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1224).withValues(alpha: 0.54),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.22),
                ),
              ),
              child: Text(
                [
                  if (course?.name != null)
                    course!.name
                  else if (assessment.courseId != null)
                    assessment.courseId!,
                  assessment.type.label,
                ].join(' · '),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Translucent dark-glass room pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1224).withValues(alpha: 0.54),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.20),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.place_outlined,
                    size: 13,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Room ${assessment.room ?? '—'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            if (assessment.submissionStatus != SubmissionStatus.unknown)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1224).withValues(alpha: 0.64),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: (assessment.submissionStatus ==
                                SubmissionStatus.notSubmitted
                            ? const Color(0xFFFDE047)
                            : const Color(0xFF6EE7B7))
                        .withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  assessment.submissionStatus.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: assessment.submissionStatus ==
                            SubmissionStatus.notSubmitted
                        ? const Color(0xFFFDE047)
                        : const Color(0xFF6EE7B7),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          assessment.title,
          style: ObservatoryType.display(
            context,
            size: isNarrow ? 21 : 26,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: Colors.white70,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '${assessment.dateIso ?? 'Date not set'}${assessment.startTime != null ? ' · ${assessment.startTime}' : ''}',
                    style: ObservatoryType.mono(
                      context,
                      size: 12.5,
                      color: Colors.white.withValues(alpha: 0.90),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (assessment.instructor != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.person_outline_rounded,
                    size: 15,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      assessment.instructor!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (focusLine != null && focusLine.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1224).withValues(alpha: 0.52),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 14,
                  color: Color(0xFFFDE047),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    focusLine,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Colors.white.withValues(alpha: 0.90),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    return InkWell(
      onTap: onInspect,
      borderRadius: BorderRadius.circular(12),
      child: isNarrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                details,
                const SizedBox(height: 14),
                actions,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: details),
                const SizedBox(width: 18),
                actions,
              ],
            ),
    );
  }
}

class _EmptyNextUp extends StatelessWidget {
  const _EmptyNextUp({required this.connected, required this.onConnect});

  final bool connected;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                connected ? 'Clear skies ahead' : 'Your academic radar is ready',
                style: ObservatoryType.display(
                  context,
                  size: 24,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                connected
                    ? 'No upcoming exams or unsubmitted deadlines right now.'
                    : 'Connect Moodle or an .ics calendar feed in Settings, or add an assessment to get started.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: Colors.white.withValues(alpha: 0.84),
                ),
              ),
            ],
          ),
        ),
        if (!connected)
          ElevatedButton(
            onPressed: onConnect,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF0F172A),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text(
              'Connect Moodle',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }
}

class _ChangesStrip extends StatelessWidget {
  const _ChangesStrip({
    required this.events,
    required this.onSelect,
    required this.onMarkAllSeen,
  });

  final List<ChangeEvent> events;
  final ValueChanged<ChangeEvent> onSelect;
  final VoidCallback onMarkAllSeen;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'What changed (${events.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onMarkAllSeen,
                  child: const Text('Mark seen'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.hairline),
          for (final ev in events.take(5))
            InkWell(
              onTap: () => onSelect(ev),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(
                  children: [
                    Icon(_iconFor(ev.kind), size: 17, color: c.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ev.courseId != null
                                ? '${ev.courseId} · ${ev.title}'
                                : ev.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: c.ink,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ev.summary,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.inkMuted,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  IconData _iconFor(ChangeKind kind) => switch (kind) {
    ChangeKind.gradeAdded || ChangeKind.gradeChanged => Icons.grade_outlined,
    ChangeKind.attendanceChanged => Icons.how_to_reg_outlined,
    ChangeKind.deadlineExtended => Icons.update_rounded,
    ChangeKind.submissionChanged => Icons.upload_file_outlined,
    ChangeKind.assignmentAdded => Icons.assignment_outlined,
    ChangeKind.forumPost => Icons.campaign_outlined,
    ChangeKind.professorEmail => Icons.mail_outline_rounded,
  };
}

class _SectionGroup extends StatelessWidget {
  const _SectionGroup({
    required this.title,
    required this.items,
    required this.refDate,
    required this.schedule,
    required this.selectedId,
    required this.onTap,
  });

  final String title;
  final List<Assessment> items;
  final DateTime refDate;
  final ScheduleData schedule;
  final String? selectedId;
  final ValueChanged<Assessment> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.hairline),
                _AssessmentRow(
                  assessment: items[i],
                  refDate: refDate,
                  course: schedule.findCourse(items[i].courseId),
                  selected: items[i].id == selectedId,
                  onTap: () => onTap(items[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AssessmentRow extends StatelessWidget {
  const _AssessmentRow({
    required this.assessment,
    required this.refDate,
    required this.course,
    required this.selected,
    required this.onTap,
  });

  final Assessment assessment;
  final DateTime refDate;
  final Course? course;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(course?.colorHex ?? '#2563EB');
    final days = assessment.daysUntil(refDate);
    final urgency = assessment.urgencyAt(refDate);

    return Material(
      color: selected ? c.accentSoft : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      assessment.title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (assessment.courseId != null)
                          Text(
                            assessment.courseId!,
                            style: ObservatoryType.mono(
                              context,
                              size: 11.5,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                        Text(
                          [
                            assessment.type.label,
                            assessment.room != null ? 'Room ${assessment.room}' : 'Room —',
                            if (assessment.submissionStatus != SubmissionStatus.unknown)
                              assessment.submissionStatus.label,
                          ].join(' · '),
                          style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    days == null
                        ? 'TBD'
                        : days < 0
                            ? '${days.abs()}d ago'
                            : days == 0
                                ? 'Today'
                                : '${days}d',
                    style: ObservatoryType.mono(
                      context,
                      size: 13,
                      weight: FontWeight.w600,
                      color: c.urgencyColor(urgency),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${assessment.dateIso ?? '—'}${assessment.startTime != null ? ' · ${assessment.startTime}' : ''}',
                    style: ObservatoryType.mono(context, size: 11.5),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
