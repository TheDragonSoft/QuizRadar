import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../detail/detail_inspector.dart';

/// Opens the adaptive Mobile bottom sheet or Tablet side sheet for an
/// assessment or change event without stacking modals.
void showAssessmentInspectorSheet(BuildContext context, Assessment assessment) {
  if (MediaQuery.sizeOf(context).width >= 600) {
    _showTabletSideSheet(
      context,
      (ctx) => AssessmentInspector(
        assessment: assessment,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.80,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (ctx, sc) => Container(
        decoration: BoxDecoration(
          color: ctx.obs.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(ObservatoryRadius.lg)),
          border: Border(
            top: BorderSide(color: ctx.obs.hairlineStrong),
            left: BorderSide(color: ctx.obs.hairline),
            right: BorderSide(color: ctx.obs.hairline),
          ),
        ),
        child: Column(
          children: [
            const _SheetDragHandle(),
            Expanded(
              child: AssessmentInspector(
                assessment: assessment,
                scrollController: sc,
                onClose: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void showChangeInspectorSheet(BuildContext context, ChangeEvent event) {
  if (MediaQuery.sizeOf(context).width >= 600) {
    _showTabletSideSheet(
      context,
      (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ChangeInspector(
          event: event,
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
    return;
  }
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        color: ctx.obs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(ObservatoryRadius.lg)),
        border: Border(
          top: BorderSide(color: ctx.obs.hairlineStrong),
          left: BorderSide(color: ctx.obs.hairline),
          right: BorderSide(color: ctx.obs.hairline),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _SheetDragHandle(),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: ChangeInspector(
                event: event,
                onClose: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SheetDragHandle extends StatelessWidget {
  const _SheetDragHandle();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 6),
    child: Center(
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: context.obs.hairlineStrong,
          borderRadius: ObservatoryRadius.pill,
        ),
      ),
    ),
  );
}

void _showTabletSideSheet(BuildContext context, WidgetBuilder builder) {
  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close inspector',
    barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.36),
    transitionDuration: ObservatoryMotion.resolve(context, ObservatoryMotion.sheetEnter),
    pageBuilder: (ctx, _, __) => Align(
      alignment: Alignment.centerRight,
      child: SafeArea(
        child: Material(
          color: ctx.obs.surface,
          elevation: 8,
          child: SizedBox(
            width: 380,
            height: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: ctx.obs.hairline)),
              ),
              child: builder(ctx),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, __, page) {
      if (ObservatoryMotion.isReduced(ctx)) return page;
      return SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(
          CurvedAnimation(
            parent: anim,
            curve: ObservatoryMotion.enterCurve,
            reverseCurve: ObservatoryMotion.exitCurve,
          ),
        ),
        child: page,
      );
    },
  );
}
