import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'busy_label.dart';

Widget _closeBtn(BuildContext context, VoidCallback? onClose, {double size = 48, double iconSize = 20}) =>
    SizedBox(
      width: size,
      height: size,
      child: IconButton(
        onPressed: onClose ?? () => Navigator.of(context).maybePop(),
        tooltip: 'Close',
        padding: EdgeInsets.zero,
        icon: Icon(Icons.close_rounded, size: iconSize, color: context.obs.inkMuted),
      ),
    );

/// Consistent modal bottom-sheet chrome with handle, header, and keyboard padding.
class ObservatorySheetFrame extends StatelessWidget {
  const ObservatorySheetFrame({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.showDragHandle = true,
    this.showCloseButton = false,
    this.onClose,
    this.contentPadding,
    this.padKeyboard = true,
  });

  final String? title, subtitle;
  final Widget? trailing;
  final Widget child;
  final bool showDragHandle, showCloseButton, padKeyboard;
  final VoidCallback? onClose;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tt = Theme.of(context).textTheme;
    final hasHeader = title != null || trailing != null || showCloseButton;
    return Padding(
      padding: EdgeInsets.only(bottom: padKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(ObservatoryRadius.lg)),
          border: Border.all(color: c.hairlineStrong),
        ),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (showDragHandle)
              Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: Center(child: Container(
                width: 36, height: 4, decoration: BoxDecoration(color: c.hairlineStrong, borderRadius: ObservatoryRadius.pill),
              ))),
            if (hasHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    if (title != null) Text(title!, style: tt.titleMedium),
                    if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: tt.bodySmall)],
                  ])),
                  if (trailing != null) trailing!,
                  if (showCloseButton) _closeBtn(context, onClose),
                ]),
              ),
            if (title != null) Divider(height: 1, color: c.hairline),
            Flexible(child: Padding(padding: contentPadding ?? const EdgeInsets.all(ObservatorySpace.lg), child: child)),
          ]),
        ),
      ),
    );
  }
}

/// Presents a modal bottom sheet with transparent backing for [ObservatorySheetFrame].
Future<T?> showObservatorySheet<T>(BuildContext context, {required WidgetBuilder builder, bool isScrollControlled = true, bool useSafeArea = true}) =>
    showModalBottomSheet<T>(context: context, backgroundColor: Colors.transparent, elevation: 0, isScrollControlled: isScrollControlled, useSafeArea: useSafeArea, builder: builder);

/// Observatory dialog frame with restrained header, body, and action bar.
class ObservatoryDialogFrame extends StatelessWidget {
  const ObservatoryDialogFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    required this.child,
    this.actions,
    this.maxWidth = 480,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget child;
  final List<Widget>? actions;
  final double maxWidth;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tt = Theme.of(context).textTheme;
    return Dialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: ObservatoryRadius.sheet, side: BorderSide(color: c.hairlineStrong)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: const EdgeInsets.all(ObservatorySpace.xl), child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (icon != null) Padding(padding: const EdgeInsets.only(top: 2, right: 10), child: Icon(icon, size: 20, color: iconColor ?? c.accent)),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: tt.titleMedium),
                if (subtitle != null) ...[const SizedBox(height: ObservatorySpace.xs), Text(subtitle!, style: tt.bodySmall)],
              ])),
              if (onClose != null)
                _closeBtn(
                  context,
                  onClose,
                  size: MediaQuery.sizeOf(context).width < 600
                      ? ObservatoryTouch.mobileMin
                      : ObservatoryTouch.desktopMin,
                  iconSize: 18,
                ),
            ]),
            const SizedBox(height: ObservatorySpace.md),
            Flexible(child: child),
            if (actions != null && actions!.isNotEmpty) ...[
              const SizedBox(height: ObservatorySpace.xl),
              Wrap(alignment: WrapAlignment.end, spacing: ObservatorySpace.sm, runSpacing: ObservatorySpace.sm, children: actions!),
            ],
          ],
        )),
      ),
    );
  }
}

/// Standard two-button Observatory confirmation dialog returning `true` iff confirmed.
Future<bool> showObservatoryConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => ObservatoryDialogFrame(
        title: title,
        icon: destructive ? Icons.warning_amber_rounded : null,
        iconColor: destructive ? ctx.obs.critical : null,
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(cancelLabel)),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(backgroundColor: ctx.obs.critical, foregroundColor: Theme.of(ctx).colorScheme.onError) : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
        child: Text(body, style: Theme.of(ctx).textTheme.bodyMedium),
      ),
    ) ??
    false;

/// Reduced-motion-safe page route matching the Observatory sheet timing.
Route<T> observatoryPageRoute<T>(WidgetBuilder builder) {
  final reduced = WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;
  return PageRouteBuilder<T>(
    transitionDuration: reduced ? Duration.zero : ObservatoryMotion.sheetEnter,
    reverseTransitionDuration:
        reduced ? Duration.zero : ObservatoryMotion.sheetExit,
    pageBuilder: (context, __, ___) => builder(context),
    transitionsBuilder: (context, animation, __, child) {
      if (ObservatoryMotion.isReduced(context)) return child;
      final curved = CurvedAnimation(parent: animation, curve: ObservatoryMotion.enterCurve, reverseCurve: ObservatoryMotion.exitCurve);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.06, 0), end: Offset.zero).animate(curved), child: child),
      );
    },
  );
}

/// Consistent mobile pushed subpage scaffold with hairline command bar and sync indicator.
class ObservatorySubpageScaffold extends StatelessWidget {
  const ObservatorySubpageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.isSyncing = false,
    this.onBack,
    required this.body,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final bool isSyncing;
  final VoidCallback? onBack;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(children: [
        Container(
          decoration: BoxDecoration(color: c.commandBar, border: Border(bottom: BorderSide(color: c.hairline))),
          child: SafeArea(
            bottom: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.all(ObservatorySpace.xs),
                child: Row(children: [
                  SizedBox(width: ObservatoryTouch.mobileMin, height: ObservatoryTouch.mobileMin, child: IconButton(
                    tooltip: 'Back',
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                    icon: Icon(Icons.arrow_back_rounded, size: 20, color: c.ink),
                  )),
                  const SizedBox(width: ObservatorySpace.xs),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleMedium),
                    if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodySmall),
                  ])),
                  if (actions != null) ...actions!,
                ]),
              ),
            ),
          ),
        ),
        if (isSyncing) const ObservatorySyncHairline(),
        Expanded(child: body),
      ]),
    );
  }
}

/// Shows a dock-aware floating snack bar styled for Celestial Observatory.
void showObservatoryToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
  Duration duration = const Duration(seconds: 4),
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final aboveDock = MediaQuery.sizeOf(context).width < 600 && MediaQuery.viewInsetsOf(context).bottom < 100;
  final bottom = aboveDock ? math.max(12.0, MediaQuery.paddingOf(context).bottom + 8.0) + 74.0 : 18.0;
  final iconColor = isDark ? context.obs.critical : ObservatoryColors.obsidianNight.critical;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: duration,
      margin: EdgeInsets.fromLTRB(16, 0, 16, bottom),
      content: Row(children: [
        if (isError) ...[Icon(Icons.error_outline_rounded, size: 18, color: iconColor), const SizedBox(width: ObservatorySpace.sm)],
        Expanded(child: Text(message)),
      ]),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
    ));
}
