import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../core/util/external_url_guard.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';

/// Calm Celestial Observatory daily briefing header (`UC-04.1`).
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
    this.lastSyncSummary,
  });

  final AppThemeMode themeMode;
  final String semesterName;
  final TodayClassesBriefing todayBriefing;
  final int urgent48hCount;
  final bool isSyncing;
  final bool isReadOnly;
  final bool showInlineSync;
  final String? lastSyncSummary;
  final VoidCallback onAddAssessment;
  final VoidCallback onSync;
  final VoidCallback onOpenSchedule;

  @override
  Widget build(BuildContext context) {
    final nextClass = todayBriefing.nextClass;
    final headline = urgent48hCount == 0
        ? 'Clear sky — no quizzes or deadlines in the next 48 hours.'
        : urgent48hCount == 1
            ? '1 assessment due within 48 hours.'
            : '$urgent48hCount assessments due within 48 hours.';

    final classSummary = nextClass != null
        ? 'Next class: ${nextClass.courseName} · ${nextClass.startTime} · ${formatRoomLabel(nextClass.room)}'
        : 'No remaining classes today.';

    final isCompact = MediaQuery.sizeOf(context).width < 480;
    return CelestialSky(
      mode: themeMode,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.black.withValues(alpha: themeMode == AppThemeMode.solarDawn ? 0.14 : 0.28),
              Colors.transparent,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ObservatoryEmblem(mode: themeMode, size: 22, onDarkSky: true),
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
                          color: Colors.white.withValues(alpha: 0.78),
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
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                      foregroundColor: Colors.white,
                    ),
                    icon: isSyncing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                  ),
                  const SizedBox(width: 8),
                ],
                Semantics(
                  enabled: !isReadOnly,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: isReadOnly ? null : onAddAssessment,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              headline,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: onOpenSchedule,
              borderRadius: ObservatoryRadius.chip,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 15,
                      color: Colors.white.withValues(alpha: 0.82),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        classSummary,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.86),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (lastSyncSummary != null && lastSyncSummary!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                lastSyncSummary!,
                style: ObservatoryType.mono(
                  context,
                  size: 11,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }
}
