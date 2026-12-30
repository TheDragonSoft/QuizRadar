import '../../core/plan/conflict_detector.dart';
import '../../platform/android_widget.dart';
import '../../platform/background_sync.dart';
import '../../platform/desktop_tray.dart';
import '../../state/app_controller.dart';
import 'shell_shortcuts.dart';

/// Coordinates debounced/diffed background sync, Windows tray, and Android
/// home-screen widget updates without recomputing on unrelated UI rebuilds.
class ShellPlatformCoordinator {
  ShellPlatformCoordinator({
    required this.bgSync,
    required this.tray,
    required this.widgetService,
  });

  final BackgroundSyncController bgSync;
  final DesktopTrayService tray;
  final AndroidWidgetService widgetService;

  bool _syncedOnce = false;
  int? _lastAutoSyncMinutes;
  (bool, bool, int, bool, bool, Object, Object, Object, Object)? _lastTrayInputs;
  (bool, bool, int, int, bool, String)? _lastTraySnapshot;
  (Object, Object, Object, Object, String, bool, bool)? _lastWidgetInputs;

  void sync(AppState s) {
    if (!_syncedOnce) {
      _syncedOnce = true;
      _lastAutoSyncMinutes = s.autoSyncMinutes;
      bgSync.start(intervalMinutes: s.autoSyncMinutes);
    } else if (_lastAutoSyncMinutes != s.autoSyncMinutes) {
      _lastAutoSyncMinutes = s.autoSyncMinutes;
      bgSync.updateInterval(s.autoSyncMinutes);
    }

    if (tray.isSupported) {
      final trayInputs = (
        s.minimizeToTray, s.isSyncing, s.unseenChangeCount,
        s.moodleAuthExpired, s.gmailAuthExpired,
        s.assessments, s.courses, s.slots, s.scheduleExceptions,
      );
      if (_lastTrayInputs != trayInputs) {
        _lastTrayInputs = trayInputs;
        final conflictedCount = ConflictDetector.countActiveConflicts(s.assessments, DateTime.now());
        final authExpired = s.moodleAuthExpired || s.gmailAuthExpired;
        final nextUp = buildTrayNextUpSummary(s);
        final snapshot = (s.minimizeToTray, s.isSyncing, s.unseenChangeCount, conflictedCount, authExpired, nextUp);
        if (_lastTraySnapshot != snapshot) {
          _lastTraySnapshot = snapshot;
          tray.configure(
            minimizeToTray: s.minimizeToTray,
            isSyncing: s.isSyncing,
            unseenChangeCount: s.unseenChangeCount,
            conflictedCount: conflictedCount,
            authExpired: authExpired,
            nextUpSummary: nextUp,
          );
        }
      }
    }

    if (AndroidWidgetService.isSupported) {
      final widgetInputs = (
        s.courses, s.slots, s.scheduleExceptions, s.assessments,
        s.activeSemesterId, s.moodleConnected, s.gmailConnected,
      );
      if (_lastWidgetInputs != widgetInputs) {
        _lastWidgetInputs = widgetInputs;
        widgetService.sync(s);
      }
    }
  }
}
