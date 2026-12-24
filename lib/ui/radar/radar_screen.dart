import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import 'assessment_form_sheet.dart';
import 'radar_assessment_card.dart';
import 'radar_briefing_header.dart';
import 'radar_changes_strip.dart';
import 'radar_empty_and_alerts.dart';
import 'radar_filter_bar.dart';

/// Academic Radar master workspace (`UC-04.1`–`04.2`, `UC-08.6`, `UC-09.1`–`09.2`).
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
  RadarTimeBucket _bucket = RadarTimeBucket.upcoming;
  RadarTypeFilter _typeFilter = RadarTypeFilter.all;
  String? _courseFilter;
  final _searchCtrl = TextEditingController();
  final _listFocusNode = FocusNode(debugLabel: 'radar_list');

  @override
  void dispose() {
    _searchCtrl.dispose();
    _listFocusNode.dispose();
    super.dispose();
  }

  List<Assessment> _applyFilters(AppState appState, DateTime now) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return appState.radarAssessments(now).where((a) {
      final life = a.effectiveLifecycleState;
      final days = a.daysUntil(now);
      final bucketOk = switch (_bucket) {
        RadarTimeBucket.upcoming => life != AssessmentLifecycleState.dismissed && a.isUpcomingAt(now),
        RadarTimeBucket.next48h => life != AssessmentLifecycleState.dismissed && days != null && days >= 0 && days <= 2,
        RadarTimeBucket.thisWeek => life != AssessmentLifecycleState.dismissed && days != null && days >= 0 && days <= 7,
        RadarTimeBucket.undated => life != AssessmentLifecycleState.dismissed && a.dateIso == null,
        RadarTimeBucket.past => life != AssessmentLifecycleState.dismissed && !a.isUpcomingAt(now) && a.dateIso != null,
        RadarTimeBucket.dismissed => life == AssessmentLifecycleState.dismissed,
      };
      if (!bucketOk) return false;
      if (_courseFilter != null && a.courseId != _courseFilter) return false;

      final typeOk = switch (_typeFilter) {
        RadarTypeFilter.all => true,
        RadarTypeFilter.quizzes => a.type == AssessmentType.classQuiz || a.type == AssessmentType.onlineQuiz,
        RadarTypeFilter.exams => a.type == AssessmentType.midtermExam || a.type == AssessmentType.finalExam,
        RadarTypeFilter.labs => a.type == AssessmentType.labAssessment,
        RadarTypeFilter.assignments => a.type == AssessmentType.assignment,
        RadarTypeFilter.conflicts => life == AssessmentLifecycleState.conflicted || a.effectiveConfidence == ConfidenceTier.conflicted,
      };
      if (!typeOk) return false;
      if (q.isEmpty) return true;

      final course = appState.schedule.findCourse(a.courseId);
      final hay = [
        a.title,
        a.courseId ?? '',
        a.courseName ?? '',
        course?.displayName ?? '',
        ...?course?.aliases,
        a.room ?? '',
        ...a.topics,
        appState.overrides[a.id]?.userNotes ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _toggleDoneWithUndo(Assessment a) async {
    final isDone = a.effectiveLifecycleState == AssessmentLifecycleState.submitted ||
        a.effectiveLifecycleState == AssessmentLifecycleState.graded;
    final radar = ref.read(radarNotifierProvider.notifier);
    final snap = await radar.markSubmitted(a.id, submitted: !isDone);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(isDone ? 'Marked active: ${a.title}' : 'Marked done: ${a.title}'),
          action: SnackBarAction(label: 'Undo', onPressed: () => radar.restoreAssessment(snap)),
        ),
      );
  }

  Future<void> _dismissOrRestoreWithUndo(Assessment a) async {
    final isDismissed = a.effectiveLifecycleState == AssessmentLifecycleState.dismissed;
    final radar = ref.read(radarNotifierProvider.notifier);
    final snap = isDismissed
        ? await radar.markSubmitted(a.id, submitted: false)
        : await radar.dismissAssessment(a.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(isDismissed ? 'Restored: ${a.title}' : 'Dismissed: ${a.title}'),
          action: SnackBarAction(label: 'Undo', onPressed: () => radar.restoreAssessment(snap)),
        ),
      );
  }

  void _stepSelection(List<Assessment> items, int delta) {
    if (items.isEmpty) return;
    final curIdx = widget.selectedId == null
        ? -1
        : items.indexWhere((a) => a.id == widget.selectedId);
    final nextIdx = curIdx < 0 ? 0 : (curIdx + delta).clamp(0, items.length - 1);
    widget.onSelectAssessment(items[nextIdx]);
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final now = DateTime.now();
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final isReadOnly = appState.isViewingArchived;
    final showInlineSync = isCompact &&
        (appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty);

    final todayBriefing = ScheduleResolver.todayBriefing(
      nowLocal: now,
      courses: appState.courses,
      slots: appState.slots,
      exceptions: appState.scheduleExceptions,
      semester: appState.viewingSemester,
    );
    final urgent48h = appState.assessments.where((a) {
      final l = a.effectiveLifecycleState;
      if (l == AssessmentLifecycleState.dismissed || l == AssessmentLifecycleState.submitted || l == AssessmentLifecycleState.graded) {
        return false;
      }
      final d = a.daysUntil(now);
      return d != null && d >= 0 && d <= 2;
    }).length;
    final conflictCount = appState.assessments.where((a) =>
        a.effectiveLifecycleState == AssessmentLifecycleState.conflicted ||
        a.effectiveConfidence == ConfidenceTier.conflicted).length;
    const detector = ConflictDetector();
    final crunches = detector.detectCrunchClusters(
      appState.assessments,
      refDate: now,
      courses: appState.courses,
    );
    final collisions = detector.detectClassCollisions(
      assessments: appState.assessments,
      schedule: appState.schedule,
      exceptions: appState.scheduleExceptions,
      refDate: now,
      weekAAnchorIso: appState.viewingSemester?.weekAAnchorIso,
    );
    final unseenChanges = appState.changes.where((e) => !e.seen).toList();
    final visible = _applyFilters(appState, now);

    return Focus(
      focusNode: _listFocusNode,
      onKeyEvent: (_, ev) {
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.arrowDown) {
          _stepSelection(visible, 1);
          return KeyEventResult.handled;
        }
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.arrowUp) {
          _stepSelection(visible, -1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(isCompact ? 14 : 22, 16, isCompact ? 14 : 22, 28),
        children: [
          RadarBriefingHeader(
            themeMode: appState.themeMode,
            semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
            todayBriefing: todayBriefing,
            urgent48hCount: urgent48h,
            isSyncing: appState.isSyncing,
            isReadOnly: isReadOnly,
            showInlineSync: showInlineSync,
            lastSyncSummary: appState.lastSyncSummary,
            onAddAssessment: () => showAssessmentFormSheet(context),
            onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
            onOpenSchedule: widget.onOpenSchedule,
          ),
          const SizedBox(height: 14),
          if (conflictCount > 0 || crunches.isNotEmpty || collisions.isNotEmpty) ...[
            RadarConflictBanner(
              conflictCount: conflictCount,
              crunches: crunches,
              collisions: collisions,
              onInspectConflicts: conflictCount > 0
                  ? () => setState(() => _typeFilter = RadarTypeFilter.conflicts)
                  : null,
            ),
            const SizedBox(height: 12),
          ],
          if (unseenChanges.isNotEmpty) ...[
            RadarChangesStrip(
              events: unseenChanges,
              schedule: appState.schedule,
              isReadOnly: isReadOnly,
              onSelect: widget.onSelectChange,
              onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
            ),
            const SizedBox(height: 12),
          ],
          RadarFilterBar(
            bucket: _bucket,
            typeFilter: _typeFilter,
            courseFilter: _courseFilter,
            courses: appState.courses,
            searchCtrl: _searchCtrl,
            conflictCount: conflictCount,
            onBucketChanged: (b) => setState(() => _bucket = b),
            onTypeChanged: (t) => setState(() => _typeFilter = t),
            onCourseChanged: (cid) => setState(() => _courseFilter = cid),
            onSearchChanged: (_) => setState(() {}),
            onReset: () => setState(() {
              _bucket = RadarTimeBucket.upcoming;
              _typeFilter = RadarTypeFilter.all;
              _courseFilter = null;
              _searchCtrl.clear();
            }),
          ),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            RadarEmptyState(
              hasAnyAssessments: appState.assessments.isNotEmpty,
              hasConnectedSources: appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty,
              isReadOnly: isReadOnly,
              onResetFilters: () => setState(() {
                _bucket = RadarTimeBucket.upcoming;
                _typeFilter = RadarTypeFilter.all;
                _courseFilter = null;
                _searchCtrl.clear();
              }),
              onOpenSettings: widget.onOpenSettings,
              onImportTimetable: () => showTimetableImport(context),
              onAddAssessment: () => showAssessmentFormSheet(context),
            )
          else
            for (final a in visible)
              Padding(
                key: ValueKey('card_${a.id}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: RadarAssessmentCard(
                  assessment: a,
                  course: appState.schedule.findCourse(a.courseId),
                  isSelected: widget.selectedId == a.id,
                  hasOverride: (appState.overrides[a.id]?.overriddenFields.isNotEmpty ?? false),
                  isCompact: isCompact,
                  isReadOnly: isReadOnly,
                  onTap: () => widget.onSelectAssessment(a),
                  onToggleDone: () => _toggleDoneWithUndo(a),
                  onDismissOrRestore: () => _dismissOrRestoreWithUndo(a),
                  onTogglePin: () => ref.read(radarNotifierProvider.notifier).togglePin(a.id),
                  onEdit: () => showAssessmentFormSheet(context, existing: a),
                ),
              ),
          if (appState.syncErrors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(appState.syncErrors.first, style: TextStyle(fontSize: 12, color: c.critical)),
          ],
        ],
      ),
    );
  }
}
