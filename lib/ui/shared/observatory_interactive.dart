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
///
/// Idle cards render a zero-controller [DecoratedBox] and lazily promote to
/// [AnimatedContainer] / [AnimatedScale] only when interacted with or selected.
class ObservatoryInteractiveCard extends StatefulWidget {
  const ObservatoryInteractiveCard({
    super.key, required this.child, this.onTap, this.onSecondaryTapUp,
    this.selected = false, this.borderColor, this.selectedBorderColor,
    this.backgroundColor, this.selectedBackgroundColor,
    this.borderRadius = ObservatoryRadius.sheet, this.padding,
    this.haptic = false, this.semanticLabel, this.semanticSelected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final GestureTapUpCallback? onSecondaryTapUp;
  final bool selected, haptic;
  final Color? borderColor, selectedBorderColor, backgroundColor, selectedBackgroundColor;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final String? semanticLabel;
  final bool? semanticSelected;

  @override
  State<ObservatoryInteractiveCard> createState() => _ObservatoryInteractiveCardState();
}

class _ObservatoryInteractiveCardState extends State<ObservatoryInteractiveCard> {
  bool _hovered = false, _pressed = false, _focused = false, _engaged = false, _hasPressed = false;

  void _handleTap() {
    if (widget.onTap == null) return;
    if (widget.haptic) observatoryHaptic();
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final interactive = widget.onTap != null;
    final isEngaged = _engaged || _hovered || _focused || _pressed || widget.selected;
    final fillColor = widget.selected
        ? (widget.selectedBackgroundColor ?? c.surfaceElevated)
        : (_hovered && interactive ? c.surfaceHover : (widget.backgroundColor ?? c.surface));
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : widget.selected
        ? Border.all(color: widget.selectedBorderColor ?? c.accent, width: 1.5)
        : Border.all(color: _hovered && interactive ? c.hairlineStrong : (widget.borderColor ?? c.hairline));
    final decoration = BoxDecoration(color: fillColor, borderRadius: widget.borderRadius, border: border);
    final inner = widget.padding == null ? widget.child : Padding(padding: widget.padding!, child: widget.child);

    final Widget inkChild = interactive
        ? Material(
            type: MaterialType.transparency, borderRadius: widget.borderRadius, clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _handleTap,
              onHighlightChanged: (v) {
                if (_pressed == v) return;
                setState(() { _pressed = v; if (v) { _engaged = true; _hasPressed = true; } });
              },
              onFocusChange: (v) {
                if (_focused == v) return;
                setState(() { _focused = v; if (v) _engaged = true; });
              },
              borderRadius: widget.borderRadius, hoverColor: Colors.transparent,
              focusColor: Colors.transparent, highlightColor: Colors.transparent, splashColor: c.accentSoft,
              child: inner,
            ),
          )
        : ClipRRect(borderRadius: widget.borderRadius, child: inner);

    final duration = isEngaged ? ObservatoryMotion.resolve(context, ObservatoryMotion.micro) : Duration.zero;
    Widget surface = isEngaged
        ? AnimatedContainer(duration: duration, curve: ObservatoryMotion.enterCurve, decoration: decoration, child: inkChild)
        : DecoratedBox(decoration: decoration, child: inkChild);

    if (widget.onSecondaryTapUp != null) {
      surface = GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTapUp: widget.onSecondaryTapUp, child: surface);
    }
    if (_hasPressed) {
      surface = AnimatedScale(scale: _pressed ? ObservatoryMotion.pressScale : 1.0, duration: duration, curve: ObservatoryMotion.enterCurve, child: surface);
    }

    Widget result = interactive
        ? MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) { if (!_hovered) setState(() { _hovered = true; _engaged = true; }); },
            onExit: (_) { if (_hovered || _pressed) setState(() { _hovered = false; _pressed = false; }); },
            child: surface,
          )
        : surface;

    if (widget.semanticLabel != null || widget.semanticSelected != null) {
      result = Semantics(label: widget.semanticLabel, selected: widget.semanticSelected, button: interactive, child: result);
    }
    return result;
  }
}

/// Passive press-scale wrapper using [Listener] so child buttons keep gestures.
class ObservatoryPressScale extends StatefulWidget {
  const ObservatoryPressScale({super.key, required this.child, this.enabled = true, this.scale = ObservatoryMotion.pressScale});
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<ObservatoryPressScale> createState() => _ObservatoryPressScaleState();
}

class _ObservatoryPressScaleState extends State<ObservatoryPressScale> {
  bool _pressed = false, _hasPressed = false;
  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() { _pressed = v; if (v) _hasPressed = true; });
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: widget.enabled ? (_) => _setPressed(true) : null,
    onPointerUp: (_) => _setPressed(false),
    onPointerCancel: (_) => _setPressed(false),
    child: _hasPressed
        ? AnimatedScale(
            scale: widget.enabled && _pressed ? widget.scale : 1.0,
            duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
            curve: ObservatoryMotion.enterCurve, child: widget.child,
          )
        : widget.child,
  );
}

/// Clean hover and focus row surface for sidebar, settings, and submenu tiles.
class ObservatoryHoverTile extends StatefulWidget {
  const ObservatoryHoverTile({
    super.key, required this.child, this.onTap, this.selected = false,
    this.borderRadius = ObservatoryRadius.chip,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    this.haptic = false, this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool selected, haptic;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final String? semanticLabel;

  @override
  State<ObservatoryHoverTile> createState() => _ObservatoryHoverTileState();
}

class _ObservatoryHoverTileState extends State<ObservatoryHoverTile> {
  bool _hovered = false, _focused = false, _engaged = false;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final interactive = widget.onTap != null;
    final isEngaged = _engaged || _hovered || _focused || widget.selected;
    final fill = widget.selected ? c.accentSoft : (_hovered && interactive ? c.surfaceHover : Colors.transparent);
    final border = _focused
        ? Border.all(color: c.accent, width: 2)
        : Border.all(color: widget.selected ? c.accent.withValues(alpha: 0.35) : Colors.transparent);
    final decoration = BoxDecoration(color: fill, borderRadius: widget.borderRadius, border: border);
    final inner = Material(
      type: MaterialType.transparency, borderRadius: widget.borderRadius, clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: interactive ? () { if (widget.haptic) observatoryHaptic(); widget.onTap!(); } : null,
        onFocusChange: (v) { if (_focused != v) setState(() { _focused = v; if (v) _engaged = true; }); },
        borderRadius: widget.borderRadius, hoverColor: Colors.transparent, focusColor: Colors.transparent, splashColor: c.accentSoft,
        child: Padding(padding: widget.padding, child: widget.child),
      ),
    );
    final surface = isEngaged
        ? AnimatedContainer(
            duration: ObservatoryMotion.resolve(context, ObservatoryMotion.micro),
            curve: ObservatoryMotion.enterCurve, decoration: decoration, child: inner,
          )
        : DecoratedBox(decoration: decoration, child: inner);
    final tile = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() { _hovered = true; _engaged = true; }),
      onExit: (_) => setState(() => _hovered = false),
      child: surface,
    );
    return widget.semanticLabel == null
        ? tile
        : Semantics(label: widget.semanticLabel, selected: widget.selected, button: interactive, child: tile);
  }
}
