import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/conflict_detector.dart';
import '../../core/plan/event_time_classifier.dart';
import '../../core/util/date_formatters.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'radar_changes_strip.dart';
import 'radar_empty_and_alerts.dart';

/// Opens the mobile "What changed" activity bottom sheet.
void showMobileRadarActivitySheet(
  BuildContext context, {
  required List<ChangeEvent> unseenChanges,
  required ScheduleData schedule,
  required bool isReadOnly,
  required ValueChanged<ChangeEvent> onSelectChange,
  required VoidCallback onMarkAllSeen,
}) {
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
                events: unseenChanges,
                schedule: schedule,
                isReadOnly: isReadOnly,
                onSelect: (ev) { Navigator.pop(ctx); onSelectChange(ev); },
                onMarkAllSeen: () { onMarkAllSeen(); Navigator.pop(ctx); },
              ),
      ),
    ),
  );
}

/// Mobile Radar collapsible search field using an explicit [FocusNode].
class MobileRadarSearchField extends StatelessWidget {
  const MobileRadarSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Search exams, subjects, rooms…',
        prefixIcon: const Icon(Icons.search_rounded, size: 18),
        suffixIcon: controller.text.isNotEmpty
            ? IconButton(
                tooltip: 'Clear search',
                onPressed: () { controller.clear(); onChanged(''); },
                icon: const Icon(Icons.close_rounded, size: 16),
              )
            : null,
      ),
    ),
  );
}

/// Refined Celestial Observatory Next-Up Focal Card for Mobile Radar (`< 600px`).
/// Crisp `c.surface` + `1px c.hairline`, Solar Gold countdown pill (`#FACC15` / `#141923`),
/// Subject Name first, title, single `JetBrainsMono` metadata line, and a `>= 48dp`
/// conflict review pill when needed. Zero inner Divider or passive source pill clutter.
class MobileRadarNextUpCard extends StatelessWidget {
  const MobileRadarNextUpCard({
    super.key,
    required this.nextUp,
    required this.course,
    required this.doneTopics,
    required this.totalTopics,
    required this.onInspect,
    this.onTapConflict,
    this.isSyncing = false,
    this.currentSyncSource,
  });

  final Assessment? nextUp;
  final Course? course;
  final int doneTopics;
  final int totalTopics;
  final ValueChanged<Assessment> onInspect;
  final VoidCallback? onTapConflict;
  final bool isSyncing;
  final String? currentSyncSource;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final item = nextUp;

    if (item == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: ObservatoryRadius.sheet,
          border: Border.all(color: c.hairline),
        ),
        child: isSyncing
            ? Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    ObservatorySpinner(size: 15, color: c.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        RadarEmptyState.syncingTitleFor(currentSyncSource),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                      ),
                    ),
                  ],
                ),
              )
            : Text(
                'Clear sky — no upcoming exams or deadlines.',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
              ),
      );
    }

    final now = DateTime.now();
    final days = item.daysUntil(now);
    final badgeText = days == null ? 'Date TBA' : formatCountdownLabel(days);
    final subject = course?.displayName ?? item.courseName ?? item.type.label;
    final subjectColor = parseHexColor(course?.colorHex ?? kDefaultCourseColorHex);
    final kind = classifyAssessmentTime(item);
    final metaLine = kind == EventTimeKind.undated
        ? formatInlineCardMeta(['Date TBA', formatRoomLabel(item.room)])
        : formatInlineCardMeta([
            formatHumanDate(item.dateIso, now: now, useRelative: true),
            formatAssessmentTimeBadge(item),
            formatRoomLabel(item.room),
          ]);
    final isConflict = ConflictDetector.isActiveConflict(item, now);
    final isInferred = (item.provenanceNote != null && item.provenanceNote!.trim().isNotEmpty) ||
        (!isConflict && item.effectiveConfidence == ConfidenceTier.inferred);

    return ObservatoryInteractiveCard(
      onTap: () => onInspect(item),
      backgroundColor: c.surface,
      borderColor: isConflict ? c.critical.withValues(alpha: 0.45) : c.hairline,
      borderRadius: ObservatoryRadius.sheet,
      haptic: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: const BoxDecoration(
                  color: ObservatorySkyTokens.goldPillFill,
                  borderRadius: ObservatoryRadius.pill,
                ),
                child: Text(
                  badgeText,
                  style: ObservatoryType.mono(
                    context,
                    size: 11.5,
                    weight: FontWeight.w800,
                    color: ObservatorySkyTokens.goldPillInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Next up',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.inkMuted),
                ),
              ),
              if (isConflict && onTapConflict != null)
                Semantics(
                  button: true,
                  label: 'Review conflict for $subject',
                  child: InkWell(
                    onTap: () {
                      ObservatoryHaptics.warning();
                      onTapConflict!();
                    },
                    borderRadius: ObservatoryRadius.pill,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: ObservatoryTouch.mobileMin,
                        minWidth: ObservatoryTouch.mobileMin,
                      ),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: c.critical.withValues(alpha: 0.14),
                            borderRadius: ObservatoryRadius.pill,
                            border: Border.all(color: c.critical.withValues(alpha: 0.36)),
                          ),
                          child: Text(
                            'Conflict · Review',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.critical),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (totalTopics > 0)
                Text(
                  '$doneTopics/$totalTopics',
                  style: ObservatoryType.mono(context, size: 11.5, weight: FontWeight.w700, color: c.inkMuted),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: subjectColor, shape: BoxShape.circle),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  subject,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: c.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.accent),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  metaLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ObservatoryType.mono(context, size: 11.5, color: c.inkMuted),
                ),
              ),
              if (isInferred) ...[
                const SizedBox(width: 8),
                Text(
                  'Inferred',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.inkMuted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
