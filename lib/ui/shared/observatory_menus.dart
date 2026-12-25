import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'observatory_interactive.dart';

/// Declarative action item for [ObservatoryPopupMenuButton].
class ObservatoryMenuAction<T> {
  const ObservatoryMenuAction({
    required this.value,
    required this.label,
    this.icon,
    this.shortcutHint,
    this.destructive = false,
    this.enabled = true,
    this.dividerBefore = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? shortcutHint;
  final bool destructive;
  final bool enabled;
  final bool dividerBefore;
}

/// Observatory-styled Material 3 popup menu preserving native keyboard
/// navigation, typeahead, and Escape dismissal.
class ObservatoryPopupMenuButton<T> extends StatelessWidget {
  const ObservatoryPopupMenuButton({
    super.key,
    required this.actions,
    required this.onSelected,
    this.tooltip = 'More options',
    this.child,
    this.icon = Icons.more_vert_rounded,
    this.iconSize = 18,
    this.offset = const Offset(0, 8),
  });

  final List<ObservatoryMenuAction<T>> actions;
  final ValueChanged<T> onSelected;
  final String tooltip;
  final Widget? child;
  final IconData icon;
  final double iconSize;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final width = MediaQuery.sizeOf(context).width;
    final minHit = width >= 600 ? ObservatoryTouch.desktopMin : ObservatoryTouch.mobileMin;

    return PopupMenuButton<T>(
      tooltip: tooltip,
      offset: offset,
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        borderRadius: ObservatoryRadius.card,
        side: BorderSide(color: c.hairlineStrong),
      ),
      style: child == null
          ? IconButton.styleFrom(
              minimumSize: Size(minHit, minHit),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.zero,
            )
          : null,
      icon: child == null ? Icon(icon, size: iconSize, color: c.inkMuted) : null,
      onSelected: (value) {
        observatoryHaptic();
        onSelected(value);
      },
      itemBuilder: (context) => [
        for (final action in actions) ...[
          if (action.dividerBefore) const PopupMenuDivider(height: 1),
          _buildItem(context, c, action, width < 600 ? ObservatoryTouch.mobileMin : 38),
        ],
      ],
      child: child,
    );
  }

  PopupMenuItem<T> _buildItem(
    BuildContext context,
    ObservatoryColors c,
    ObservatoryMenuAction<T> action,
    double height,
  ) {
    final muted = c.inkMuted.withValues(alpha: 0.45);
    final fg = !action.enabled ? muted : (action.destructive ? c.critical : c.ink);
    final iconColor = !action.enabled ? muted : (action.destructive ? c.critical : c.inkMuted);
    return PopupMenuItem<T>(
      value: action.value,
      enabled: action.enabled,
      height: height,
      child: Row(
        children: [
          if (action.icon != null) ...[
            Icon(action.icon, size: 18, color: iconColor),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: ObservatoryType.sansFamily,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          if (action.shortcutHint != null) ...[
            const SizedBox(width: ObservatorySpace.md),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: ObservatoryRadius.chip,
                border: Border.all(color: c.hairline),
              ),
              child: Text(
                action.shortcutHint!,
                style: ObservatoryType.mono(context, size: 10.5, color: c.inkMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Observatory-styled Material 3 dropdown with hover, focus, and adaptive sizing.
class ObservatoryDropdown<T> extends StatefulWidget {
  const ObservatoryDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.isExpanded = false,
    this.maxWidth,
    this.semanticLabel,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final Widget? hint;
  final bool isExpanded;
  final double? maxWidth;
  final String? semanticLabel;

  @override
  State<ObservatoryDropdown<T>> createState() => _ObservatoryDropdownState<T>();
}

class _ObservatoryDropdownState<T> extends State<ObservatoryDropdown<T>> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final enabled = widget.onChanged != null;
    final height = MediaQuery.sizeOf(context).width < 600 ? ObservatoryTouch.mobileMin : 42.0;
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : Border.all(color: _hovered && enabled ? c.inkMuted : c.hairlineStrong);

    Widget field = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (v) => _focused == v ? null : setState(() => _focused = v),
        child: AnimatedContainer(
          duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
          curve: ObservatoryMotion.enterCurve,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: ObservatorySpace.md),
          decoration: BoxDecoration(color: c.surface, borderRadius: ObservatoryRadius.chip, border: border),
          alignment: Alignment.centerLeft,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: widget.value,
              items: widget.items,
              onChanged: widget.onChanged,
              hint: widget.hint,
              isExpanded: widget.isExpanded,
              isDense: true,
              dropdownColor: c.surface,
              borderRadius: ObservatoryRadius.card,
              elevation: 6,
              focusColor: Colors.transparent,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: enabled ? c.inkMuted : c.inkMuted.withValues(alpha: 0.45),
              ),
              style: TextStyle(
                fontFamily: ObservatoryType.sansFamily,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: c.ink,
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.maxWidth != null) {
      field = ConstrainedBox(constraints: BoxConstraints(maxWidth: widget.maxWidth!), child: field);
    }
    return widget.semanticLabel == null ? field : Semantics(label: widget.semanticLabel, child: field);
  }
}
