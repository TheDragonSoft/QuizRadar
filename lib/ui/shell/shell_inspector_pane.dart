import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../detail/detail_inspector.dart';

/// Docked desktop right-hand pane that smoothly switches between an optional
/// idle [idleCompanion] and active `AssessmentInspector` / `ChangeInspector`
/// with zero list reflow, or slides cleanly open/closed when no companion is set.
class ShellInspectorPane extends StatefulWidget {
  const ShellInspectorPane({
    super.key,
    required this.width,
    required this.assessment,
    required this.change,
    required this.onClose,
    this.idleCompanion,
  });

  final double width;
  final Assessment? assessment;
  final ChangeEvent? change;
  final VoidCallback onClose;
  final Widget? idleCompanion;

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
    } else if (widget.idleCompanion != null) {
      _cachedAssessment = null;
      _cachedChange = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasSelection = widget.assessment != null || widget.change != null;
    final hasCompanion = widget.idleCompanion != null;
    final isVisible = hasSelection || hasCompanion;
    final reduced = ObservatoryMotion.isReduced(context);
    final sizeDuration = ObservatoryMotion.resolve(context, ObservatoryMotion.standard);
    final switchDuration = ObservatoryMotion.resolve(context, ObservatoryMotion.fast);

    final shownAssessment = hasSelection
        ? widget.assessment
        : ((reduced || hasCompanion) ? null : _cachedAssessment);
    final shownChange = hasSelection
        ? widget.change
        : ((reduced || hasCompanion) ? null : _cachedChange);

    final Widget content;
    if (shownAssessment != null) {
      content = KeyedSubtree(
        key: ValueKey('assessment:${shownAssessment.id}'),
        child: AssessmentInspector(assessment: shownAssessment, onClose: widget.onClose),
      );
    } else if (shownChange != null) {
      content = KeyedSubtree(
        key: ValueKey('change:${shownChange.id}'),
        child: SingleChildScrollView(child: ChangeInspector(event: shownChange, onClose: widget.onClose)),
      );
    } else if (hasCompanion) {
      content = KeyedSubtree(
        key: const ValueKey('companion'),
        child: widget.idleCompanion!,
      );
    } else {
      content = const SizedBox.shrink(key: ValueKey('empty'));
    }

    final hasBody = shownAssessment != null || shownChange != null || hasCompanion;

    return AnimatedContainer(
      duration: sizeDuration,
      curve: isVisible ? ObservatoryMotion.enterCurve : ObservatoryMotion.exitCurve,
      width: isVisible ? widget.width + 1 : 0,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(),
      onEnd: () {
        if (!hasSelection && mounted && (_cachedAssessment != null || _cachedChange != null)) {
          setState(() {
            _cachedAssessment = null;
            _cachedChange = null;
          });
        }
      },
      child: !hasBody
          ? const SizedBox.shrink()
          : IgnorePointer(
              ignoring: !isVisible,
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
