import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/models/models.dart';

class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.assessmentId,
    required this.title,
    required this.body,
    required this.scheduledAtUtc,
  });

  final int id;
  final String assessmentId;
  final String title;
  final String body;
  final DateTime scheduledAtUtc;
}

/// Cross-platform local notifications & alerts service for Android + Windows
/// (Linux/macOS/iOS ready), using `flutter_local_notifications`.
class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
      _customPlugin = plugin != null;

  static const String _windowsAppUserModelId = 'com.quizradar.app';
  static const String _windowsGuid = 'a9f4c2e1-7b38-4d62-9e51-8c3a0f2d7b41';
  static const String _remindersChannelId = 'quizradar_reminders';
  static const String _changesChannelId = 'quizradar_changes';
  static const int _maxScheduledReminders = 24;
  static const int _testAlertId = 9001;
  static const int _changeAlertId = 9002;

  final FlutterLocalNotificationsPlugin _plugin;
  final bool _customPlugin;
  final Set<int> _scheduledReminderIds = <int>{};
  Future<bool>? _initFuture;
  bool _initialized = false;
  static bool _tzInitialized = false;

  bool get _skipInTest =>
      !_customPlugin && Platform.environment.containsKey('FLUTTER_TEST');

  Future<bool> ensureInitialized() {
    if (_skipInTest) return Future.value(false);
    if (_initialized) return Future.value(true);
    return _initFuture ??= _doInitialize();
  }

  Future<bool> _doInitialize() async {
    try {
      if (!_tzInitialized) {
        tz_data.initializeTimeZones();
        _tzInitialized = true;
      }

      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const linuxSettings = LinuxInitializationSettings(
        defaultActionName: 'Open QuizRadar',
      );
      const windowsSettings = WindowsInitializationSettings(
        appName: 'QuizRadar',
        appUserModelId: _windowsAppUserModelId,
        guid: _windowsGuid,
        groupName: 'quizradar',
      );

      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
        macOS: darwinSettings,
        linux: linuxSettings,
        windows: windowsSettings,
      );

      final ok = await _plugin.initialize(settings: initSettings);
      _initialized = ok ?? true;
      return _initialized;
    } catch (_) {
      _initFuture = null;
      rethrow;
    }
  }

  /// Requests OS notification permission where required (Android 13+, iOS/macOS).
  Future<bool> requestPermission() async {
    if (_skipInTest) return true;
    await ensureInitialized();
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return (await android?.requestNotificationsPermission()) ?? true;
    }
    if (Platform.isIOS) {
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      return (await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          )) ??
          true;
    }
    return true;
  }

  /// Pure, deterministic reminder planner (unit-testable without OS channels).
  /// Follows Honesty Doctrine: never fabricates an assessment time in copy.
  static List<ScheduledReminder> buildExamReminders(
    List<Assessment> assessments, {
    required DateTime nowLocal,
  }) {
    final minScheduleInstant = nowLocal.add(const Duration(minutes: 5));
    final reminders = <ScheduledReminder>[];

    final upcoming = <(Assessment, DateTime)>[];
    for (final a in assessments) {
      final rawDate = a.dateIso;
      if (rawDate == null || rawDate.isEmpty) continue;
      final parsed = DateTime.tryParse(rawDate);
      if (parsed == null) continue;
      final localDate = rawDate.contains('T') ? parsed.toLocal() : parsed;
      if (a.submissionStatus == SubmissionStatus.submitted ||
          a.submissionStatus == SubmissionStatus.graded ||
          a.effectiveLifecycleState == AssessmentLifecycleState.archived ||
          a.effectiveLifecycleState == AssessmentLifecycleState.dismissed) {
        continue;
      }
      upcoming.add((a, localDate));
    }
    upcoming.sort((a, b) => a.$2.compareTo(b.$2));

    for (final (item, date) in upcoming) {
      final parsedHm = _parseHm(item.startTime);
      final targetLocal = DateTime(
        date.year,
        date.month,
        date.day,
        parsedHm?.$1 ?? 9,
        parsedHm?.$2 ?? 0,
      );

      final courseLabel = (item.courseId != null && item.courseId!.isNotEmpty)
          ? item.courseId!
          : item.type.label;
      final roomSuffix = (item.room != null && item.room!.trim().isNotEmpty)
          ? ' · Room ${item.room!.trim()}'
          : '';
      final timeSuffix =
          parsedHm != null ? ' at ${item.startTime!.trim()}' : '';

      // 24-hour heads-up reminder
      final t24 = targetLocal.subtract(const Duration(hours: 24));
      if (t24.isAfter(minScheduleInstant)) {
        reminders.add(
          ScheduledReminder(
            id: _stableReminderId(item.id, '24h'),
            assessmentId: item.id,
            title: '$courseLabel · ${item.title}',
            body: 'Tomorrow$timeSuffix$roomSuffix',
            scheduledAtUtc: t24.toUtc(),
          ),
        );
      }

      // 2-hour heads-up reminder only when a real time is known (Honesty Doctrine)
      if (parsedHm != null) {
        final t2 = targetLocal.subtract(const Duration(hours: 2));
        if (t2.isAfter(minScheduleInstant)) {
          reminders.add(
            ScheduledReminder(
              id: _stableReminderId(item.id, '2h'),
              assessmentId: item.id,
              title: 'In 2 hours · $courseLabel',
              body: '${item.title} (${item.startTime!.trim()}$roomSuffix)',
              scheduledAtUtc: t2.toUtc(),
            ),
          );
        }
      }
    }

    reminders.sort((a, b) => a.scheduledAtUtc.compareTo(b.scheduledAtUtc));
    return reminders.take(_maxScheduledReminders).toList();
  }

  /// Cancels scheduled 24h & 2h reminders for deleted/archived assessment IDs,
  /// even across app restarts on Windows where in-memory IDs are empty.
  Future<void> cancelForAssessments(List<String> assessmentIds) async {
    if (_skipInTest || assessmentIds.isEmpty) return;
    try {
      await ensureInitialized();
      for (final aId in assessmentIds) {
        for (final kind in const ['24h', '2h']) {
          final nid = _stableReminderId(aId, kind);
          try {
            await _plugin.cancel(id: nid);
          } catch (_) {}
          _scheduledReminderIds.remove(nid);
        }
      }
    } catch (_) {}
  }

  /// Syncs scheduled OS reminders with the current assessment list.
  Future<int> syncExamReminders(
    List<Assessment> assessments, {
    required bool enabled,
    DateTime? nowLocal,
  }) async {
    if (_skipInTest) return 0;
    try {
      await ensureInitialized();
      if (Platform.isWindows) {
        // Cancel only tracked reminder IDs on Windows so active change/test toasts stay visible.
        for (final prevId in _scheduledReminderIds.toList()) {
          try {
            await _plugin.cancel(id: prevId);
          } catch (_) {}
        }
        _scheduledReminderIds.clear();
      } else {
        try {
          await _plugin.cancelAllPendingNotifications();
        } catch (_) {
          for (final prevId in _scheduledReminderIds.toList()) {
            try {
              await _plugin.cancel(id: prevId);
            } catch (_) {}
          }
        }
        _scheduledReminderIds.clear();
      }
      if (!enabled) return 0;

      final items = buildExamReminders(
        assessments,
        nowLocal: nowLocal ?? DateTime.now(),
      );
      final details = _reminderDetails();
      for (final item in items) {
        final tzWhen = tz.TZDateTime.from(item.scheduledAtUtc, tz.UTC);
        await _plugin.zonedSchedule(
          id: item.id,
          title: item.title,
          body: item.body,
          scheduledDate: tzWhen,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'assessment:${item.assessmentId}',
        );
        _scheduledReminderIds.add(item.id);
      }
      return items.length;
    } catch (_) {
      return 0;
    }
  }

  /// Fires a crisp alert when background/manual sync detects new unseen changes.
  Future<void> notifyNewChanges(
    List<ChangeEvent> newChanges, {
    required bool enabled,
  }) async {
    if (!enabled || newChanges.isEmpty || _skipInTest) return;
    try {
      await ensureInitialized();
      final (title, body) = formatChangeAlert(newChanges);
      await _plugin.show(
        id: _changeAlertId,
        title: title,
        body: body,
        notificationDetails: _changeDetails(),
        payload: 'changes',
      );
    } catch (_) {
      // Never fail sync if OS notification permission was denied.
    }
  }

  /// Pure formatter for sync change alerts (unit-testable).
  static (String title, String body) formatChangeAlert(
    List<ChangeEvent> changes,
  ) {
    if (changes.length == 1) {
      final c = changes.first;
      final prefix = c.courseId != null && c.courseId!.isNotEmpty
          ? '${c.courseId} · '
          : '';
      return ('$prefix${c.title}', c.summary);
    }
    final top = changes.take(2).map((c) => c.title).join(' · ');
    final more = changes.length > 2 ? ' (+${changes.length - 2} more)' : '';
    return ('${changes.length} new QuizRadar updates', '$top$more');
  }

  /// Sends an immediate test alert after requesting OS permission.
  Future<bool> sendTestAlert() async {
    if (_skipInTest) return true;
    final granted = await requestPermission();
    if (!granted) return false;
    await _plugin.show(
      id: _testAlertId,
      title: 'QuizRadar alerts are active',
      body: 'You will receive exam reminders and live Moodle/Gmail change alerts.',
      notificationDetails: _reminderDetails(),
      payload: 'test',
    );
    return true;
  }

  NotificationDetails _reminderDetails() => const NotificationDetails(
    android: AndroidNotificationDetails(
      _remindersChannelId,
      'Exam & Deadline Reminders',
      channelDescription: 'Upcoming quiz, exam, and assignment reminders.',
      importance: Importance.high,
      priority: Priority.high,
    ),
    windows: WindowsNotificationDetails(),
  );

  NotificationDetails _changeDetails() => const NotificationDetails(
    android: AndroidNotificationDetails(
      _changesChannelId,
      'Moodle & Gmail Alerts',
      channelDescription: 'New grades, deadline changes, and professor emails.',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
    windows: WindowsNotificationDetails(),
  );

  static (int, int)? _parseHm(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return (h, min);
  }

  static int _stableReminderId(String assessmentId, String tag) {
    var hash = 2166136261;
    for (final unit in '$assessmentId:$tag'.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 10000 + (hash % 10000);
  }
}
