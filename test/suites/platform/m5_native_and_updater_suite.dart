import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/android_widget.dart';
import 'package:quizradar/platform/desktop_intake.dart';
import 'package:quizradar/platform/desktop_tray.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/platform/updater.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/settings/settings_sync_diagnostics_card.dart';
import 'package:quizradar/ui/shell/command_palette_entries.dart';

class _NoopSecrets extends SecureSecretStore {
  @override Future<String?> readMoodleToken() async => null;
  @override Future<void> writeMoodleToken(String t) async {}
  @override Future<void> clearMoodleToken() async {}
  @override Future<String?> readGmailAccessToken() async => null;
  @override Future<void> writeGmailAccessToken(String t) async {}
  @override Future<String?> readGmailRefreshToken() async => null;
  @override Future<void> writeGmailRefreshToken(String t) async {}
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => null;
  @override Future<void> writeGeminiApiKey(String k) async {}
  @override Future<void> clearGeminiApiKey() async {}
  @override Future<void> clearAll() async {}
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._responder);
  final Future<ResponseBody> Function(RequestOptions) _responder;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) =>
      _responder(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('DesktopTrayService 3-state & next-up tooltip (UC-10.3)', () {
    test('resolves idle, syncing, and attention states + formats tooltip with next-up', () {
      expect(DesktopTrayService.resolveState(isSyncing: true, unseenChangeCount: 0), TrayVisualState.syncing);
      expect(DesktopTrayService.resolveState(isSyncing: false, unseenChangeCount: 0, authExpired: true), TrayVisualState.attention);
      expect(DesktopTrayService.resolveState(isSyncing: false, unseenChangeCount: 0, conflictedCount: 1), TrayVisualState.attention);
      expect(DesktopTrayService.resolveState(isSyncing: false, unseenChangeCount: 2), TrayVisualState.attention);
      expect(DesktopTrayService.resolveState(isSyncing: false, unseenChangeCount: 0), TrayVisualState.idle);

      expect(
        DesktopTrayService.formatTooltip(
          isSyncing: false,
          unseenChangeCount: 0,
          nextUpSummary: 'Electronic Design Automation · 10:30',
        ),
        'QuizRadar · Electronic Design Automation · 10:30',
      );
      expect(
        DesktopTrayService.formatTooltip(isSyncing: false, unseenChangeCount: 0),
        'QuizRadar',
      );
    });
  });

  group('AndroidWidgetService ScheduleResolver exceptions (UC-10.5)', () {
    test('honors cancelled ScheduleException instances and shows Clear sky when empty', () {
      final now = DateTime(2027, 4, 5, 8, 0); // Monday -> dayIndex 1
      const state = AppState(
        moodleConnected: true,
        courses: [Course(id: 'CSE241', name: 'Electronic Design Automation')],
        slots: [
          ScheduleSlot(id: 'sl1', courseId: 'CSE241', dayIndex: 1, startTime: '09:00', endTime: '10:30', room: 'Hall A'),
        ],
        scheduleExceptions: [
          ScheduleException(
            id: 'ex1',
            slotId: 'sl1',
            dateIso: '2027-04-05',
            kind: ScheduleExceptionKind.cancelled,
            reason: 'Holiday',
          ),
        ],
      );

      final payload = AndroidWidgetService.buildWidgetPayload(state, now, maxAssessments: 3);
      expect(payload['state'], 'empty_day');
      expect(payload['emptyMessage'], 'Clear sky — nothing upcoming');
    });

    test('sync skips MethodChannel invoke when input slice is unchanged', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.quizradar.app/widget_test_dedupe');
      var invokeCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        invokeCount++;
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final service = AndroidWidgetService(channel: channel, supportedOverride: true);
      final now = DateTime(2027, 4, 5, 8, 0);
      const base = AppState(
        moodleConnected: true,
        courses: [Course(id: 'CSE241', name: 'Electronic Design Automation')],
      );
      await service.sync(base, now: now);
      expect(invokeCount, 1);

      // Unrelated state mutation (themeMode) within same minute must short-circuit
      await service.sync(base.copyWith(themeMode: AppThemeMode.solarDawn), now: now);
      expect(invokeCount, 1);

      // Adding an assessment triggers a single update
      await service.sync(
        base.copyWith(
          assessments: const [
            Assessment(
              id: 'a1', courseId: 'CSE241', title: 'Quiz 1',
              type: AssessmentType.classQuiz, source: AssessmentSource.manual,
              dateIso: '2027-04-06',
            ),
          ],
        ),
        now: now,
      );
      expect(invokeCount, 2);
    });
  });

  group('DesktopIntake magic-byte & size validation (UC-07.6)', () {
    test('accepts valid PNG magic bytes and rejects unsupported types', () async {
      final tmpDir = await Directory.systemTemp.createTemp('qr_intake_test_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final pngFile = File('${tmpDir.path}/schedule.png');
      await pngFile.writeAsBytes(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00]));
      final ok = await DesktopIntake.readValidatedImageFile('"${pngFile.path}"');
      expect(ok.mimeType, 'image/png');
      expect(ok.fileName, 'schedule.png');

      final spoofedPng = File('${tmpDir.path}/fake.png');
      await spoofedPng.writeAsString('plain text pretending to be png');
      await expectLater(
        () => DesktopIntake.readValidatedImageFile(spoofedPng.path),
        throwsA(isA<ArgumentError>()),
      );

      final txtFile = File('${tmpDir.path}/notes.txt');
      await txtFile.writeAsString('not an image');
      await expectLater(
        () => DesktopIntake.readValidatedImageFile(txtFile.path),
        throwsA(isA<ArgumentError>()),
      );

      expect(DesktopIntake.isIcsPath('/tmp/calendar.ics'), isTrue);
      expect(DesktopIntake.isIcsPath('/tmp/photo.png'), isFalse);
    });
  });

  group('CommandPaletteEntries (UC-10.4)', () {
    test('exposes full action list and disables write actions on archived semesters', () {
      const archivedState = AppState(
        semesters: [
          Semester(id: 'sem_old', name: 'Fall 2026', isActive: false, isArchived: true, createdAtIso: '2026-09-01T00:00:00Z'),
          Semester(id: 'sem_cur', name: 'Spring 2027', isActive: true, createdAtIso: '2027-02-01T00:00:00Z'),
        ],
        viewingSemesterId: 'sem_old',
        isViewingArchived: true,
        courses: [Course(id: 'CSE241', name: 'Electronic Design Automation')],
      );

      final entries = CommandPaletteEntries.build(
        appState: archivedState,
        onJumpTab: (_) {},
        onSelectAssessment: (_) {},
        onSelectCourse: (_) {},
        onSync: () {},
        onImportTimetable: () {},
        onSetTheme: (_) {},
        onAddAssessment: () {},
        onAddCourse: () {},
        onJumpToday: () {},
        onSwitchSemester: (_) {},
      );

      final addAssessment = entries.firstWhere((e) => e.title == 'Add assessment');
      expect(addAssessment.disabled, isTrue);
      expect(addAssessment.subtitle, contains('Switch to an active semester'));
      expect(entries.any((e) => e.title == 'Switch semester: Spring 2027'), isTrue);
      expect(entries.any((e) => e.title == 'Jump to Today'), isTrue);
    });
  });

  group('AppUpdater security allowlist & pre-release toggle (UC-11.5 & UC-11.6)', () {
    test('rejects untrusted download hosts and skips pre-releases unless opted in', () async {
      expect(
        () => AppUpdater.validateReleaseDownloadHost('https://evil.example.com/QuizRadar.zip'),
        throwsArgumentError,
      );
      expect(
        () => AppUpdater.validateReleaseDownloadHost(
          'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.0.0/QuizRadar-Windows-x64.zip',
        ),
        returnsNormally,
      );

      const sha = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      final manifest = jsonEncode({
        'version': '7.1.0-beta.1',
        'prerelease': true,
        'notes': 'Beta build',
        'platforms': {
          'linux-x86_64': {'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0-beta.1/app.appimage', 'sha256': sha},
          'windows-x86_64': {'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0-beta.1/win.zip', 'sha256': sha},
          'android-arm64': {'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0-beta.1/app.apk', 'sha256': sha},
          'macos-arm64': {'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0-beta.1/app.dmg', 'sha256': sha},
        },
      });
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) async => ResponseBody.fromString(manifest, 200));
      final updater = AppUpdater(dio: dio);

      expect(AppUpdater.isNewerVersion('7.1.0-beta.10', '7.1.0-beta.2'), isTrue);
      expect(AppUpdater.isNewerVersion('7.1.0-beta.2', '7.1.0-beta.10'), isFalse);

      final skipped = await updater.checkForUpdate('7.0.0', includePreReleases: false);
      expect(skipped, isNull);
      final included = await updater.checkForUpdate('7.0.0', includePreReleases: true);
      expect(included?.version, '7.1.0-beta.1');
      expect(included?.isPreRelease, isTrue);
    });

    test('downloadVerified verifies SHA-256 in isolate and deletes file on mismatch', () async {
      final tmpDir = await Directory.systemTemp.createTemp('qr_updater_iso_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final payloadBytes = Uint8List.fromList(utf8.encode('quizradar installer binary payload'));
      final validSha = sha256.convert(payloadBytes).toString().toLowerCase();
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter(
          (_) async => ResponseBody.fromBytes(payloadBytes, 200),
        );
      final updater = AppUpdater(dio: dio, downloadDirectory: tmpDir);

      final good = await updater.downloadVerified(
        ReleaseInfo(
          version: '7.2.0',
          notes: 'Release',
          downloadUrl: 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.2.0/app.zip',
          sha256Hex: validSha,
        ),
      );
      expect(await good.exists(), isTrue);

      await expectLater(
        () => updater.downloadVerified(
          const ReleaseInfo(
            version: '7.2.1',
            notes: 'Corrupted',
            downloadUrl: 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.2.1/app.zip',
            sha256Hex: '0000000000000000000000000000000000000000000000000000000000000000',
          ),
        ),
        throwsA(isA<UpdateException>().having((e) => e.code, 'code', UpdateErrorCode.integrity)),
      );
      expect(await File('${tmpDir.path}/quizradar_7.2.1.zip').exists(), isFalse);
    });
  });

  group('SettingsSyncDiagnosticsCard widget (UC-10.2)', () {
    testWidgets('renders per-source health rows and expandable redacted run log', (tester) async {
      final store = InMemoryStore();
      await store.recordSyncRun(SyncRun(
        id: 'r1',
        source: 'moodle',
        status: SyncRunStatus.succeeded,
        startedAtIso: '2027-04-01T10:00:00Z',
        finishedAtIso: '2027-04-01T10:00:02Z',
        itemsFetched: 14,
      ));
      await store.setConfig('moodle_url', 'https://lms.uni.edu');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(_NoopSecrets()),
          ],
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SettingsSyncDiagnosticsCard(onStatus: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sync diagnostics'), findsOneWidget);
      expect(find.text('Moodle'), findsOneWidget);
      expect(find.text('Gmail'), findsOneWidget);
      expect(find.text('Calendar feeds (.ics)'), findsOneWidget);

      await tester.tap(find.textContaining('Recent sync runs'));
      await tester.pumpAndSettle();
      expect(find.text('14 items · Healthy'), findsOneWidget);
    });
  });
}
