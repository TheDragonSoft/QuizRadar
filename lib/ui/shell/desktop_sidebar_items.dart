import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Full-width sidebar `Jump to… Ctrl+K` trigger (`>= 1080px` desktop).
class SidebarSearchTrigger extends StatelessWidget {
  const SidebarSearchTrigger({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return ObservatoryHoverTile(
      onTap: onTap,
      borderRadius: ObservatoryRadius.chip,
      padding: EdgeInsets.zero,
      semanticLabel: 'Jump to, Ctrl+K',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: ObservatoryRadius.chip,
          border: Border.all(color: c.hairline),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 15, color: c.inkMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Jump to…',
                  style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: c.hairline),
                ),
                child: Text('Ctrl+K', style: ObservatoryType.mono(context, size: 10, color: c.inkMuted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-label desktop workspace navigation row (`36px`) with crisp `2px` left
/// accent indicator, optional unread count badge, and shortcut tooltip.
class SidebarNavRow extends StatelessWidget {
  const SidebarNavRow({
    super.key,
    required this.icon,
    required this.label,
    required this.shortcutHint,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String shortcutHint;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Tooltip(
      message: '$label ($shortcutHint)',
      waitDuration: const Duration(milliseconds: 500),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          ObservatoryHoverTile(
            selected: selected,
            onTap: onTap,
            borderRadius: ObservatoryRadius.chip,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            semanticLabel: '$label, $shortcutHint',
            child: Row(
              children: [
                Icon(icon, size: 17, color: selected ? c.accent : c.inkMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? c.ink : c.inkSecondary,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: c.badgeCritical,
                      borderRadius: ObservatoryRadius.pill,
                    ),
                    child: Text(
                      badgeCount > 9 ? '9+' : '$badgeCount',
                      style: ObservatoryType.mono(context, size: 10, weight: FontWeight.w800, color: Colors.white),
                    ),
                  )
                else
                  Text(
                    shortcutHint,
                    style: ObservatoryType.mono(context, size: 10, color: c.inkMuted),
                  ),
              ],
            ),
          ),
          if (selected)
            Positioned(
              left: 0,
              top: 7,
              bottom: 7,
              child: Container(
                width: 2.5,
                decoration: BoxDecoration(
                  color: c.accent,
                  borderRadius: ObservatoryRadius.pill,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Quick-access course row inside the `224px` desktop sidebar (`Subjects` section).
class SidebarSubjectRow extends StatelessWidget {
  const SidebarSubjectRow({
    super.key,
    required this.course,
    required this.dueCount,
    required this.onTap,
  });

  final Course course;
  final int dueCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final accent = parseHexColor(course.colorHex);
    return ObservatoryHoverTile(
      onTap: onTap,
      borderRadius: ObservatoryRadius.chip,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
      child: Row(
        children: [
          Container(width: 7.5, height: 7.5, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              course.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.inkSecondary),
            ),
          ),
          if (dueCount > 0) ...[
            const SizedBox(width: 6),
            Text(
              '$dueCount',
              style: ObservatoryType.mono(context, size: 11, weight: FontWeight.w700, color: c.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact `72px` icon-rail nav item for narrow desktop (`960–1079px`).
class CompactRailNavItem extends StatelessWidget {
  const CompactRailNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.shortcutHint,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label, shortcutHint;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Tooltip(
      message: '$label ($shortcutHint)',
      waitDuration: const Duration(milliseconds: 450),
      child: ObservatoryHoverTile(
        selected: selected,
        onTap: onTap,
        borderRadius: ObservatoryRadius.card,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        semanticLabel: '$label, $shortcutHint',
        child: SizedBox(
          width: 52,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 20, color: selected ? c.accent : c.inkMuted),
                  if (badgeCount > 0)
                    Positioned(
                      right: -8,
                      top: -5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(color: c.badgeCritical, borderRadius: ObservatoryRadius.pill),
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: ObservatoryType.mono(context, size: 9, weight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? c.ink : c.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
