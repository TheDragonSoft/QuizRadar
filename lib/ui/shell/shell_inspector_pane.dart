import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../detail/detail_inspector.dart';

/// Docked desktop/tablet right-hand inspector pane that smoothly expands and
/// collapses without layout overflow mid-animation.
class ShellInspectorPane extends StatefulWidget {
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
  State<ShellInspectorPane> createState() => _ShellInspectorPaneState();
}

class _ShellInspectorPaneState extends State<ShellInspectorPane> {
  Assessment? _cachedAssessment;
  ChangeEvent? _cachedChange;

  @override
  void initState() {
    super.initState();
    _syncCache();
  }

  @override
  void didUpdateWidget(covariant ShellInspectorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncCache();
  }

  void _syncCache() {
    if (widget.assessment != null) {
      _cachedAssessment = widget.assessment;
      _cachedChange = null;
    } else if (widget.change != null) {
      _cachedChange = widget.change;
      _cachedAssessment = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isOpen = widget.assessment != null || widget.change != null;
    final reduced = ObservatoryMotion.isReduced(context);
    final sizeDuration = ObservatoryMotion.resolve(
      context,
      ObservatoryMotion.standard,
    );
    final switchDuration = ObservatoryMotion.resolve(
      context,
      ObservatoryMotion.fast,
    );

    final shownAssessment = isOpen ? widget.assessment : (reduced ? null : _cachedAssessment);
    final shownChange = isOpen ? widget.change : (reduced ? null : _cachedChange);
    final hasBody = shownAssessment != null || shownChange != null;

    final Widget content;
    if (shownAssessment != null) {
      content = KeyedSubtree(
        key: ValueKey('assessment:${shownAssessment.id}'),
        child: AssessmentInspector(
          assessment: shownAssessment,
          onClose: widget.onClose,
        ),
      );
    } else if (shownChange != null) {
      content = KeyedSubtree(
        key: ValueKey('change:${shownChange.id}'),
        child: SingleChildScrollView(
          child: ChangeInspector(
            event: shownChange,
            onClose: widget.onClose,
          ),
        ),
      );
    } else {
      content = const SizedBox.shrink(key: ValueKey('empty'));
    }

    return AnimatedContainer(
      duration: sizeDuration,
      curve: isOpen ? ObservatoryMotion.enterCurve : ObservatoryMotion.exitCurve,
      width: isOpen ? widget.width + 1 : 0,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(),
      onEnd: () {
        if (!isOpen && mounted && (_cachedAssessment != null || _cachedChange != null)) {
          setState(() {
            _cachedAssessment = null;
            _cachedChange = null;
          });
        }
      },
      child: !hasBody
          ? const SizedBox.shrink()
          : IgnorePointer(
              ignoring: !isOpen,
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: widget.width + 1,
                maxWidth: widget.width + 1,
                child: Row(
                  children: [
                    VerticalDivider(width: 1, thickness: 1, color: c.hairline),
                    SizedBox(
                      width: widget.width,
                      child: Material(
                        color: c.surface,
                        child: AnimatedSwitcher(
                          duration: switchDuration,
                          switchInCurve: ObservatoryMotion.enterCurve,
                          switchOutCurve: ObservatoryMotion.exitCurve,
                          transitionBuilder: (child, animation) {
                            if (reduced) return child;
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
            ),
    );
  }
}
