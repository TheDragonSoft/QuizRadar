import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'app_shell.dart';

export 'tablet_rail.dart';

/// Concept 3 Lunar Icon Rail (`>= 960px` Desktop): calm `72px` vertical rail
/// with observatory emblem, compact nav pills, matte coral badge, and bottom
/// Sync / Theme / Settings controls.
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.activeTab,
    required this.appState,
    required this.onSelect,
    required this.onOpenPalette,
    required this.onSelectAssessment,
    required this.onOpenScheduleDate,
    required this.onSync,
    required this.onToggleTheme,
  });

  final AppTab activeTab;
  final AppState appState;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onOpenPalette;
  final ValueChanged<Assessment> onSelectAssessment;
  final ValueChanged<DateTime> onOpenScheduleDate;
  final VoidCallback onSync;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasSources = appState.moodleConnected || appState.gmailConnected || appState.icsFeedUrls.isNotEmpty;
    final canSync = !appState.isSyncing && !appState.isViewingArchived;
    final isDark = appState.themeMode != AppThemeMode.solarDawn;

    return Material(
      color: c.rail,
      child: SizedBox(
        width: 72,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              Tooltip(
                message: 'QuizRadar',
                child: ObservatoryEmblem(mode: appState.themeMode, size: 32, isSyncing: appState.isSyncing),
              ),
              const SizedBox(height: 18),
              _LunarNavItem(
                icon: Icons.radar_rounded, label: 'Radar', shortcutHint: 'Ctrl+1',
                badgeCount: appState.unseenChangeCount, selected: activeTab == AppTab.radar,
                onTap: () => onSelect(AppTab.radar),
              ),
              const SizedBox(height: 6),
              _LunarNavItem(
                icon: Icons.calendar_view_week_rounded, label: 'Schedule', shortcutHint: 'Ctrl+2',
                selected: activeTab == AppTab.schedule, onTap: () => onSelect(AppTab.schedule),
              ),
              const SizedBox(height: 6),
              _LunarNavItem(
                icon: Icons.school_rounded, label: 'Courses', shortcutHint: 'Ctrl+3',
                selected: activeTab == AppTab.courses, onTap: () => onSelect(AppTab.courses),
              ),
              const Spacer(),
              if (hasSources) ...[
                _LunarActionIcon(
                  tooltip: appState.isSyncing ? 'Syncing…' : 'Sync sources (Ctrl+R)',
                  onTap: canSync ? onSync : null,
                  highlighted: true,
                  child: appState.isSyncing
                      ? ObservatorySpinner(size: 16, color: c.accent)
                      : Icon(Icons.sync_rounded, size: 18, color: c.accent),
                ),
                const SizedBox(height: 8),
              ],
              _LunarActionIcon(
                tooltip: isDark ? 'Switch to Solar Dawn' : 'Switch to Obsidian Night',
                onTap: onToggleTheme,
                child: Icon(isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, size: 18, color: c.inkMuted),
              ),
              const SizedBox(height: 8),
              _LunarNavItem(
                icon: Icons.tune_rounded, label: 'Settings', shortcutHint: 'Ctrl+4',
                selected: activeTab == AppTab.settings, onTap: () => onSelect(AppTab.settings),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LunarNavItem extends StatefulWidget {
  const _LunarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.shortcutHint,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? shortcutHint;
  final int badgeCount;

  @override
  State<_LunarNavItem> createState() => _LunarNavItemState();
}

class _LunarNavItemState extends State<_LunarNavItem> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final badgeFg = ObservatoryColors.solarDawn.surface;
    final pillFill = widget.selected ? c.accentSoft : (_hovered ? c.surfaceHover : Colors.transparent);
    final pillBorder = _focused
        ? Border.all(color: c.accent, width: 2)
        : Border.all(color: widget.selected ? c.accent.withValues(alpha: 0.35) : Colors.transparent);
    final tile = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: ObservatoryRadius.card,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        onFocusChange: (v) => _focused == v ? null : setState(() => _focused = v),
        onTap: widget.onTap,
        child: SizedBox(
          width: 58,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: ObservatoryMotion.resolve(
                      context,
                      widget.selected ? ObservatoryMotion.fast : ObservatoryMotion.micro,
                    ),
                    curve: ObservatoryMotion.enterCurve,
                    width: 44,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: pillFill, borderRadius: ObservatoryRadius.card, border: pillBorder),
                    child: Icon(widget.icon, size: 20, color: widget.selected ? c.accent : (_hovered ? c.ink : c.inkMuted)),
                  ),
                  if (widget.badgeCount > 0)
                    Positioned(
                      top: -3,
                      right: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: c.badgeCritical, borderRadius: ObservatoryRadius.pill),
                        child: Text(
                          '${widget.badgeCount}',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: badgeFg),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
                  color: widget.selected || _hovered ? c.ink : c.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return widget.shortcutHint == null
        ? tile
        : Tooltip(message: '${widget.label} (${widget.shortcutHint})', waitDuration: const Duration(milliseconds: 500), child: tile);
  }
}

class _LunarActionIcon extends StatefulWidget {
  const _LunarActionIcon({
    required this.tooltip,
    required this.onTap,
    required this.child,
    this.highlighted = false,
  });

  final String tooltip;
  final VoidCallback? onTap;
  final Widget child;
  final bool highlighted;

  @override
  State<_LunarActionIcon> createState() => _LunarActionIconState();
}

class _LunarActionIconState extends State<_LunarActionIcon> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final interactive = widget.onTap != null;
    final fill = _hovered && interactive ? c.surfaceHover : (widget.highlighted ? c.surface : Colors.transparent);
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : Border.all(color: widget.highlighted ? c.hairline : Colors.transparent);

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: Colors.transparent,
          borderRadius: ObservatoryRadius.card,
          child: InkWell(
            onTap: widget.onTap,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            onFocusChange: (v) => _focused == v ? null : setState(() => _focused = v),
            borderRadius: ObservatoryRadius.card,
            child: AnimatedContainer(
              duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
              curve: ObservatoryMotion.enterCurve,
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: fill, borderRadius: ObservatoryRadius.card, border: border),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
