import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Interactive semester switcher pill used in mobile top chrome (`>= 48dp` target).
class MobileSemesterPill extends StatelessWidget {
  const MobileSemesterPill({
    super.key,
    required this.semesterName,
    required this.fg,
    required this.bg,
    required this.border,
    this.onTap,
  });

  final String semesterName;
  final Color fg;
  final Color bg;
  final Color border;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: EdgeInsets.fromLTRB(10, 6, onTap != null ? 7 : 10, 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: ObservatoryRadius.pill,
        border: Border.all(color: border),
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
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: fg),
          ],
        ],
      ),
    );

    if (onTap == null) {
      return Align(alignment: Alignment.centerLeft, child: pill);
    }

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Switch semester, $semesterName',
      child: Align(
        alignment: Alignment.centerLeft,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: ObservatoryRadius.pill,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
              child: Center(widthFactor: 1, child: pill),
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular mobile top-bar button with a `48×48dp` interactive hit target
/// centering a `38×38dp` matte/frosted visual circle.
class MobileTopCircleIcon extends StatelessWidget {
  const MobileTopCircleIcon({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.fg,
    required this.bg,
    required this.border,
    required this.onPressed,
    this.semanticLabel,
    this.showDot = false,
    this.isSpinning = false,
  });

  final String tooltip;
  final String? semanticLabel;
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color border;
  final VoidCallback? onPressed;
  final bool showDot;
  final bool isSpinning;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Semantics(
      button: true,
      label: semanticLabel ?? tooltip,
      child: Tooltip(
        message: tooltip,
        child: SizedBox(
          width: ObservatoryTouch.mobileMin,
          height: ObservatoryTouch.mobileMin,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: bg,
                    shape: BoxShape.circle,
                    border: Border.all(color: border),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      isSpinning
                          ? ObservatorySpinner(size: 15, color: fg)
                          : Icon(icon, size: 18, color: fg),
                      if (showDot)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: c.badgeCritical,
                              shape: BoxShape.circle,
                              border: Border.all(color: bg, width: 1.2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
