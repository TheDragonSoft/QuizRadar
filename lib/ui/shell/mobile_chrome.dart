import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'mobile_sky_painter.dart';

/// Full-bleed edge-to-edge celestial constellation sky header for Mobile (`< 600px`).
/// Combines Concept 1's starry horizon & top-left logo placement with Concept 3's
/// circular icon controls in a restrained matte/frosted finish.
class MobileStarryTopBar extends StatelessWidget {
  const MobileStarryTopBar({
    super.key,
    required this.themeMode,
    required this.semesterName,
    required this.isSyncing,
    this.unseenChangeCount = 0,
    this.showSearch = false,
    this.searchOpen = false,
    this.showSync = true,
    this.onTapActivity,
    this.onToggleSearch,
    this.onSync,
    this.bottomPadding = 12,
    this.child,
  });

  final AppThemeMode themeMode;
  final String semesterName;
  final bool isSyncing;
  final int unseenChangeCount;
  final bool showSearch;
  final bool searchOpen;
  final bool showSync;
  final VoidCallback? onTapActivity;
  final VoidCallback? onToggleSearch;
  final VoidCallback? onSync;
  final double bottomPadding;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final isDawn = themeMode == AppThemeMode.solarDawn;
    final pillBg = isDawn
        ? const Color(0xFF102359).withValues(alpha: 0.36)
        : const Color(0xFF0F172A).withValues(alpha: 0.78);
    final pillBorder = isDawn
        ? Colors.white.withValues(alpha: 0.28)
        : const Color(0xFF94A3B8).withValues(alpha: 0.22);

    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(painter: MobileConstellationSkyPainter(isDawn: isDawn)),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, bottomPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ObservatoryEmblem(
                    mode: themeMode,
                    size: 28,
                    onDarkSky: true,
                    isSyncing: isSyncing,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: pillBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: const BoxDecoration(
                                color: ObservatorySkyTokens.goldPillFill,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                semesterName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (onTapActivity != null) ...[
                    _TopCircleIcon(
                      tooltip: 'What changed',
                      icon: Icons.notifications_none_rounded,
                      bg: pillBg,
                      border: pillBorder,
                      showDot: unseenChangeCount > 0,
                      onPressed: onTapActivity,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (showSearch && onToggleSearch != null) ...[
                    _TopCircleIcon(
                      tooltip: searchOpen ? 'Close search' : 'Search',
                      icon: searchOpen ? Icons.close_rounded : Icons.search_rounded,
                      bg: searchOpen ? const Color(0xFF1D4ED8) : pillBg,
                      border: searchOpen ? Colors.white.withValues(alpha: 0.45) : pillBorder,
                      onPressed: onToggleSearch,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (showSync && onSync != null)
                    _TopCircleIcon(
                      tooltip: isSyncing ? 'Syncing…' : 'Sync sources',
                      icon: Icons.sync_rounded,
                      bg: pillBg,
                      border: pillBorder,
                      isSpinning: isSyncing,
                      onPressed: isSyncing ? null : onSync,
                    ),
                ],
              ),
              if (child != null) ...[
                const SizedBox(height: 12),
                child!,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TopCircleIcon extends StatelessWidget {
  const _TopCircleIcon({
    required this.tooltip,
    required this.icon,
    required this.bg,
    required this.border,
    required this.onPressed,
    this.showDot = false,
    this.isSpinning = false,
  });

  final String tooltip;
  final IconData icon;
  final Color bg;
  final Color border;
  final VoidCallback? onPressed;
  final bool showDot;
  final bool isSpinning;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: CircleBorder(side: BorderSide(color: border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                isSpinning
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Icon(icon, size: 18, color: Colors.white),
                if (showDot)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFF0D121D), width: 1.2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
