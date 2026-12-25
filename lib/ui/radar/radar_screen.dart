import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import '../shared/observatory_ui.dart';
import '../shell/desktop_command_bar.dart';
import 'assessment_form_sheet.dart';
import 'radar_assessment_card.dart';
import 'radar_briefing_header.dart';
import 'radar_changes_strip.dart';
import 'radar_empty_and_alerts.dart';
import 'radar_filter_bar.dart';
import 'radar_filters_helper.dart';
import 'radar_mobile_body.dart';
import 'radar_mobile_card.dart';
import 'radar_mobile_filters.dart';
import 'radar_pulse_column.dart';

/// Academic Radar master workspace (`UC-04.1`–`04.2`, `UC-08.6`, `UC-09.1`–`09.2`).
class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({
    super.key, required this.onSelectAssessment, required this.onSelectChange,
    required this.onOpenSettings, required this.onOpenSchedule,
    this.onOpenScheduleDate, this.onOpenPalette, this.selectedId,
  });

  final String? selectedId;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<ChangeEvent> onSelectChange;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSchedule;
  final ValueChanged<DateTime>? onOpenScheduleDate;
  final VoidCallback? onOpenPalette;

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen> {
  RadarTimeBucket _bucket = RadarTimeBucket.upcoming;
  RadarTypeFilter _typeFilter = RadarTypeFilter.all;
  String? _courseFilter;
  bool _mobileSearchOpen = false;
  final _searchCtrl = TextEditingController();
  final _listFocusNode = FocusNode(debugLabel: 'radar_list');

  @override
  void dispose() {
    _searchCtrl.dispose();
    _listFocusNode.dispose();
    super.dispose();
  }

  List<Assessment> _applyFilters(AppState appState, DateTime now, RadarTypeFilter typeFilter) => filterRadarAssessments(
    appState: appState, now: now, bucket: _bucket, typeFilter: typeFilter,
    courseFilter: _courseFilter, query: _searchCtrl.text,
  );

  Future<void> _toggleDoneWithUndo(Assessment a) async {
    final isDone = a.effectiveLifecycleState == AssessmentLifecycleState.submitted ||
        a.effectiveLifecycleState == AssessmentLifecycleState.graded;
    final radar = ref.read(radarNotifierProvider.notifier);
    final snap = await radar.markSubmitted(a.id, submitted: !isDone);
    if (!mounted) return;
    showObservatoryToast(context, isDone ? 'Marked active: ${a.title}' : 'Marked done: ${a.title}',
        actionLabel: 'Undo', onAction: () => radar.restoreAssessment(snap));
  }

  Future<void> _dismissOrRestoreWithUndo(Assessment a) async {
    final isDismissed = a.effectiveLifecycleState == AssessmentLifecycleState.dismissed;
    final radar = ref.read(radarNotifierProvider.notifier);
    final snap = isDismissed ? await radar.markSubmitted(a.id, submitted: false) : await radar.dismissAssessment(a.id);
    if (!mounted) return;
    showObservatoryToast(context, isDismissed ? 'Restored: ${a.title}' : 'Dismissed: ${a.title}',
        actionLabel: 'Undo', onAction: () => radar.restoreAssessment(snap));
  }

  void _stepSelection(List<Assessment> items, int delta) {
    if (items.isEmpty) return;
    final curIdx = widget.selectedId == null ? -1 : items.indexWhere((a) => a.id == widget.selectedId);
    final nextIdx = curIdx < 0 ? 0 : (curIdx + delta).clamp(0, items.length - 1);
    widget.onSelectAssessment(items[nextIdx]);
  }

  void _resetFilters() => setState(() {
    _bucket = RadarTimeBucket.upcoming; _typeFilter = RadarTypeFilter.all;
    _courseFilter = null; _searchCtrl.clear();
  });

  void _inspectConflicts() => setState(() {
    _typeFilter = RadarTypeFilter.conflicts; _courseFilter = null; _searchCtrl.clear();
  });

  List<Widget> _buildAssessmentCards(AppState appState, List<Assessment> visible, DateTime now, bool isReadOnly) {
    final grouped = <Widget>[];
    String? lastGroup;
    for (final a in visible) {
      final g = mobileRadarGroupLabel(a, now);
      if (g != lastGroup) {
        grouped.add(Padding(padding: const EdgeInsets.only(top: 4), child: MobileDateSplitter(label: g)));
        lastGroup = g;
      }
      final (doneTopics, totalTopics) = topicProgressFor(a, appState);
      grouped.add(Padding(
        key: ValueKey('card_${a.id}'), padding: const EdgeInsets.only(bottom: 10),
        child: RadarAssessmentCard(
          assessment: a, course: appState.schedule.findCourse(a.courseId),
          isSelected: widget.selectedId == a.id, isCompact: false, isReadOnly: isReadOnly,
          hasOverride: (appState.overrides[a.id]?.overriddenFields.isNotEmpty ?? false),
          completedTopicsCount: doneTopics, totalTopicsCount: totalTopics,
          onTap: () { _listFocusNode.requestFocus(); widget.onSelectAssessment(a); },
          onToggleDone: () => _toggleDoneWithUndo(a),
          onDismissOrRestore: () => _dismissOrRestoreWithUndo(a),
          onTogglePin: () => ref.read(radarNotifierProvider.notifier).togglePin(a.id),
          onEdit: () => showAssessmentFormSheet(context, existing: a),
        ),
      ));
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final now = DateTime.now();
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final isReadOnly = appState.isViewingArchived;
    final todayBriefing = ScheduleResolver.todayBriefing(
      nowLocal: now, courses: appState.courses, slots: appState.slots,
      exceptions: appState.scheduleExceptions, semester: appState.viewingSemester,
    );
    final urgent48h = countUrgent48h(appState, now);
    final nextUp = findNextUpAssessment(appState, now);
    final hasConnected = appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty;
    final conflictCount = ConflictDetector.countActiveConflicts(appState.assessments, now);
    final effectiveType = (_typeFilter == RadarTypeFilter.conflicts && conflictCount == 0) ? RadarTypeFilter.all : _typeFilter;
    const detector = ConflictDetector();
    final crunches = detector.detectCrunchClusters(appState.assessments, refDate: now, courses: appState.courses);
    final collisions = detector.detectClassCollisions(
      assessments: appState.assessments, schedule: appState.schedule,
      exceptions: appState.scheduleExceptions, refDate: now, weekAAnchorIso: appState.viewingSemester?.weekAAnchorIso,
    );
    final unseenChanges = appState.changes.where((e) => !e.seen).toList();
    final visible = _applyFilters(appState, now, effectiveType);
    void onTypeSelect(RadarTypeFilter t) => t == RadarTypeFilter.conflicts ? _inspectConflicts() : setState(() => _typeFilter = t);

    final Widget bodyView = isCompact
        ? MobileRadarBody(
            appState: appState, now: now, nextUp: nextUp, visible: visible,
            unseenChanges: unseenChanges, conflictCount: conflictCount, hasConnected: hasConnected,
            isReadOnly: isReadOnly, bucket: _bucket, typeFilter: effectiveType, courseFilter: _courseFilter,
            searchOpen: _mobileSearchOpen, searchCtrl: _searchCtrl,
            onToggleSearch: () => setState(() { _mobileSearchOpen = !_mobileSearchOpen; if (!_mobileSearchOpen) _searchCtrl.clear(); }),
            onSearchChanged: (_) => setState(() {}), onSelectBucket: (b) => setState(() => _bucket = b),
            onToggleConflicts: () => effectiveType == RadarTypeFilter.conflicts ? setState(() => _typeFilter = RadarTypeFilter.all) : _inspectConflicts(),
            onTypeChanged: onTypeSelect, onCourseChanged: (cid) => setState(() => _courseFilter = cid),
            onResetFilters: _resetFilters, onSelectAssessment: widget.onSelectAssessment,
            onSelectChange: widget.onSelectChange,
            onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
            onToggleDone: _toggleDoneWithUndo, onDismissOrRestore: _dismissOrRestoreWithUndo,
            onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
            onOpenSettings: widget.onOpenSettings,
            onImportTimetable: () => showTimetableImport(context),
            onAddAssessment: () => showAssessmentFormSheet(context),
          )
        : LayoutBuilder(
            builder: (context, constraints) {
              final showPulseColumn = constraints.maxWidth >= 820;
              final filterBar = RadarFilterBar(
                bucket: _bucket, typeFilter: effectiveType, courseFilter: _courseFilter,
                courses: appState.courses, searchCtrl: _searchCtrl, conflictCount: conflictCount,
                onBucketChanged: (b) => setState(() => _bucket = b),
                onTypeChanged: onTypeSelect,
                onCourseChanged: (cid) => setState(() => _courseFilter = cid),
                onSearchChanged: (_) => setState(() {}), onReset: _resetFilters,
              );
              final streamItems = visible.isEmpty
                  ? [appState.assessments.isEmpty && appState.isSyncing
                      ? RadarListSkeleton(
                          count: 4,
                          statusTitle: RadarEmptyState.syncingTitleFor(appState.currentSyncSource),
                          statusSubtitle: 'Courses and deadlines will appear here as soon as sync finishes.',
                        )
                      : RadarEmptyState(
                          hasAnyAssessments: appState.assessments.isNotEmpty,
                          hasConnectedSources: hasConnected, isReadOnly: isReadOnly,
                          isSyncing: appState.isSyncing, currentSyncSource: appState.currentSyncSource,
                          onResetFilters: _resetFilters, onOpenSettings: widget.onOpenSettings,
                          onImportTimetable: () => showTimetableImport(context),
                          onAddAssessment: () => showAssessmentFormSheet(context),
                        )]
                  : _buildAssessmentCards(appState, visible, now, isReadOnly);
              final errLine = appState.syncErrors.isEmpty
                  ? const <Widget>[]
                  : [const SizedBox(height: 8), Text(appState.syncErrors.first, style: TextStyle(fontSize: 12, color: c.critical))];

              return Column(children: [
                DesktopCommandBar(
                  title: 'Academic Radar', showSemesterPill: true,
                  onManageSemesters: widget.onOpenSettings, onOpenPalette: widget.onOpenPalette,
                  primaryLabel: isReadOnly ? null : 'Add',
                  onPrimaryAction: isReadOnly ? null : () => showAssessmentFormSheet(context),
                ),
                Expanded(
                  child: showPulseColumn
                      ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          RadarPulseColumn(
                            appState: appState, now: now, nextUp: nextUp,
                            urgent48hCount: urgent48h, todayBriefing: todayBriefing,
                            conflictCount: conflictCount, crunches: crunches, collisions: collisions,
                            unseenChanges: unseenChanges, isReadOnly: isReadOnly,
                            onSelectAssessment: widget.onSelectAssessment,
                            onSelectChange: widget.onSelectChange,
                            onInspectConflicts: _inspectConflicts,
                            onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
                            onOpenScheduleDate: (d) => (widget.onOpenScheduleDate ?? (_) => widget.onOpenSchedule())(d),
                            onOpenSchedule: widget.onOpenSchedule,
                          ),
                          Expanded(
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
                              children: [filterBar, const SizedBox(height: 12), ...streamItems, ...errLine],
                            ),
                          ),
                        ])
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                          children: [
                            RadarBriefingHeader(
                              themeMode: appState.themeMode,
                              semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
                              todayBriefing: todayBriefing, urgent48hCount: urgent48h,
                              isSyncing: appState.isSyncing, isReadOnly: isReadOnly, showInlineSync: false,
                              nextUpAssessment: nextUp,
                              nextUpCourse: nextUp == null ? null : appState.schedule.findCourse(nextUp.courseId),
                              onInspectNextUp: widget.onSelectAssessment,
                              lastSyncSummary: appState.lastSyncSummary,
                              onAddAssessment: () => showAssessmentFormSheet(context),
                              onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
                              onOpenSchedule: widget.onOpenSchedule,
                            ),
                            const SizedBox(height: 12),
                            if (conflictCount > 0 || crunches.isNotEmpty || collisions.isNotEmpty) ...[
                              RadarConflictBanner(
                                conflictCount: conflictCount, crunches: crunches, collisions: collisions,
                                onInspectConflicts: conflictCount > 0 ? _inspectConflicts : null,
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (unseenChanges.isNotEmpty) ...[
                              RadarChangesStrip(
                                events: unseenChanges, schedule: appState.schedule, isReadOnly: isReadOnly,
                                onSelect: widget.onSelectChange,
                                onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
                              ),
                              const SizedBox(height: 10),
                            ],
                            filterBar, const SizedBox(height: 12), ...streamItems, ...errLine,
                          ],
                        ),
                ),
              ]);
            },
          );

    return Focus(
      focusNode: _listFocusNode,
      onKeyEvent: (_, ev) {
        if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return KeyEventResult.ignored;
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.arrowDown) { _stepSelection(visible, 1); return KeyEventResult.handled; }
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.arrowUp) { _stepSelection(visible, -1); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      child: (hasConnected && !isReadOnly)
          ? RefreshIndicator(
              onRefresh: () async {
                observatoryHaptic(impact: true);
                await ref.read(syncNotifierProvider.notifier).syncAllSources(manual: true);
              },
              child: bodyView,
            )
          : bodyView,
    );
  }
}
