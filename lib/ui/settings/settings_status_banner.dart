import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// Shared dismissible inline status/error banner used across Desktop/Tablet
/// `SettingsScreen` and pushed Mobile Settings subpages (`UC-10.2`).
class SettingsStatusBanner extends StatelessWidget {
  const SettingsStatusBanner({
    super.key,
    required this.message,
    required this.onDismiss,
    this.isError,
  });

  final String message;
  final VoidCallback onDismiss;
  final bool? isError;

  static bool looksLikeError(String msg) {
    final lower = msg.toLowerCase();
    return lower.contains('error') ||
        lower.contains('failed') ||
        lower.contains('could not') ||
        lower.contains('invalid') ||
        lower.contains('rejected') ||
        lower.contains('expired') ||
        lower.contains('must ') ||
        lower.contains('warning') ||
        lower.contains('cannot ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final errorTone = isError ?? looksLikeError(message);
    final bg = errorTone ? c.critical.withValues(alpha: 0.10) : c.accentSoft;
    final border = (errorTone ? c.critical : c.accent).withValues(alpha: 0.35);
    final iconColor = errorTone ? c.critical : c.accent;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: ObservatoryRadius.chip,
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Icon(
              errorTone
                  ? Icons.error_outline_rounded
                  : Icons.info_outline_rounded,
              size: 18,
              color: iconColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  message,
                  style: TextStyle(fontSize: 13, color: c.ink, height: 1.35),
                ),
              ),
            ),
            IconButton(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: 'Dismiss message',
              onPressed: onDismiss,
              icon: Icon(Icons.close_rounded, size: 18, color: c.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}
