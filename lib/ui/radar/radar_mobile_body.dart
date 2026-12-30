import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../schedule/schedule_unscheduled_shelf.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'radar_empty_and_alerts.dart';
import 'radar_filter_bar.dart';
import 'radar_filters_helper.dart';
import 'radar_grouping_helper.dart';
import 'radar_mobile_card.dart';
import 'radar_mobile_filters.dart';
import 'radar_mobile_widgets.dart';

sealed class _Entry { const _Entry(); }
final class _HeaderEntry extends _Entry { const _HeaderEntry(this.group); final RadarAssessmentGroup group; }
final class _CardEntry extends _Entry { const _CardEntry(this.assessment, this.staggerIndex); final Assessment assessment; final int staggerIndex; }
final class _UndatedEntry extends _Entry { const _UndatedEntry(this.assessments); final List<Assessment> assessments; }
final class _QuietFooterEntry extends _Entry { const _QuietFooterEntry(); }

/// Complete mobile Radar view (`< 600px`) built on `CustomScrollView` with
/// collapsing parallax `MobileCelestialSliverHeader`, zero-duplication Next-Up
/// spotlight, Celestial filter strip with pinned Filters button, and lazy
/// `SliverList.builder`.
class MobileRadarBody extends StatelessWidget {
  const MobileRadarBody({
    super.key,
    required this.appState, required this.now, required this.nextUp, required this.visible,
    required this.groups, required this.undated,
    required this.unseenChanges, required this.conflictCount, required this.hasConnected,
    required this.isReadOnly, required this.bucket, required this.typeFilter,
    required this.courseFilter, required this.groupBy,
    required this.searchOpen, required this.searchCtrl,
    this.searchFocusNode, this.scrollController,
    required this.onToggleSearch, required this.onSearchChanged, required this.onSelectBucket,
    required this.onToggleConflicts, required this.onTypeChanged, required this.onCourseChanged,
    required this.onGroupByChanged, required this.onResetFilters,
    required this.onSelectAssessment, required this.onSetDate, required this.onSelectChange,
    required this.onMarkAllSeen, required this.onToggleDone, required this.onDismissOrRestore,
    required this.onSync, required this.onOpenSettings,
    required this.onImportTimetable, required this.onAddAssessment,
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
  final FocusNode? searchFocusNode;
  final ScrollController? scrollController;
  final VoidCallback onToggleSearch, onToggleConflicts, onResetFilters, onMarkAllSeen, onSync;
  final VoidCallback onOpenSettings, onImportTimetable, onAddAssessment;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<RadarTimeBucket> onSelectBucket;
  final ValueChanged<RadarTypeFilter> onTypeChanged;
  final ValueChanged<String?> onCourseChanged;
  final ValueChanged<RadarGroupBy> onGroupByChanged;
  final ValueChanged<Assessment> onSelectAssessment, onSetDate, onToggleDone, onDismissOrRestore;
  final ValueChanged<ChangeEvent> onSelectChange;

  void _openFiltersSheet(BuildContext context) => showRadarFiltersSheet(
    context,
    typeFilter: typeFilter, courseFilter: courseFilter, groupBy: groupBy,
    courses: appState.courses, conflictCount: conflictCount, showReset: true,
    onReset: onResetFilters, onTypeChanged: onTypeChanged,
    onCourseChanged: onCourseChanged, onGroupByChanged: onGroupByChanged,
  );

  List<_Entry> _buildEntries({required bool spotlightNextUp}) {
    final entries = <_Entry>[];
    var cardIdx = 0;
    for (final g in groups) {
      final items = spotlightNextUp ? g.items.where((a) => a.id != nextUp!.id).toList() : g.items;
      if (items.isEmpty) continue;
      entries.add(_HeaderEntry(RadarAssessmentGroup(label: g.label, items: items, dotColor: g.dotColor)));
      for (final a in items) {
        entries.add(_CardEntry(a, cardIdx++));
      }
    }
    final displayUndated = spotlightNextUp ? undated.where((a) => a.id != nextUp!.id).toList() : undated;
    if (displayUndated.isNotEmpty) {
      entries.add(_UndatedEntry(displayUndated));
    } else if (spotlightNextUp && entries.isEmpty) {
      entries.add(const _QuietFooterEntry());
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final bottomPad = 104.0 + MediaQuery.paddingOf(context).bottom;
    final isColdSync = visible.isEmpty && appState.assessments.isEmpty && appState.isSyncing;
    final isDefaultUpcoming = bucket == RadarTimeBucket.upcoming &&
        typeFilter == RadarTypeFilter.all &&
        courseFilter == null &&
        searchCtrl.text.trim().isEmpty;
    final spotlightNextUp = isDefaultUpcoming && nextUp != null;
    final (nextDone, nextTotal) = nextUp == null ? (0, 0) : topicProgressFor(nextUp!, appState);
    final extraFilters =
        (typeFilter != RadarTypeFilter.all && typeFilter != RadarTypeFilter.conflicts ? 1 : 0) +
        (courseFilter != null ? 1 : 0) +
        (groupBy != RadarGroupBy.date ? 1 : 0);
    final entries = _buildEntries(spotlightNextUp: spotlightNextUp);
    final searchField = MobileRadarSearchField(
      controller: searchCtrl, focusNode: searchFocusNode, onChanged: onSearchChanged,
    );

    return CustomScrollView(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        MobileCelestialSliverHeader(
          themeMode: appState.themeMode,
          semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
          isSyncing: appState.isSyncing,
          title: 'Radar',
          expandedHeight: 110,
          unseenChangeCount: unseenChanges.length,
          showSearch: true, searchOpen: searchOpen, showSync: !isReadOnly && hasConnected,
          onTapSemester: () => showMobileSemesterSwitcherSheet(context),
          onTapActivity: () => showMobileRadarActivitySheet(
            context, unseenChanges: unseenChanges, schedule: appState.schedule,
            isReadOnly: isReadOnly, onSelectChange: onSelectChange, onMarkAllSeen: onMarkAllSeen,
          ),
          onToggleSearch: onToggleSearch, onSync: onSync,
        ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (ObservatoryMotion.isReduced(context))
                searchOpen ? searchField : const SizedBox.shrink()
              else
                AnimatedCrossFade(
                  duration: ObservatoryMotion.fast,
                  sizeCurve: ObservatoryMotion.enterCurve,
                  crossFadeState: searchOpen ? CrossFadeState.showFirst : CrossFadeState.showSecond,
                  firstChild: searchField,
                  secondChild: const SizedBox.shrink(),
                ),
              if (isColdSync)
                const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 8), child: MobileNextUpHeroSkeleton())
              else if (spotlightNextUp)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: MobileRadarNextUpCard(
                    nextUp: nextUp, course: appState.schedule.findCourse(nextUp!.courseId),
                    doneTopics: nextDone, totalTopics: nextTotal,
                    isSyncing: appState.isSyncing, currentSyncSource: appState.currentSyncSource,
                    onInspect: onSelectAssessment,
                    onTapConflict: conflictCount > 0 ? onToggleConflicts : null,
                  ),
                ),
              const SizedBox(height: 2),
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
        if (isColdSync)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: RadarListSkeleton(
                count: 4,
                statusTitle: RadarEmptyState.syncingTitleFor(appState.currentSyncSource),
                statusSubtitle: 'Courses and deadlines will appear here as soon as sync finishes.',
              ),
            ),
          )
        else if (visible.isEmpty && !spotlightNextUp)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: RadarEmptyState(
                hasAnyAssessments: appState.assessments.isNotEmpty,
                hasConnectedSources: hasConnected, isReadOnly: isReadOnly,
                isSyncing: appState.isSyncing, currentSyncSource: appState.currentSyncSource,
                useCelestialEmblem: true,
                onResetFilters: onResetFilters, onOpenSettings: onOpenSettings,
                onImportTimetable: onImportTimetable, onAddAssessment: onAddAssessment,
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) => _buildEntry(context, entries[index], c),
          ),
        if (appState.syncErrors.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(appState.syncErrors.first, style: TextStyle(fontSize: 12, color: c.critical)),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );
  }

  Widget _buildEntry(BuildContext context, _Entry entry, ObservatoryColors c) {
    switch (entry) {
      case _HeaderEntry(:final group):
        return MobileDateSplitter(label: group.label, count: group.items.length, dotColor: group.dotColor);
      case _CardEntry(:final assessment, :final staggerIndex):
        final (doneTopics, totalTopics) = topicProgressFor(assessment, appState);
        final card = Padding(
          key: ValueKey('m_card_${assessment.id}'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: MobileRadarCard(
            assessment: assessment, course: appState.schedule.findCourse(assessment.courseId),
            isReadOnly: isReadOnly, completedTopicsCount: doneTopics, totalTopicsCount: totalTopics,
            onTap: () => onSelectAssessment(assessment),
            onToggleDone: () => onToggleDone(assessment),
            onDismissOrRestore: () => onDismissOrRestore(assessment),
          ),
        );
        return staggerIndex < 6 ? ObservatoryStaggeredReveal(index: staggerIndex, child: card) : card;
      case _UndatedEntry(:final assessments):
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: ScheduleUnscheduledShelf(
            assessments: assessments, schedule: appState.schedule, isReadOnly: isReadOnly,
            onSelectAssessment: onSelectAssessment, onSetDate: onSetDate,
          ),
        );
      case _QuietFooterEntry():
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Center(child: Text('All caught up after this.', style: TextStyle(fontSize: 13, color: c.inkMuted))),
        );
    }
  }
}
