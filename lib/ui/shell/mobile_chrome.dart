import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import 'mobile_chrome_controls.dart';
import 'mobile_sky_painter.dart';

export 'mobile_celestial_sliver_header.dart';
export 'mobile_semester_sheet.dart';

/// Full-bleed edge-to-edge celestial sky header for Mobile (`< 600px`).
/// Adapts cleanly to sunlit Solar Dawn (`c.ink` text/icons on light frosted
/// pills) and pure-OLED Obsidian Night (`Colors.white` on dark glass pills).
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
    this.onTapSemester,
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
  final VoidCallback? onTapSemester;
  final VoidCallback? onTapActivity;
  final VoidCallback? onToggleSearch;
  final VoidCallback? onSync;
  final double bottomPadding;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final isDawn = themeMode == AppThemeMode.solarDawn;
    final fg = ObservatorySkyTokens.headerForeground(themeMode);

    return Stack(
      children: [
        Positioned.fill(child: MobileCelestialSkyBackdrop(isDawn: isDawn)),
        Padding(
          padding: EdgeInsets.fromLTRB(16, topPad + 6, 12, bottomPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MobileTopChromeRow(
                themeMode: themeMode,
                semesterName: semesterName,
                isSyncing: isSyncing,
                unseenChangeCount: unseenChangeCount,
                showSearch: showSearch,
                searchOpen: searchOpen,
                showSync: showSync,
                onTapSemester: onTapSemester,
                onTapActivity: onTapActivity,
                onToggleSearch: onToggleSearch,
                onSync: onSync,
              ),
              if (child != null) ...[
                const SizedBox(height: 10),
                DefaultTextStyle.merge(
                  style: TextStyle(color: fg),
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg),
                    child: child!,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Shared top chrome row used by [MobileStarryTopBar] and [MobileCelestialSliverHeader].
class MobileTopChromeRow extends StatelessWidget {
  const MobileTopChromeRow({
    super.key,
    required this.themeMode,
    required this.semesterName,
    required this.isSyncing,
    required this.unseenChangeCount,
    required this.showSearch,
    required this.searchOpen,
    required this.showSync,
    this.compactTitle,
    this.compactTitleOpacity = 0,
    this.onTapSemester,
    this.onTapActivity,
    this.onToggleSearch,
    this.onSync,
  });

  final AppThemeMode themeMode;
  final String semesterName;
  final bool isSyncing;
  final int unseenChangeCount;
  final bool showSearch;
  final bool searchOpen;
  final bool showSync;
  final String? compactTitle;
  final double compactTitleOpacity;
  final VoidCallback? onTapSemester;
  final VoidCallback? onTapActivity;
  final VoidCallback? onToggleSearch;
  final VoidCallback? onSync;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final scheme = Theme.of(context).colorScheme;
    final isDawn = themeMode == AppThemeMode.solarDawn;
    final fg = ObservatorySkyTokens.headerForeground(themeMode);
    final pillBg = ObservatorySkyTokens.headerPillFill(themeMode);
    final pillBorder = ObservatorySkyTokens.headerPillBorder(themeMode);

    return Row(
      children: [
        ObservatoryEmblem(
          mode: themeMode,
          size: 28,
          onDarkSky: !isDawn,
          isSyncing: isSyncing,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: MobileSemesterPill(
                  semesterName: semesterName,
                  fg: fg,
                  bg: pillBg,
                  border: pillBorder,
                  onTap: onTapSemester,
                ),
              ),
              if (compactTitle != null && compactTitleOpacity > 0.05) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Opacity(
                    opacity: compactTitleOpacity,
                    child: Text(
                      compactTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (onTapActivity != null)
          MobileTopCircleIcon(
            tooltip: 'What changed',
            semanticLabel: unseenChangeCount > 0
                ? 'What changed, $unseenChangeCount unread'
                : 'What changed',
            icon: Icons.notifications_none_rounded,
            fg: fg,
            bg: pillBg,
            border: pillBorder,
            showDot: unseenChangeCount > 0,
            onPressed: onTapActivity,
          ),
        if (showSearch && onToggleSearch != null)
          MobileTopCircleIcon(
            tooltip: searchOpen ? 'Close search' : 'Search',
            icon: searchOpen ? Icons.close_rounded : Icons.search_rounded,
            fg: searchOpen ? scheme.onPrimary : fg,
            bg: searchOpen ? c.accent : pillBg,
            border: searchOpen ? c.accent : pillBorder,
            onPressed: onToggleSearch,
          ),
        if (showSync && onSync != null)
          MobileTopCircleIcon(
            tooltip: isSyncing ? 'Syncing…' : 'Sync sources',
            icon: Icons.sync_rounded,
            fg: fg,
            bg: pillBg,
            border: pillBorder,
            isSpinning: isSyncing,
            onPressed: isSyncing ? null : onSync,
          ),
      ],
    );
  }
}
