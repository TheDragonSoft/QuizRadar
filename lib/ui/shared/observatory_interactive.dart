import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';

/// Fires subtle tactile feedback on touch platforms only.
void observatoryHaptic({bool impact = false}) {
  final isTouch = defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  if (!isTouch) return;
  impact ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick();
}

/// Interactive Observatory surface with hover, focus, press scale, and optional
/// secondary-click support without layout shift.
class ObservatoryInteractiveCard extends StatefulWidget {
  const ObservatoryInteractiveCard({
    super.key,
    required this.child,
    this.onTap,
    this.onSecondaryTapUp,
    this.selected = false,
    this.borderColor,
    this.selectedBorderColor,
    this.backgroundColor,
    this.selectedBackgroundColor,
    this.borderRadius = ObservatoryRadius.sheet,
    this.padding,
    this.haptic = false,
    this.semanticLabel,
    this.semanticSelected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final GestureTapUpCallback? onSecondaryTapUp;
  final bool selected;
  final Color? borderColor;
  final Color? selectedBorderColor;
  final Color? backgroundColor;
  final Color? selectedBackgroundColor;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final bool haptic;
  final String? semanticLabel;
  final bool? semanticSelected;

  @override
  State<ObservatoryInteractiveCard> createState() =>
      _ObservatoryInteractiveCardState();
}

class _ObservatoryInteractiveCardState extends State<ObservatoryInteractiveCard> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _handleTap() {
    if (widget.onTap == null) return;
    if (widget.haptic) observatoryHaptic();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final interactive = widget.onTap != null;
    final duration = ObservatoryMotion.resolve(context, ObservatoryMotion.micro);
    final fillColor = widget.selected
        ? (widget.selectedBackgroundColor ?? c.surfaceElevated)
        : (_hovered && interactive ? c.surfaceHover : (widget.backgroundColor ?? c.surface));
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : widget.selected
        ? Border.all(color: widget.selectedBorderColor ?? c.accent, width: 1.5)
        : Border.all(
            color: _hovered && interactive
                ? c.hairlineStrong
                : (widget.borderColor ?? c.hairline),
          );

    Widget surface = AnimatedContainer(
      duration: duration,
      curve: ObservatoryMotion.enterCurve,
      decoration: BoxDecoration(color: fillColor, borderRadius: widget.borderRadius, border: border),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: widget.borderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: interactive ? _handleTap : null,
          onHighlightChanged: interactive
              ? (v) => _pressed == v ? null : setState(() => _pressed = v)
              : null,
          onFocusChange: (v) => _focused == v ? null : setState(() => _focused = v),
          borderRadius: widget.borderRadius,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashColor: c.accentSoft,
          child: widget.padding == null
              ? widget.child
              : Padding(padding: widget.padding!, child: widget.child),
        ),
      ),
    );
    if (widget.onSecondaryTapUp != null) {
      surface = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: widget.onSecondaryTapUp,
        child: surface,
      );
    }

    Widget result = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered || _pressed) {
          setState(() {
            _hovered = false;
            _pressed = false;
          });
        }
      },
      child: AnimatedScale(
        scale: _pressed ? ObservatoryMotion.pressScale : 1.0,
        duration: duration,
        curve: ObservatoryMotion.enterCurve,
        child: surface,
      ),
    );
    if (widget.semanticLabel != null || widget.semanticSelected != null) {
      result = Semantics(
        label: widget.semanticLabel,
        selected: widget.semanticSelected,
        button: interactive,
        child: result,
      );
    }
    return result;
  }
}

/// Passive press-scale wrapper using [Listener] so child buttons keep gestures.
class ObservatoryPressScale extends StatefulWidget {
  const ObservatoryPressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = ObservatoryMotion.pressScale,
  });
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<ObservatoryPressScale> createState() => _ObservatoryPressScaleState();
}

class _ObservatoryPressScaleState extends State<ObservatoryPressScale> {
  bool _pressed = false;
  void _setPressed(bool v) => _pressed == v ? null : setState(() => _pressed = v);

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: widget.enabled ? (_) => _setPressed(true) : null,
    onPointerUp: (_) => _setPressed(false),
    onPointerCancel: (_) => _setPressed(false),
    child: AnimatedScale(
      scale: widget.enabled && _pressed ? widget.scale : 1.0,
      duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
      curve: ObservatoryMotion.enterCurve,
      child: widget.child,
    ),
  );
}

/// Clean hover and focus row surface for sidebar, settings, and submenu tiles.
class ObservatoryHoverTile extends StatefulWidget {
  const ObservatoryHoverTile({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.borderRadius = ObservatoryRadius.chip,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    this.haptic = false,
    this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool haptic;
  final String? semanticLabel;

  @override
  State<ObservatoryHoverTile> createState() => _ObservatoryHoverTileState();
}

class _ObservatoryHoverTileState extends State<ObservatoryHoverTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final interactive = widget.onTap != null;
    final fill = widget.selected
        ? c.accentSoft
        : (_hovered && interactive ? c.surfaceHover : Colors.transparent);
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : Border.all(color: widget.selected ? c.accent.withValues(alpha: 0.35) : Colors.transparent);

    final tile = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
        curve: ObservatoryMotion.enterCurve,
        decoration: BoxDecoration(color: fill, borderRadius: widget.borderRadius, border: border),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: widget.borderRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: interactive
                ? () {
                    if (widget.haptic) observatoryHaptic();
                    widget.onTap!();
                  }
                : null,
            onFocusChange: (v) => _focused == v ? null : setState(() => _focused = v),
            borderRadius: widget.borderRadius,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            splashColor: c.accentSoft,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
    return widget.semanticLabel == null
        ? tile
        : Semantics(label: widget.semanticLabel, selected: widget.selected, button: interactive, child: tile);
  }
}
