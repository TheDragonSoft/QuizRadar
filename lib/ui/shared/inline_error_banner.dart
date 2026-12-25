import 'package:flutter/material.dart';

import '../../connectors/moodle/moodle_api_transport.dart';
import '../../core/models/models.dart';
import '../../theme/tokens.dart';

final _exceptionPrefixRe = RegExp(
  r'^(?:MoodleException|BackupException|UpdateException|'
  r'TimetableExtractionException|FormatException|TimeoutException|'
  r'Invalid argument\(s\)|Bad state|Unsupported operation|Exception|Error):\s*',
  caseSensitive: false,
);

/// Converts any thrown error into a plain, sanitized user-facing message
/// with technical Dart/connector class prefixes removed.
String formatUserError(
  Object error, {
  String fallback = 'Could not complete that action. Try again.',
}) {
  String raw;
  if (error is MoodleException) {
    raw = error.message;
  } else if (error is ArgumentError && error.message != null) {
    raw = error.message.toString();
  } else if (error is StateError) {
    raw = error.message;
  } else {
    raw = error.toString();
  }

  var cleaned = raw.trim();
  while (true) {
    final next = cleaned.replaceFirst(_exceptionPrefixRe, '').trim();
    if (next == cleaned) break;
    cleaned = next;
  }

  final safe = SyncRun.sanitizeErrorMessage(cleaned);
  if (safe == null || safe.isEmpty) return fallback;
  return safe;
}

/// Scrolls [key] into the upper viewport after layout, honoring reduced motion.
void scrollBannerIntoView(BuildContext context, GlobalKey key) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = key.currentContext;
    if (target == null || !target.mounted) return;
    Scrollable.ensureVisible(
      target,
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: 0.12,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
  });
}

/// Calm Celestial Observatory inline error callout with live-region semantics.
class InlineErrorBanner extends StatelessWidget {
  const InlineErrorBanner({
    super.key,
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: c.critical.withValues(alpha: isDark ? 0.12 : 0.08),
          borderRadius: ObservatoryRadius.card,
          border: Border.all(
            color: c.critical.withValues(alpha: isDark ? 0.45 : 0.35),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: c.critical,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                  color: c.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
