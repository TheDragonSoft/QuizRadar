import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shell/mobile_chrome.dart';
import 'radar_changes_strip.dart';
import 'radar_empty_and_alerts.dart';
import 'radar_filter_bar.dart';
import 'radar_filters_helper.dart';
import 'radar_mobile_card.dart';
import 'radar_mobile_filters.dart';
import 'radar_mobile_widgets.dart';

/// Complete mobile Radar view (`< 600px`) combining Concept 1's starry sky &
/// understated Next-Up card, Concept 3's standalone filter pills & 18px cards,
/// and Concept 2's dashed date-group splitters.
class MobileRadarBody extends StatelessWidget {
  const MobileRadarBody({
    super.key,
    required this.appState,
    required this.now,
    required this.nextUp,
    required this.visible,
    required this.unseenChanges,
    required this.conflictCount,
    required this.hasConnected,
    required this.isReadOnly,
    required this.bucket,
    required this.typeFilter,
    required this.courseFilter,
    required this.searchOpen,
    required this.searchCtrl,
    required this.onToggleSearch,
    required this.onSearchChanged,
    required this.onSelectBucket,
    required this.onToggleConflicts,
    required this.onTypeChanged,
    required this.onCourseChanged,
    required this.onResetFilters,
    required this.onSelectAssessment,
    required this.onSelectChange,
    required this.onMarkAllSeen,
    required this.onToggleDone,
    required this.onDismissOrRestore,
    required this.onSync,
    required this.onOpenSettings,
    required this.onImportTimetable,
    required this.onAddAssessment,
  });

  final AppState appState;
  final DateTime now;
  final Assessment? nextUp;
  final List<Assessment> visible;
  final List<ChangeEvent> unseenChanges;
  final int conflictCount;
  final bool hasConnected, isReadOnly, searchOpen;
  final RadarTimeBucket bucket;
  final RadarTypeFilter typeFilter;
  final String? courseFilter;
  final TextEditingController searchCtrl;
  final VoidCallback onToggleSearch, onToggleConflicts, onResetFilters, onMarkAllSeen, onSync;
  final VoidCallback onOpenSettings, onImportTimetable, onAddAssessment;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<RadarTimeBucket> onSelectBucket;
  final ValueChanged<RadarTypeFilter> onTypeChanged;
  final ValueChanged<String?> onCourseChanged;
  final ValueChanged<Assessment> onSelectAssessment, onToggleDone, onDismissOrRestore;
  final ValueChanged<ChangeEvent> onSelectChange;

  void _openActivitySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: unseenChanges.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('All caught up — no unread updates.'),
                )
              : RadarChangesStrip(
                  events: unseenChanges,
                  schedule: appState.schedule,
                  isReadOnly: isReadOnly,
                  onSelect: (ev) { Navigator.pop(ctx); onSelectChange(ev); },
                  onMarkAllSeen: () { onMarkAllSeen(); Navigator.pop(ctx); },
                ),
        ),
      ),
    );
  }

  void _openFiltersSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final c = ctx.obs;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Filter assessments', style: Theme.of(ctx).textTheme.titleMedium),
                    const Spacer(),
                    TextButton(
                      onPressed: () { onResetFilters(); Navigator.pop(ctx); },
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Type', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in RadarTypeFilter.values)
                      if (t != RadarTypeFilter.conflicts || conflictCount > 0)
                        ChoiceChip(
                          label: Text(t == RadarTypeFilter.conflicts ? 'Conflicts ($conflictCount)' : t.label),
                          selected: typeFilter == t,
                          onSelected: (_) { onTypeChanged(t); Navigator.pop(ctx); },
                        ),
                  ],
                ),
                if (appState.courses.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Course', style: TextStyle(fontSize: 12.5, color: c.inkMuted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('All courses'),
                        selected: courseFilter == null,
                        onSelected: (_) { onCourseChanged(null); Navigator.pop(ctx); },
                      ),
                      for (final course in appState.courses)
                        ChoiceChip(
                          label: Text(course.displayName, overflow: TextOverflow.ellipsis),
                          selected: courseFilter == course.id,
                          onSelected: (_) { onCourseChanged(course.id); Navigator.pop(ctx); },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final (nextDone, nextTotal) = nextUp == null ? (0, 0) : topicProgressFor(nextUp!, appState);
    final extraFilters =
        (typeFilter != RadarTypeFilter.all && typeFilter != RadarTypeFilter.conflicts ? 1 : 0) +
        (courseFilter != null ? 1 : 0);

    final groupedChildren = <Widget>[];
    String? lastGroup;
    for (final a in visible) {
      final group = mobileRadarGroupLabel(a, now);
      if (group != lastGroup) {
        groupedChildren.add(MobileDateSplitter(label: group));
        lastGroup = group;
      }
      final (doneTopics, totalTopics) = topicProgressFor(a, appState);
      groupedChildren.add(
        Padding(
          key: ValueKey('m_card_${a.id}'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: MobileRadarCard(
            assessment: a,
            course: appState.schedule.findCourse(a.courseId),
            isReadOnly: isReadOnly,
            completedTopicsCount: doneTopics,
            totalTopicsCount: totalTopics,
            onTap: () => onSelectAssessment(a),
            onToggleDone: () => onToggleDone(a),
            onDismissOrRestore: () => onDismissOrRestore(a),
          ),
        ),
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        MobileStarryTopBar(
          themeMode: appState.themeMode,
          semesterName: appState.viewingSemester?.name ?? kDefaultSemesterName,
          isSyncing: appState.isSyncing,
          unseenChangeCount: unseenChanges.length,
          showSearch: true,
          searchOpen: searchOpen,
          showSync: !isReadOnly && hasConnected,
          onTapActivity: () => _openActivitySheet(context),
          onToggleSearch: onToggleSearch,
          onSync: onSync,
          child: MobileRadarNextUpCard(
            nextUp: nextUp,
            course: nextUp == null ? null : appState.schedule.findCourse(nextUp!.courseId),
            conflictCount: conflictCount,
            doneTopics: nextDone,
            totalTopics: nextTotal,
            isSyncing: appState.isSyncing,
            currentSyncSource: appState.currentSyncSource,
            onInspect: onSelectAssessment,
            onTapConflict: conflictCount > 0 ? onToggleConflicts : null,
          ),
        ),
        if (searchOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: TextField(
              controller: searchCtrl,
              autofocus: true,
              onChanged: onSearchChanged,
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
          ),
        const SizedBox(height: 4),
        MobileRadarFilterPills(
          bucket: bucket,
          typeFilter: typeFilter,
          conflictCount: conflictCount,
          extraFilterCount: extraFilters,
          onSelectBucket: (b) {
            if (typeFilter == RadarTypeFilter.conflicts) onTypeChanged(RadarTypeFilter.all);
            onSelectBucket(b);
          },
          onToggleConflicts: onToggleConflicts,
          onOpenFiltersSheet: () => _openFiltersSheet(context),
        ),
        const SizedBox(height: 6),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: RadarEmptyState(
              hasAnyAssessments: appState.assessments.isNotEmpty,
              hasConnectedSources: hasConnected,
              isReadOnly: isReadOnly,
              isSyncing: appState.isSyncing,
              currentSyncSource: appState.currentSyncSource,
              onResetFilters: onResetFilters,
              onOpenSettings: onOpenSettings,
              onImportTimetable: onImportTimetable,
              onAddAssessment: onAddAssessment,
            ),
          )
        else
          ...groupedChildren,
        if (appState.syncErrors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(appState.syncErrors.first, style: TextStyle(fontSize: 12, color: c.critical)),
          ),
      ],
    );
  }
}
