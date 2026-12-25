import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../detail/detail_inspector.dart';

/// Docked desktop/tablet right-hand inspector pane that smoothly expands and
/// collapses without layout overflow mid-animation.
class ShellInspectorPane extends StatelessWidget {
  const ShellInspectorPane({
    super.key,
    required this.width,
    required this.assessment,
    required this.change,
    required this.onClose,
  });

  final double width;
  final Assessment? assessment;
  final ChangeEvent? change;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isOpen = assessment != null || change != null;
    final sizeDuration = ObservatoryMotion.resolve(
      context,
      ObservatoryMotion.standard,
    );
    final switchDuration = ObservatoryMotion.resolve(
      context,
      ObservatoryMotion.fast,
    );

    final Widget content;
    if (assessment != null) {
      content = KeyedSubtree(
        key: ValueKey('assessment:${assessment!.id}'),
        child: AssessmentInspector(
          assessment: assessment!,
          onClose: onClose,
        ),
      );
    } else if (change != null) {
      content = KeyedSubtree(
        key: ValueKey('change:${change!.id}'),
        child: SingleChildScrollView(
          child: ChangeInspector(
            event: change!,
            onClose: onClose,
          ),
        ),
      );
    } else {
      content = const SizedBox.shrink(key: ValueKey('empty'));
    }

    return AnimatedContainer(
      duration: sizeDuration,
      curve: ObservatoryMotion.enterCurve,
      width: isOpen ? width + 1 : 0,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(),
      child: !isOpen
          ? const SizedBox.shrink()
          : OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: width + 1,
              maxWidth: width + 1,
              child: Row(
                children: [
                  VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                  SizedBox(
                    width: width,
                    child: Material(
                      color: c.surface,
                      child: AnimatedSwitcher(
                        duration: switchDuration,
                        switchInCurve: ObservatoryMotion.enterCurve,
                        switchOutCurve: ObservatoryMotion.exitCurve,
                        transitionBuilder: (child, animation) {
                          if (ObservatoryMotion.isReduced(context)) {
                            return child;
                          }
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0.02, 0),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: content,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
