import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'command_palette_entries.dart';

/// Single row rendered inside `CommandPalette`.
class PaletteRowTile extends StatelessWidget {
  const PaletteRowTile({
    super.key,
    required this.item,
    required this.selected,
    required this.showGroup,
    required this.firstGroup,
    required this.onHover,
    required this.onTap,
  });

  final PaletteEntry item;
  final bool selected, showGroup, firstGroup;
  final VoidCallback onHover, onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showGroup)
          Padding(
            padding: EdgeInsets.fromLTRB(16, firstGroup ? 4 : 10, 16, 4),
            child: Text(item.group, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.inkMuted)),
          ),
        Semantics(
          button: true,
          selected: selected,
          enabled: !item.disabled,
          label: item.title,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: MouseRegion(
              cursor: item.disabled ? MouseCursor.defer : SystemMouseCursors.click,
              onEnter: (_) => onHover(),
              child: Material(
                color: Colors.transparent,
                borderRadius: ObservatoryRadius.chip,
                child: InkWell(
                  borderRadius: ObservatoryRadius.chip,
                  hoverColor: Colors.transparent,
                  onTap: item.disabled ? null : onTap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: AnimatedContainer(
                      duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
                      curve: ObservatoryMotion.enterCurve,
                      decoration: BoxDecoration(
                        color: selected ? c.accentSoft : Colors.transparent,
                        borderRadius: ObservatoryRadius.chip,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      alignment: Alignment.centerLeft,
                      child: Opacity(
                        opacity: item.disabled ? 0.55 : 1.0,
                        child: Row(
                          children: [
                            if (item.accentDot != null)
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(right: 11, left: 4),
                                decoration: BoxDecoration(color: item.accentDot, shape: BoxShape.circle),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: Icon(item.icon, size: 17, color: selected ? c.accent : c.inkMuted),
                              ),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: c.ink),
                                  ),
                                  if (item.subtitle != null && item.subtitle!.isNotEmpty)
                                    Text(
                                      item.subtitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                                    ),
                                ],
                              ),
                            ),
                            if (item.trailingMono != null) ...[
                              const SizedBox(width: 10),
                              Text(item.trailingMono!, style: ObservatoryType.mono(context, size: 11, color: selected ? c.accent : c.inkMuted)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
