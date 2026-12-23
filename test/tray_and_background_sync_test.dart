import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/background_sync.dart';
import 'package:quizradar/platform/desktop_tray.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/ui/schedule/schedule_screen.dart';

class _NullSecrets extends SecureSecretStore {
  @override
  Future<String?> readMoodleToken() async => null;
  @override
  Future<String?> readGmailAccessToken() async => null;
  @override
  Future<String?> readGmailRefreshToken() async => null;
  @override
  Future<int?> readGmailExpiresAtEpoch() async => null;
  @override
  Future<String?> readGeminiApiKey() async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopTrayService', () {
    test('formatTooltip stays privacy-safe across idle, syncing, and unseen states', () {
      expect(
        DesktopTrayService.formatTooltip(isSyncing: false, unseenChangeCount: 0),
        'QuizRadar',
      );
      expect(
        DesktopTrayService.formatTooltip(isSyncing: true, unseenChangeCount: 5),
        'QuizRadar: Syncing…',
      );
      expect(
        DesktopTrayService.formatTooltip(isSyncing: false, unseenChangeCount: 1),
        'QuizRadar: 1 unseen update',
      );
      expect(
        DesktopTrayService.formatTooltip(isSyncing: false, unseenChangeCount: 4),
        'QuizRadar: 4 unseen updates',
      );
    });

    test('configure sends tray state and routes native onSyncRequested callback', () async {
      const channel = MethodChannel('test.quizradar.tray');
      Map<String, dynamic>? capturedArgs;
      var syncCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'configure') {
              capturedArgs = Map<String, dynamic>.from(call.arguments as Map);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = DesktopTrayService(
        channel: channel,
        enabledOverride: true,
      );
      service.attach(onSyncRequested: () => syncCalls++);
      await service.configure(
        minimizeToTray: true,
        isSyncing: false,
        unseenChangeCount: 2,
      );

      expect(capturedArgs?['minimizeToTray'], isTrue);
      expect(capturedArgs?['isSyncing'], isFalse);
      expect(capturedArgs?['tooltip'], 'QuizRadar: 2 unseen updates');

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('onSyncRequested'),
            ),
            (_) {},
          );
      expect(syncCalls, 1);

      service.detach();
      service.dispose();
    });
  });

  group('BackgroundSyncController', () {
    test('normalizes invalid intervals to 30 min default', () {
      expect(BackgroundSyncController.normalizeInterval(null), 30);
      expect(BackgroundSyncController.normalizeInterval(0), 0);
      expect(BackgroundSyncController.normalizeInterval(15), 15);
      expect(BackgroundSyncController.normalizeInterval(30), 30);
      expect(BackgroundSyncController.normalizeInterval(60), 60);
      expect(BackgroundSyncController.normalizeInterval(99), 30);
    });

    test('throttles resume catch-up, honors recordSyncAttempt, skips disconnected/in-flight, and stops on dispose', () async {
      var now = DateTime(2026, 12, 23, 10, 0);
      var syncing = false;
      var connected = true;
      var runs = 0;

      final ctrl = BackgroundSyncController(
        onTriggerSync: () async {
          runs++;
        },
        isSyncing: () => syncing,
        hasConnectedSources: () => connected,
        clock: () => now,
        enableInTests: true,
      );

      ctrl.start(intervalMinutes: 15);

      now = now.add(const Duration(minutes: 5));
      expect(await ctrl.handleAppResumed(), isFalse);
      expect(runs, 0);

      now = now.add(const Duration(minutes: 11));
      expect(await ctrl.handleAppResumed(), isTrue);
      expect(runs, 1);

      // Manual sync resets resume throttle clock.
      now = now.add(const Duration(minutes: 14));
      ctrl.recordSyncAttempt();
      now = now.add(const Duration(minutes: 5));
      expect(await ctrl.handleAppResumed(), isFalse);
      expect(runs, 1);

      // Already syncing -> skipped.
      now = now.add(const Duration(minutes: 20));
      syncing = true;
      expect(await ctrl.handleAppResumed(), isFalse);
      syncing = false;

      // Disconnected -> skipped.
      connected = false;
      expect(await ctrl.handleAppResumed(), isFalse);
      connected = true;

      // Off -> skipped.
      ctrl.updateInterval(0);
      expect(await ctrl.handleAppResumed(), isFalse);

      // Dispose stops all future catch-up syncs.
      ctrl.updateInterval(15);
      ctrl.dispose();
      now = now.add(const Duration(hours: 2));
      expect(await ctrl.handleAppResumed(), isFalse);
      expect(runs, 1);
    });
  });

  group('Slot validation & AppController.saveSlot', () {
    test('parseStrictMinutes requires 2-digit minutes and valid 24-hour bounds', () {
      expect(parseStrictMinutes('09:00'), 540);
      expect(parseStrictMinutes('9:05'), 545);
      expect(parseStrictMinutes('9:5'), isNull);
      expect(parseStrictMinutes('24:00'), isNull);
      expect(parseStrictMinutes('12:60'), isNull);
    });

    test('saveSlot creates new course with distinct color and preserves concurrent state', () async {
      final store = InMemoryStore();
      addTearDown(store.close);
      await store.saveCourse(const Course(id: 'CSE241', name: 'EDA'));

      final container = ProviderContainer(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_NullSecrets()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(appControllerProvider.future);
      await container.read(appControllerProvider.notifier).saveSlot(
            const ScheduleSlot(
              id: 'slot-new',
              courseId: 'DIGITAL SIGNAL PROCESSING',
              dayIndex: 2,
              startTime: '10:00',
              endTime: '11:30',
              room: 'B-204',
              slotType: 'Seminar',
              weekParity: WeekParity.weekA,
            ),
            newCourseName: 'Digital Signal Processing',
          );

      final next = container.read(appControllerProvider).value!;
      expect(next.courses.length, 2);
      expect(
        next.courses.map((c) => c.colorHex.toUpperCase()).toSet().length,
        2,
      );
      expect(next.slots.single.slotType, 'Seminar');
      expect(next.slots.single.weekParity, WeekParity.weekA);
    });
  });
}
