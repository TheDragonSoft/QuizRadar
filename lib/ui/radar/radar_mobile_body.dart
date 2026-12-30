import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../schedule/schedule_unscheduled_shelf.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'radar_changes_strip.dart';
import 'radar_empty_and_alerts.dart';
import 'radar_filter_bar.dart';
import 'radar_filters_helper.dart';
import 'radar_grouping_helper.dart';
import 'radar_mobile_card.dart';
import 'radar_mobile_filters.dart';
import 'radar_mobile_widgets.dart';

/// Complete mobile Radar view (`< 600px`) with starry Next-Up hero,
/// filter & grouping pills, structured group headers with counts, and
/// collapsible `Unscheduled (N)` shelf for undated items.
class MobileRadarBody extends StatelessWidget {
  const MobileRadarBody({
    super.key,
    required this.appState, required this.now, required this.nextUp, required this.visible,
    required this.groups, required this.undated,
    required this.unseenChanges, required this.conflictCount, required this.hasConnected,
    required this.isReadOnly, required this.bucket, required this.typeFilter,
    required this.courseFilter, required this.groupBy,
    required this.searchOpen, required this.searchCtrl,
    required this.onToggleSearch, required this.onSearchChanged, required this.onSelectBucket,
    required this.onToggleConflicts, required this.onTypeChanged, required this.onCourseChanged,
    required this.onGroupByChanged, required this.onResetFilters,
    required this.onSelectAssessment, required this.onSetDate, required this.onSelectChange,
    required this.onMarkAllSeen, required this.onToggleDone, required this.onDismissOrRestore,
    required this.onSync, required this.onOpenSettings,
    required this.onImportTimetable, required this.onAddAssessment,
    this.coursesById, this.checklistByAssessment,
  });

  final AppState appState;
  final DateTime now;
  final Assessment? nextUp;
  final List<Assessment> visible;
  final List<RadarAssessmentGroup> groups;
  final List<Assessment> undated;
  final List<ChangeEvent> unseenChanges;
  final int conflictCount;
  final bool hasConnected, isReadOnly, searchOpen;
  final RadarTimeBucket bucket;
  final RadarTypeFilter typeFilter;
  final String? courseFilter;
  final RadarGroupBy groupBy;
  final TextEditingController searchCtrl;
  final Map<String, Course>? coursesById;
  final Map<String, List<ChecklistItem>>? checklistByAssessment;
  final VoidCallback onToggleSearch, onToggleConflicts, onResetFilters, onMarkAllSeen, onSync;
  final VoidCallback onOpenSettings, onImportTimetable, onAddAssessment;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<RadarTimeBucket> onSelectBucket;
  final ValueChanged<RadarTypeFilter> onTypeChanged;
  final ValueChanged<String?> onCourseChanged;
  final ValueChanged<RadarGroupBy> onGroupByChanged;
  final ValueChanged<Assessment> onSelectAssessment, onSetDate, onToggleDone, onDismissOrRestore;
  final ValueChanged<ChangeEvent> onSelectChange;

  void _openActivitySheet(BuildContext context) {
    showObservatorySheet<void>(
      context,
      builder: (ctx) => ObservatorySheetFrame(
        title: unseenChanges.isEmpty ? 'What changed' : null,
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: SingleChildScrollView(
          child: unseenChanges.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('All caught up — no unread updates.'),
                )
              : RadarChangesStrip(
                  events: unseenChanges, schedule: appState.schedule, isReadOnly: isReadOnly,
                  onSelect: (ev) { Navigator.pop(ctx); onSelectChange(ev); },
                  onMarkAllSeen: () { onMarkAllSeen(); Navigator.pop(ctx); },
                ),
        ),
      ),
    );
  }

  void _openFiltersSheet(BuildContext context) => showRadarFiltersSheet(
    context,
    typeFilter: typeFilter, courseFilter: courseFilter, groupBy: groupBy,
    courses: appState.courses, conflictCount: conflictCount, showReset: true,
    onReset: onResetFilters, onTypeChanged: onTypeChanged,
    onCourseChanged: onCourseChanged, onGroupByChanged: onGroupByChanged,
  );

  Widget _buildRow(
    RadarListRow row,
    Map<String, Course> courseMap,
    Map<String, List<ChecklistItem>> checklistMap,
  ) => switch (row) {
    RadarGroupHeaderRow(:final group) => MobileDateSplitter(
      label: group.label, count: group.items.length, dotColor: group.dotColor,
    ),
    RadarAssessmentRow(assessment: final a) => () {
      final (doneTopics, totalTopics) = topicProgressFor(
        a, appState, checklistByAssessment: checklistMap,
      );
      return Padding(
        key: ValueKey('m_card_${a.id}'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: MobileRadarCard(
          assessment: a,
          course: resolveCourseFast(a.courseId, appState.schedule, courseMap),
          isReadOnly: isReadOnly,
          completedTopicsCount: doneTopics, totalTopicsCount: totalTopics,
          onTap: () => onSelectAssessment(a),
          onToggleDone: () => onToggleDone(a),
          onDismissOrRestore: () => onDismissOrRestore(a),
        ),
      );
    }(),
    RadarUnscheduledRow(:final undated) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: ScheduleUnscheduledShelf(
        assessments: undated,
        schedule: appState.schedule,
        isReadOnly: isReadOnly,
        onSelectAssessment: onSelectAssessment,
        onSetDate: onSetDate,
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final courseMap = coursesById ?? indexCoursesById(appState.courses);
    final checklistMap = checklistByAssessment ?? indexChecklistByAssessment(appState.checklistItems);
    final (nextDone, nextTotal) = nextUp == null
        ? (0, 0)
        : topicProgressFor(nextUp!, appState, checklistByAssessment: checklistMap);
    final extraFilters =
        (typeFilter != RadarTypeFilter.all && typeFilter != RadarTypeFilter.conflicts ? 1 : 0) +
        (courseFilter != null ? 1 : 0) +
        (groupBy != RadarGroupBy.date ? 1 : 0);
    final rows = buildRadarListRows(groups, undated);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MobileStarryTopBar(
                themeMode: appState.themeMode,
                semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
                isSyncing: appState.isSyncing,
                unseenChangeCount: unseenChanges.length,
                showSearch: true, searchOpen: searchOpen,
                showSync: !isReadOnly && hasConnected,
                onTapActivity: () => _openActivitySheet(context),
                onToggleSearch: onToggleSearch, onSync: onSync,
                child: MobileRadarNextUpCard(
                  nextUp: nextUp,
                  course: nextUp == null ? null : resolveCourseFast(nextUp!.courseId, appState.schedule, courseMap),
                  doneTopics: nextDone, totalTopics: nextTotal,
                  isSyncing: appState.isSyncing, currentSyncSource: appState.currentSyncSource,
                  onInspect: onSelectAssessment,
                  onTapConflict: conflictCount > 0 ? onToggleConflicts : null,
                ),
              ),
              AnimatedSize(
                duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
                curve: ObservatoryMotion.enterCurve,
                alignment: Alignment.topCenter,
                child: searchOpen
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                        child: TextField(
                          controller: searchCtrl, autofocus: true, onChanged: onSearchChanged,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Search exams, subjects, rooms…',
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            suffixIcon: searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () { searchCtrl.clear(); onSearchChanged(''); },
                                    icon: const Icon(Icons.close_rounded, size: 16),
                                  )
                                : null,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 4),
              MobileRadarFilterPills(
                bucket: bucket, typeFilter: typeFilter,
                conflictCount: conflictCount, extraFilterCount: extraFilters,
                onSelectBucket: (b) {
                  if (typeFilter == RadarTypeFilter.conflicts) onTypeChanged(RadarTypeFilter.all);
                  onSelectBucket(b);
                },
                onToggleConflicts: onToggleConflicts,
                onOpenFiltersSheet: () => _openFiltersSheet(context),
              ),
              const SizedBox(height: 6),
            ],
          ),
        ),
        if (visible.isEmpty && appState.assessments.isEmpty && appState.isSyncing)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(
              child: RadarListSkeleton(
                count: 4,
                statusTitle: RadarEmptyState.syncingTitleFor(appState.currentSyncSource),
                statusSubtitle: 'Courses and deadlines will appear here as soon as sync finishes.',
              ),
            ),
          )
        else if (visible.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverToBoxAdapter(
              child: RadarEmptyState(
                hasAnyAssessments: appState.assessments.isNotEmpty,
                hasConnectedSources: hasConnected, isReadOnly: isReadOnly,
                isSyncing: appState.isSyncing, currentSyncSource: appState.currentSyncSource,
                onResetFilters: onResetFilters, onOpenSettings: onOpenSettings,
                onImportTimetable: onImportTimetable, onAddAssessment: onAddAssessment,
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) => _buildRow(rows[i], courseMap, checklistMap),
          ),
        if (appState.syncErrors.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Text(appState.syncErrors.first, style: TextStyle(fontSize: 12, color: c.critical)),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 104)),
      ],
    );
  }
}
