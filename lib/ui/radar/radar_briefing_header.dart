import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'radar_next_up_card.dart';

/// Celestial Observatory daily hero header featuring the actionable Next-Up
/// spotlight, dark-glass controls, and restored Calendar-Radar mark (`UC-04.1`).
class RadarBriefingHeader extends StatelessWidget {
  const RadarBriefingHeader({
    super.key,
    required this.themeMode,
    required this.semesterName,
    required this.todayBriefing,
    required this.urgent48hCount,
    required this.isSyncing,
    required this.isReadOnly,
    required this.showInlineSync,
    required this.onAddAssessment,
    required this.onSync,
    required this.onOpenSchedule,
    this.nextUpAssessment,
    this.nextUpCourse,
    this.onInspectNextUp,
    this.lastSyncSummary,
  });

  final AppThemeMode themeMode;
  final String semesterName;
  final TodayClassesBriefing todayBriefing;
  final int urgent48hCount;
  final bool isSyncing;
  final bool isReadOnly;
  final bool showInlineSync;
  final Assessment? nextUpAssessment;
  final Course? nextUpCourse;
  final ValueChanged<Assessment>? onInspectNextUp;
  final String? lastSyncSummary;
  final VoidCallback onAddAssessment;
  final VoidCallback onSync;
  final VoidCallback onOpenSchedule;

  @override
  Widget build(BuildContext context) {
    final nextClass = todayBriefing.nextClass;
    final classSummary = nextClass != null
        ? 'Next class: ${nextClass.courseName} · ${nextClass.startTime} · ${formatRoomLabel(nextClass.room)}'
        : 'No remaining classes today.';

    final isCompact = MediaQuery.sizeOf(context).width < 480;
    final glassFill = themeMode == AppThemeMode.solarDawn
        ? ObservatorySkyTokens.glassFillDawn
        : ObservatorySkyTokens.glassFillDark;
    final glassBorder = BorderSide(color: Colors.white.withValues(alpha: 0.24));

    return CelestialSky(
      mode: themeMode,
      child: Padding(
        padding: EdgeInsets.fromLTRB(isCompact ? 16 : 20, 16, isCompact ? 16 : 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ObservatoryEmblem(
                  mode: themeMode,
                  size: isCompact ? 26 : 30,
                  onDarkSky: true,
                  isSyncing: isSyncing,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Academic Radar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ObservatoryType.display(
                          context,
                          size: isCompact ? 18.5 : 22,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        semesterName,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.80),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (showInlineSync) ...[
                  IconButton(
                    tooltip: isSyncing ? 'Syncing…' : 'Sync sources',
                    onPressed: (isSyncing || isReadOnly) ? null : onSync,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: glassFill,
                      foregroundColor: Colors.white,
                      side: glassBorder,
                    ),
                    icon: isSyncing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                  ),
                  const SizedBox(width: 8),
                ],
                Semantics(
                  enabled: !isReadOnly,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: Size(0, isCompact ? 48 : 44),
                      backgroundColor: glassFill,
                      foregroundColor: Colors.white,
                      side: glassBorder,
                    ),
                    onPressed: isReadOnly ? null : onAddAssessment,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            RadarNextUpCard(
              nextUp: nextUpAssessment,
              course: nextUpCourse,
              urgent48hCount: urgent48hCount,
              onInspect: (a) => onInspectNextUp?.call(a),
            ),
            const SizedBox(height: 10),
            Semantics(
              button: true,
              label: '$classSummary Open schedule',
              child: Material(
                color: ObservatorySkyTokens.glassClassBar,
                borderRadius: ObservatoryRadius.chip,
                child: InkWell(
                  onTap: onOpenSchedule,
                  borderRadius: ObservatoryRadius.chip,
                  child: Container(
                    constraints: BoxConstraints(minHeight: isCompact ? 48 : 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: ObservatoryRadius.chip,
                      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 15,
                          color: Colors.white.withValues(alpha: 0.86),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            classSummary,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.white.withValues(alpha: 0.90),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (lastSyncSummary != null && lastSyncSummary!.isNotEmpty && !isCompact) ...[
                          const SizedBox(width: 10),
                          Text(
                            lastSyncSummary!,
                            style: ObservatoryType.mono(
                              context,
                              size: 11,
                              color: Colors.white.withValues(alpha: 0.74),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (lastSyncSummary != null && lastSyncSummary!.isNotEmpty && isCompact) ...[
              const SizedBox(height: 6),
              Text(
                lastSyncSummary!,
                style: ObservatoryType.mono(
                  context,
                  size: 11,
                  color: Colors.white.withValues(alpha: 0.76),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
