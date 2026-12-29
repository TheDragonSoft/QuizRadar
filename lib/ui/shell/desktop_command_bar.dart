import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'sidebar_week_preview.dart';

/// Concept 3 Lunar Observatory top command strip (`>= 600px` Desktop & Tablet).
///
/// Displays the active workspace title, compact semester/context pill,
/// `Jump to… Ctrl+K` command-palette trigger, and optional primary action.
class DesktopCommandBar extends StatelessWidget {
  const DesktopCommandBar({
    super.key,
    required this.title,
    this.showSemesterPill = false,
    this.onManageSemesters,
    this.badgeText,
    this.onOpenPalette,
    this.primaryLabel,
    this.onPrimaryAction,
    this.trailingWidget,
  });

  final String title;
  final bool showSemesterPill;
  final VoidCallback? onManageSemesters;
  final String? badgeText;
  final VoidCallback? onOpenPalette;
  final String? primaryLabel;
  final VoidCallback? onPrimaryAction;
  final Widget? trailingWidget;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final sidebarOwnsChrome = MediaQuery.sizeOf(context).width >= 1080;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        final searchWidth = constraints.maxWidth >= 1040 ? 276.0 : 210.0;

        return Container(
          height: 54,
          padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 22),
          decoration: BoxDecoration(
            color: c.commandBar,
            border: Border(bottom: BorderSide(color: c.hairline)),
          ),
          child: Row(
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: ObservatoryType.display(context, size: compact ? 17.5 : 18.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showSemesterPill && onManageSemesters != null && !compact && !sidebarOwnsChrome) ...[
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 168),
                        child: SemesterSwitcherPill(onManageSemesters: onManageSemesters!),
                      ),
                    ] else if (badgeText != null) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: ObservatoryRadius.pill,
                          border: Border.all(color: c.hairline),
                        ),
                        child: Text(
                          badgeText!,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c.inkMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (onOpenPalette != null && !sidebarOwnsChrome) ...[
                _CommandSearchPill(
                  width: compact ? null : searchWidth,
                  onTap: onOpenPalette!,
                ),
                const SizedBox(width: 10),
              ],
              if (trailingWidget != null) trailingWidget!,
              if (primaryLabel != null && onPrimaryAction != null)
                ObservatoryPressScale(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: onPrimaryAction,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: Text(primaryLabel!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CommandSearchPill extends StatefulWidget {
  const _CommandSearchPill({required this.width, required this.onTap});

  final double? width;
  final VoidCallback onTap;

  @override
  State<_CommandSearchPill> createState() => _CommandSearchPillState();
}

class _CommandSearchPillState extends State<_CommandSearchPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    if (widget.width == null) {
      return IconButton(
        tooltip: 'Jump to… (Ctrl+K)',
        onPressed: widget.onTap,
        style: IconButton.styleFrom(
          minimumSize: const Size(38, 38),
          backgroundColor: c.surface,
          hoverColor: c.surfaceHover,
          side: BorderSide(color: c.hairline),
          shape: const CircleBorder(),
        ),
        icon: Icon(Icons.search_rounded, size: 17, color: c.inkMuted),
      );
    }
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : Border.all(color: _hovered ? c.hairlineStrong : c.hairline);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        borderRadius: ObservatoryRadius.pill,
        child: InkWell(
          onTap: widget.onTap,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          onFocusChange: (v) => _focused == v ? null : setState(() => _focused = v),
          borderRadius: ObservatoryRadius.pill,
          child: AnimatedContainer(
            duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
            curve: ObservatoryMotion.enterCurve,
            width: widget.width,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: _hovered ? c.surfaceHover : c.surface,
              borderRadius: ObservatoryRadius.pill,
              border: border,
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 15, color: _hovered ? c.ink : c.inkMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Jump to…',
                    style: TextStyle(fontSize: 12.5, color: _hovered ? c.inkSecondary : c.inkMuted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: ObservatoryRadius.chip,
                    border: Border.all(color: c.hairline),
                  ),
                  child: Text('Ctrl+K', style: ObservatoryType.mono(context, size: 10)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
