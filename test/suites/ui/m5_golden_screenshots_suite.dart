import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/quiet_hours_config.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/settings/settings_backup_sheet.dart';
import 'package:quizradar/ui/settings/settings_notifications_card.dart';
import 'package:quizradar/ui/settings/settings_sync_diagnostics_card.dart';
import 'package:quizradar/ui/shell/app_shell.dart';
import 'package:quizradar/ui/shell/command_palette.dart';

class _NoopSecrets extends SecureSecretStore {
  @override Future<String?> readMoodleToken() async => 'fake-token';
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

Future<void> _loadRealFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = File(path).readAsBytesSync();
    final loader = FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('PlusJakartaSans', 'assets/fonts/PlusJakartaSans-Variable.ttf');
  await load('JetBrainsMono', 'assets/fonts/JetBrainsMono-Variable.ttf');

  final envRoot = Platform.environment['FLUTTER_ROOT'];
  final home = Platform.environment['HOME'] ?? '';
  final paths = [
    if (envRoot != null && envRoot.isNotEmpty) '$envRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    if (home.isNotEmpty) '$home/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  final matFile = paths.map(File.new).firstWhere((f) => f.existsSync());
  final matBytes = matFile.readAsBytesSync();
  final matLoader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(matBytes.buffer)));
  await matLoader.load();
}

Future<InMemoryStore> _seedStore(AppThemeMode mode) async {
  final store = InMemoryStore();
  await store.setConfig('theme_mode', mode.name);
  await store.setConfig('onboarding_done', '1');
  await store.setConfig('moodle_url', 'https://lms.uni.edu');
  await store.setConfig('moodle_site_name', 'Engineering LMS');
  await store.saveSemester(const Semester(
    id: kDefaultSemesterId,
    name: 'Spring 2027',
    isActive: true,
    createdAtIso: '2027-01-15T00:00:00Z',
  ));
  await store.saveCourses(const [
    Course(id: 'CSE241', name: 'Electronic Design Automation', colorHex: '#2563EB'),
    Course(id: 'CSE252', name: 'Embedded Systems Design', colorHex: '#059669'),
  ]);
  await store.recordSyncRun(SyncRun(
    id: 'run1',
    source: 'moodle',
    status: SyncRunStatus.succeeded,
    startedAtIso: '2027-04-01T08:00:00Z',
    finishedAtIso: '2027-04-01T08:00:02Z',
    itemsFetched: 18,
  ));
  await store.recordSyncRun(SyncRun(
    id: 'run2',
    source: 'gmail',
    status: SyncRunStatus.partialSuccess,
    startedAtIso: '2027-04-01T08:00:02Z',
    finishedAtIso: '2027-04-01T08:00:04Z',
    itemsFetched: 3,
    errorMessage: '1 thread skipped due to timeout',
  ));
  return store;
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String fileName) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    final dir = Directory('build/review_screenshots/m5');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('${dir.path}/$fileName').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  final runScreenshots = Platform.environment['CAPTURE_M5_SCREENSHOTS'] == '1';

  testWidgets('capture M5 real-font screenshots across Desktop & Mobile in Dawn & Night', (tester) async {
    await _loadRealFonts();
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final mode in [AppThemeMode.solarDawn, AppThemeMode.obsidianNight]) {
      final tag = mode == AppThemeMode.solarDawn ? 'dawn' : 'night';
      final store = await _seedStore(mode);

      // 1. Desktop Settings Alerts + Diagnostics (1280x840)
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1.0;
      final key1 = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(_NoopSecrets()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildObservatoryTheme(mode),
            home: RepaintBoundary(
              key: key1,
              child: Scaffold(
                body: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        SettingsNotificationsCard(onStatus: (_) {}, permissionDeniedOverride: true),
                        const SizedBox(height: 16),
                        SettingsSyncDiagnosticsCard(onStatus: (_) {}),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _capture(tester, key1, 'm5_settings_desktop_$tag.png');

      // 2. Mobile Settings Alerts + Diagnostics (390x844)
      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _capture(tester, key1, 'm5_settings_mobile_$tag.png');

      // 3. Desktop Export Backup Sheet (1280x840) — RepaintBoundary wraps MaterialApp so Dialog renders inside capture
      tester.view.physicalSize = const Size(1280, 840);
      final key2 = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(_NoopSecrets()),
          ],
          child: RepaintBoundary(
            key: key2,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildObservatoryTheme(mode),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () => showExportBackupSheet(ctx, onStatus: (_) {}),
                      child: const Text('Open export'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Open export'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await _capture(tester, key2, 'm5_export_backup_$tag.png');

      // 4. Desktop Command Palette (Night + Dawn)
      final key3 = GlobalKey();
      const sampleState = AppState(
        semesters: [
          Semester(id: 'sem1', name: 'Spring 2027', isActive: true, createdAtIso: '2027-01-01T00:00:00Z'),
          Semester(id: 'sem0', name: 'Fall 2026', isActive: false, isArchived: true, createdAtIso: '2026-09-01T00:00:00Z'),
        ],
        viewingSemesterId: 'sem1',
        courses: [
          Course(id: 'CSE241', name: 'Electronic Design Automation', colorHex: '#2563EB'),
          Course(id: 'CSE252', name: 'Embedded Systems Design', colorHex: '#059669'),
        ],
        slots: [
          ScheduleSlot(id: 'sl1', courseId: 'CSE241', dayIndex: 1, startTime: '09:00', endTime: '10:30', room: 'Hall C'),
        ],
        quietHours: QuietHoursConfig(),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key3,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildObservatoryTheme(mode),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => showCommandPalette(
                      ctx,
                      appState: sampleState,
                      onJumpTab: (AppTab _) {},
                      onSelectAssessment: (_) {},
                      onSelectCourse: (_) {},
                      onSync: () {},
                      onImportTimetable: () {},
                      onSetTheme: (_) {},
                      onAddAssessment: () {},
                      onAddCourse: () {},
                      onJumpToday: () {},
                      onSwitchSemester: (_) {},
                    ),
                    child: const Text('Open palette'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Open palette'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await _capture(tester, key3, 'm5_palette_$tag.png');
    }
  }, skip: !runScreenshots);
}
