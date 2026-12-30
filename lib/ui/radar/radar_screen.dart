import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import '../schedule/schedule_unscheduled_shelf.dart';
import '../shared/observatory_ui.dart';
import '../shell/desktop_command_bar.dart';
import 'assessment_form_sheet.dart';
import 'radar_assessment_card.dart';
import 'radar_briefing_bar.dart';
import 'radar_changes_strip.dart';
import 'radar_empty_and_alerts.dart';
import 'radar_filter_bar.dart';
import 'radar_filters_helper.dart';
import 'radar_grouping_helper.dart';
import 'radar_mobile_body.dart';
import 'radar_mobile_filters.dart';

/// Academic Radar master workspace (`UC-04.1`–`04.2`, `UC-08.6`, `UC-09.1`–`09.2`).
class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({
    super.key, required this.onSelectAssessment, required this.onSelectChange,
    required this.onOpenSettings, required this.onOpenSchedule,
    this.onOpenScheduleDate, this.onOpenPalette, this.selectedId,
    this.scrollToTopNonce = 0,
  });

  final String? selectedId; final int scrollToTopNonce;
  final ValueChanged<Assessment> onSelectAssessment; final ValueChanged<ChangeEvent> onSelectChange;
  final VoidCallback onOpenSettings, onOpenSchedule; final ValueChanged<DateTime>? onOpenScheduleDate; final VoidCallback? onOpenPalette;

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen> {
  RadarTimeBucket _bucket = RadarTimeBucket.upcoming;
  RadarTypeFilter _typeFilter = RadarTypeFilter.all;
  RadarGroupBy _groupBy = RadarGroupBy.date;
  String? _courseFilter;
  bool _mobileSearchOpen = false;
  bool _unscheduledExpanded = false;
  final _searchCtrl = TextEditingController();
  final _searchFocusNode = FocusNode(debugLabel: 'radar_mobile_search');
  final _listFocusNode = FocusNode(debugLabel: 'radar_list');
  final _mobileScrollCtrl = ScrollController();

  @override
  void didUpdateWidget(covariant RadarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollToTopNonce != oldWidget.scrollToTopNonce && _mobileScrollCtrl.hasClients) {
      ObservatoryMotion.isReduced(context)
          ? _mobileScrollCtrl.jumpTo(0)
          : _mobileScrollCtrl.animateTo(0, duration: ObservatoryMotion.standard, curve: ObservatoryMotion.springCurve);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose(); _searchFocusNode.dispose(); _listFocusNode.dispose(); _mobileScrollCtrl.dispose();
    super.dispose();
  }

  List<Assessment> _applyFilters(AppState appState, DateTime now, RadarTypeFilter typeFilter) =>
      filterRadarAssessments(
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
    widget.onSelectAssessment(items[curIdx < 0 ? 0 : (curIdx + delta).clamp(0, items.length - 1)]);
  }

  void _toggleMobileSearch() {
    setState(() {
      _mobileSearchOpen = !_mobileSearchOpen;
      if (!_mobileSearchOpen) { _searchCtrl.clear(); _searchFocusNode.unfocus(); }
    });
    if (_mobileSearchOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _mobileSearchOpen) _searchFocusNode.requestFocus(); });
    }
  }

  void _resetFilters() => setState(() {
    _bucket = RadarTimeBucket.upcoming; _typeFilter = RadarTypeFilter.all;
    _groupBy = RadarGroupBy.date; _courseFilter = null; _searchCtrl.clear();
  });

  void _inspectConflicts() => setState(() { _typeFilter = RadarTypeFilter.conflicts; _courseFilter = null; _searchCtrl.clear(); });

  void _openChangesDialog(AppState appState, List<ChangeEvent> unseen, bool isReadOnly) {
    if (unseen.length == 1) { widget.onSelectChange(unseen.first); return; }
    showObservatorySheet<void>(
      context,
      builder: (ctx) => ObservatorySheetFrame(
        title: 'What changed', showCloseButton: true, contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: SingleChildScrollView(
          child: RadarChangesStrip(
            events: unseen, schedule: appState.schedule, isReadOnly: isReadOnly,
            onSelect: (ev) { Navigator.pop(ctx); widget.onSelectChange(ev); },
            onMarkAllSeen: () { ref.read(radarNotifierProvider.notifier).markAllChangesSeen(); Navigator.pop(ctx); },
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDesktopGroups(AppState appState, List<RadarAssessmentGroup> groups, List<Assessment> undated, bool isReadOnly) {
    final out = <Widget>[];
    for (final group in groups) {
      out.add(MobileDateSplitter(label: group.label, count: group.items.length, dotColor: group.dotColor, padding: const EdgeInsets.fromLTRB(2, 12, 2, 8)));
      for (final a in group.items) {
        final (doneTopics, totalTopics) = topicProgressFor(a, appState);
        out.add(Padding(
          key: ValueKey('card_${a.id}'), padding: const EdgeInsets.only(bottom: 10),
          child: RadarAssessmentCard(
            assessment: a, course: appState.schedule.findCourse(a.courseId), isSelected: widget.selectedId == a.id,
            isCompact: false, isReadOnly: isReadOnly, hasOverride: (appState.overrides[a.id]?.overriddenFields.isNotEmpty ?? false),
            completedTopicsCount: doneTopics, totalTopicsCount: totalTopics,
            onTap: () { _listFocusNode.requestFocus(); widget.onSelectAssessment(a); },
            onToggleDone: () => _toggleDoneWithUndo(a), onDismissOrRestore: () => _dismissOrRestoreWithUndo(a),
            onTogglePin: () => ref.read(radarNotifierProvider.notifier).togglePin(a.id),
            onEdit: () => showAssessmentFormSheet(context, existing: a),
          ),
        ));
      }
    }
    if (undated.isNotEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ScheduleUnscheduledShelf(
          assessments: undated, schedule: appState.schedule, isReadOnly: isReadOnly, expanded: _unscheduledExpanded,
          onExpandedChanged: (v) => setState(() => _unscheduledExpanded = v),
          onSelectAssessment: (a) { _listFocusNode.requestFocus(); widget.onSelectAssessment(a); },
          onSetDate: (a) => showAssessmentFormSheet(context, existing: a),
        ),
      ));
    }
    return out;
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
    final partitioned = partitionAndGroupRadar(
      visible: visible, groupBy: _groupBy, bucket: _bucket, schedule: appState.schedule, now: now,
    );
    final flatOrdered = [
      ...flattenGroupedRadar(partitioned.groups),
      if (_unscheduledExpanded) ...partitioned.undated,
    ];

    void onTypeSelect(RadarTypeFilter t) => t == RadarTypeFilter.conflicts ? _inspectConflicts() : setState(() => _typeFilter = t);

    final Widget bodyView = isCompact
        ? MobileRadarBody(
            appState: appState, now: now, nextUp: nextUp, visible: visible,
            groups: partitioned.groups, undated: partitioned.undated,
            unseenChanges: unseenChanges, conflictCount: conflictCount, hasConnected: hasConnected,
            isReadOnly: isReadOnly, bucket: _bucket, typeFilter: effectiveType, courseFilter: _courseFilter,
            groupBy: _groupBy, searchOpen: _mobileSearchOpen, searchCtrl: _searchCtrl,
            searchFocusNode: _searchFocusNode, scrollController: _mobileScrollCtrl,
            onToggleSearch: _toggleMobileSearch,
            onSearchChanged: (_) => setState(() {}), onSelectBucket: (b) => setState(() => _bucket = b),
            onToggleConflicts: () => effectiveType == RadarTypeFilter.conflicts ? setState(() => _typeFilter = RadarTypeFilter.all) : _inspectConflicts(),
            onTypeChanged: onTypeSelect, onCourseChanged: (cid) => setState(() => _courseFilter = cid),
            onGroupByChanged: (g) => setState(() => _groupBy = g), onResetFilters: _resetFilters,
            onSelectAssessment: widget.onSelectAssessment, onSetDate: (a) => showAssessmentFormSheet(context, existing: a),
            onSelectChange: widget.onSelectChange,
            onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
            onToggleDone: _toggleDoneWithUndo, onDismissOrRestore: _dismissOrRestoreWithUndo,
            onSync: () => ref.read(syncNotifierProvider.notifier).syncAllSources(),
            onOpenSettings: widget.onOpenSettings, onImportTimetable: () => showTimetableImport(context),
            onAddAssessment: () => showAssessmentFormSheet(context),
          )
        : Column(children: [
            DesktopCommandBar(
              title: 'Academic Radar', showSemesterPill: true,
              onManageSemesters: widget.onOpenSettings, onOpenPalette: widget.onOpenPalette,
              primaryLabel: isReadOnly ? null : 'Add',
              onPrimaryAction: isReadOnly ? null : () => showAssessmentFormSheet(context),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                    children: [
                      RadarBriefingBar(
                        todayBriefing: todayBriefing, urgent48hCount: urgent48h, conflictCount: conflictCount,
                        crunches: crunches, collisions: collisions, unseenChanges: unseenChanges, isReadOnly: isReadOnly,
                        onInspectConflicts: _inspectConflicts,
                        onOpenChanges: () => _openChangesDialog(appState, unseenChanges, isReadOnly),
                        onMarkAllSeen: () => ref.read(radarNotifierProvider.notifier).markAllChangesSeen(),
                        onOpenSchedule: widget.onOpenSchedule,
                      ),
                      const SizedBox(height: 12),
                      RadarFilterBar(
                        bucket: _bucket, typeFilter: effectiveType, courseFilter: _courseFilter, groupBy: _groupBy,
                        courses: appState.courses, searchCtrl: _searchCtrl, conflictCount: conflictCount,
                        onBucketChanged: (b) => setState(() => _bucket = b), onTypeChanged: onTypeSelect,
                        onCourseChanged: (cid) => setState(() => _courseFilter = cid),
                        onGroupByChanged: (g) => setState(() => _groupBy = g),
                        onSearchChanged: (_) => setState(() {}), onReset: _resetFilters,
                      ),
                      const SizedBox(height: 10),
                      if (visible.isEmpty)
                        appState.assessments.isEmpty && appState.isSyncing
                            ? RadarListSkeleton(count: 4, statusTitle: RadarEmptyState.syncingTitleFor(appState.currentSyncSource),
                                statusSubtitle: 'Courses and deadlines will appear here as soon as sync finishes.')
                            : RadarEmptyState(
                                hasAnyAssessments: appState.assessments.isNotEmpty, hasConnectedSources: hasConnected,
                                isReadOnly: isReadOnly, isSyncing: appState.isSyncing, currentSyncSource: appState.currentSyncSource,
                                onResetFilters: _resetFilters, onOpenSettings: widget.onOpenSettings,
                                onImportTimetable: () => showTimetableImport(context), onAddAssessment: () => showAssessmentFormSheet(context),
                              )
                      else
                        ..._buildDesktopGroups(appState, partitioned.groups, partitioned.undated, isReadOnly),
                      if (appState.syncErrors.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(appState.syncErrors.first, style: TextStyle(fontSize: 12, color: c.critical)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ]);

    return Focus(
      focusNode: _listFocusNode,
      onKeyEvent: (_, ev) {
        if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return KeyEventResult.ignored;
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.arrowDown) { _stepSelection(flatOrdered, 1); return KeyEventResult.handled; }
        if (ev is KeyDownEvent && ev.logicalKey == LogicalKeyboardKey.arrowUp) { _stepSelection(flatOrdered, -1); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      child: (hasConnected && !isReadOnly)
          ? RefreshIndicator(
              onRefresh: () async { ObservatoryHaptics.detent(); await ref.read(syncNotifierProvider.notifier).syncAllSources(manual: true); },
              child: bodyView,
            )
          : bodyView,
    );
  }
}
