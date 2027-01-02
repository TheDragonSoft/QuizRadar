import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import 'notification_planner.dart';

export 'notification_planner.dart';

/// Cross-platform local notifications & alerts service for Android + Windows
/// with 3 distinct Android channels, Quiet Hours Morning Digest, fingerprint
/// fast-skip, per-ID diffed OS alarm scheduling, and silent permission
/// inspection (`UC-09.3`–`UC-09.6`).
class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
      _customPlugin = plugin != null;

  static const String _windowsAppUserModelId = 'com.quizradar.app';
  static const String _windowsGuid = 'a9f4c2e1-7b38-4d62-9e51-8c3a0f2d7b41';
  static const String remindersChannelId = 'quizradar_reminders';
  static const String changesChannelId = 'quizradar_changes';
  static const String syncHealthChannelId = 'quizradar_sync_health';
  static const int _testAlertId = 9001;
  static const int _changeAlertId = 9002;
  static const int _morningDigestId = 9003;
  static const int _syncHealthAlertId = 9004;

  final FlutterLocalNotificationsPlugin _plugin;
  final bool _customPlugin;
  final Map<int, String> _scheduledSignatures = <int, String>{};
  final AsyncMutex _reminderLock = AsyncMutex();
  String? _lastScheduleFingerprint;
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
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_quizradar'),
        iOS: darwin, macOS: darwin,
        linux: LinuxInitializationSettings(defaultActionName: 'Open QuizRadar'),
        windows: WindowsInitializationSettings(
          appName: 'QuizRadar', appUserModelId: _windowsAppUserModelId,
          guid: _windowsGuid, groupName: 'quizradar',
        ),
      );
      final ok = await _plugin.initialize(settings: initSettings);
      _initialized = ok ?? true;
      return _initialized;
    } catch (_) {
      _initFuture = null;
      rethrow;
    }
  }

  /// Silent OS permission check (never triggers a runtime permission prompt).
  Future<bool> areNotificationsEnabled() async {
    if (_skipInTest) return true;
    try {
      await ensureInitialized();
      if (Platform.isAndroid) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        return (await android?.areNotificationsEnabled()) ?? true;
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Contextual OS notification permission request (called only on user toggle/action).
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
      return (await ios?.requestPermissions(alert: true, badge: true, sound: true)) ?? true;
    }
    return true;
  }

  static List<ScheduledReminder> buildExamReminders(
    List<Assessment> assessments, {
    required DateTime nowLocal,
    QuietHoursConfig config = const QuietHoursConfig(),
    List<Course> courses = const [],
  }) => NotificationPlanner.buildExamReminders(
    assessments, nowLocal: nowLocal, config: config, courses: courses,
  );

  static (String title, String body) formatChangeAlert(
    List<ChangeEvent> changes, {List<Course> courses = const []}
  ) => NotificationPlanner.formatChangeAlert(changes, courses: courses);

  static String _signatureFor(ScheduledReminder item) =>
      '${item.title}|${item.body}|${item.scheduledAtUtc.microsecondsSinceEpoch}';

  Future<void> cancelForAssessments(List<String> assessmentIds) async {
    if (_skipInTest || assessmentIds.isEmpty) return;
    await _reminderLock.runExclusive(() async {
      _lastScheduleFingerprint = null;
      try {
        await ensureInitialized();
        for (final aId in assessmentIds) {
          for (final kind in const ['48h', '24h', '2h']) {
            final nid = NotificationPlanner.stableReminderId(aId, kind);
            try { await _plugin.cancel(id: nid); } catch (_) {}
            _scheduledSignatures.remove(nid);
          }
        }
      } catch (_) {}
    });
  }

  Future<int> syncExamReminders(
    List<Assessment> assessments, {
    required bool enabled,
    DateTime? nowLocal,
    QuietHoursConfig config = const QuietHoursConfig(),
    List<Course> courses = const [],
  }) async {
    if (_skipInTest) return 0;
    return _reminderLock.runExclusive(() async {
      try {
        final items = enabled
            ? buildExamReminders(assessments, nowLocal: nowLocal ?? DateTime.now(), config: config, courses: courses)
            : const <ScheduledReminder>[];
        final fingerprint = NotificationPlanner.scheduleFingerprint(enabled: enabled, items: items);
        if (_lastScheduleFingerprint == fingerprint) return items.length;

        await ensureInitialized();
        _lastScheduleFingerprint = null;
        if (!enabled) {
          for (final prevId in _scheduledSignatures.keys.toList()) {
            try { await _plugin.cancel(id: prevId); } catch (_) {}
          }
          _scheduledSignatures.clear();
          _lastScheduleFingerprint = fingerprint;
          return 0;
        }

        final desired = <int, (ScheduledReminder, String)>{
          for (final item in items) item.id: (item, _signatureFor(item)),
        };
        for (final prevId in _scheduledSignatures.keys.toList()) {
          if (!desired.containsKey(prevId)) {
            try { await _plugin.cancel(id: prevId); } catch (_) {}
            _scheduledSignatures.remove(prevId);
          }
        }
        NotificationDetails? details;
        for (final MapEntry(key: id, value: (item, sig)) in desired.entries) {
          if (_scheduledSignatures[id] == sig) continue;
          details ??= _reminderDetails();
          await _plugin.zonedSchedule(
            id: id, title: item.title, body: item.body,
            scheduledDate: tz.TZDateTime.from(item.scheduledAtUtc, tz.UTC),
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: 'assessment:${item.assessmentId}',
          );
          _scheduledSignatures[id] = sig;
        }
        _lastScheduleFingerprint = fingerprint;
        return items.length;
      } catch (_) {
        return 0;
      }
    });
  }

  /// Dispatches grouped change alerts immediately, or schedules 1 Morning Digest
  /// at `quietEnd` if called during Quiet Hours (`UC-09.4`, `UC-09.5`).
  Future<bool> notifyNewChanges(
    List<ChangeEvent> newChanges, {
    required bool enabled,
    QuietHoursConfig quietHours = const QuietHoursConfig(),
    List<Course> courses = const [],
    DateTime? nowLocal,
  }) async {
    if (!enabled || newChanges.isEmpty || _skipInTest) return false;
    final now = nowLocal ?? DateTime.now();
    try {
      await ensureInitialized();
      if (NotificationPlanner.isInQuietHours(now, quietHours)) {
        final deliverAt = NotificationPlanner.nextQuietEnd(now, quietHours);
        final (title, body) = NotificationPlanner.formatMorningDigest(newChanges);
        await _plugin.zonedSchedule(
          id: _morningDigestId, title: title, body: body,
          scheduledDate: tz.TZDateTime.from(deliverAt.toUtc(), tz.UTC),
          notificationDetails: _changeDetails(),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'changes',
        );
        return false; // deferred to morning digest
      }
      final (title, body) = formatChangeAlert(newChanges, courses: courses);
      await _plugin.show(
        id: _changeAlertId, title: title, body: body,
        notificationDetails: _changeDetails(), payload: 'changes',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Cancels any deferred Morning Digest once the student reads updates (`UC-09.4`).
  Future<void> cancelMorningDigest() async {
    if (_skipInTest) return;
    try {
      await ensureInitialized();
      await _plugin.cancel(id: _morningDigestId);
    } catch (_) {}
  }

  /// Low-priority sync health / auth-expired alert on dedicated Android channel.
  Future<void> notifySyncHealth(String title, String body) async {
    if (_skipInTest) return;
    try {
      await ensureInitialized();
      await _plugin.show(
        id: _syncHealthAlertId, title: title, body: body,
        notificationDetails: _syncHealthDetails(), payload: 'settings',
      );
    } catch (_) {}
  }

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
      remindersChannelId, 'Exam & Deadline Reminders',
      channelDescription: 'Upcoming quiz, exam, and assignment reminders.',
      importance: Importance.high, priority: Priority.high,
    ),
    windows: WindowsNotificationDetails(),
  );

  NotificationDetails _changeDetails() => const NotificationDetails(
    android: AndroidNotificationDetails(
      changesChannelId, 'Grades & Course Updates',
      channelDescription: 'New grades, deadline changes, and professor emails.',
      importance: Importance.defaultImportance, priority: Priority.defaultPriority,
    ),
    windows: WindowsNotificationDetails(),
  );

  NotificationDetails _syncHealthDetails() => const NotificationDetails(
    android: AndroidNotificationDetails(
      syncHealthChannelId, 'Sync Health & Auth Alerts',
      channelDescription: 'Session expiry and source connectivity notices.',
      importance: Importance.low, priority: Priority.low,
    ),
    windows: WindowsNotificationDetails(),
  );
}
