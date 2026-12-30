import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Semantic tactile haptics guarded strictly to touch platforms (`android` / `iOS`).
class ObservatoryHaptics {
  const ObservatoryHaptics._();

  static bool get _isTouch =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Subtle tick for tab selection, filter chips, and day switches.
  static void selection() {
    if (_isTouch) HapticFeedback.selectionClick();
  }

  /// Light impact for primary button taps, FAB open, and save actions.
  static void confirm() {
    if (_isTouch) HapticFeedback.lightImpact();
  }

  /// Medium impact for completed checklist, resolved conflict, or sync finish.
  static void success() {
    if (_isTouch) HapticFeedback.mediumImpact();
  }

  /// Stronger tap for conflict warning or validation attention.
  static void warning() {
    if (_isTouch) HapticFeedback.heavyImpact();
  }

  /// Distinct impact for delete/dismiss actions.
  static void destructive() {
    if (_isTouch) HapticFeedback.heavyImpact();
  }

  /// Crisp detent for pull-to-refresh threshold or snap points.
  static void detent() {
    if (_isTouch) HapticFeedback.selectionClick();
  }
}

/// Backward-compatible tactile helper for existing Observatory widgets.
void observatoryHaptic({bool impact = false}) {
  if (impact) {
    ObservatoryHaptics.confirm();
  } else {
    ObservatoryHaptics.selection();
  }
}
