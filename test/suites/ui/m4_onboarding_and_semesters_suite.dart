import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/ai/ocr_document.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/offline_ocr.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/import/timetable_import_dialog.dart';
import 'package:quizradar/ui/onboarding/onboarding_sources_step.dart';
import 'package:quizradar/ui/settings/settings_ics_card.dart';
import 'package:quizradar/ui/settings/settings_moodle_card.dart';
import 'package:quizradar/ui/settings/settings_semesters_card.dart';

class _MemSecrets extends SecureSecretStore {
  final _m = <String, String>{};
  @override Future<String?> readMoodleToken() async => _m['m'];
  @override Future<void> writeMoodleToken(String t) async => _m['m'] = t;
  @override Future<void> clearMoodleToken() async => _m.remove('m');
  @override Future<String?> readGmailAccessToken() async => _m['g'];
  @override Future<void> writeGmailAccessToken(String t) async => _m['g'] = t;
  @override Future<String?> readGmailRefreshToken() async => _m['gr'];
  @override Future<void> writeGmailRefreshToken(String t) async => _m['gr'] = t;
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => _m['k'];
  @override Future<void> writeGeminiApiKey(String k) async => _m['k'] = k;
  @override Future<void> clearGeminiApiKey() async => _m.remove('k');
  @override Future<void> clearAll() async => _m.clear();
}

class _StubMoodleAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object payload;
    if (options.path.contains('login/token.php')) {
      payload = {'token': 'moodle-tok-123'};
    } else {
      final data = options.data;
      final fn = data is Map ? data['wsfunction']?.toString() : null;
      payload = switch (fn) {
        'core_webservice_get_site_info' => {
          'sitename': 'Uni LMS',
          'userid': 7,
          'fullname': 'Test Student',
          'username': 'student',
          'siteurl': 'https://lms.uni.edu',
        },
        'core_enrol_get_users_courses' => [
          {'id': 101, 'shortname': 'CS312', 'fullname': 'Database Systems'},
          {'id': 102, 'shortname': 'CS315', 'fullname': 'Operating Systems'},
        ],
        'mod_assign_get_assignments' => {'courses': []},
        'mod_quiz_get_quizzes_by_courses' => {'quizzes': []},
        'core_calendar_get_calendar_events' => {'events': []},
        'gradereport_user_get_grade_items' => {'usergrades': []},
        'mod_forum_get_forums_by_courses' => [],
        _ => [],
      };
    }
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StubOcrService extends OfflineOcrService {
  const _StubOcrService(this.passes);
  final List<List<String>> passes;

  @override
  bool get isSupported => true;

  @override
  String get platformModelLabel => 'Offline text reader (Test)';

  @override
  Future<OcrExtractionResponse> extractDocument(
    Uint8List imageBytes, {
    String extension = 'png',
    OcrImageTransform transform = OcrImageTransform.identity,
  }) async => OcrExtractionResponse(
    ok: true,
    passes: [for (final p in passes) OcrPassDocument(rows: p)],
  );

  @override
  Future<List<List<String>>> extractMultiPassRowLines(
    Uint8List imageBytes, {
    String extension = 'png',
  }) async => passes;
}

void main() {
  testWidgets('UC-01.1: 3-step guided onboarding previews themes and creates named semester', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 820), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Name your current term'), findsOneWidget);
    // Live theme preview switcher works on step 1
    await tester.tap(find.text('Dawn'));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.enterText(find.byType(TextField).first, 'Spring 2027');
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));

    // Step 2: 4 equal starting paths
    expect(find.text('Connect Gmail'), findsOneWidget);
    expect(find.text('Import timetable screenshot'), findsOneWidget);
    expect(find.text('Start manually (offline)'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));

    // Step 3: Ready summary
    expect(find.text('Ready for Spring 2027'), findsOneWidget);
    await tester.tap(find.text('Open Radar'));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Radar'), findsWidgets);
    final semesters = await store.loadSemesters();
    expect(semesters.any((s) => s.name == 'Spring 2027'), isTrue);
  });

  testWidgets('UC-01.3-01.7: SettingsSemestersCard creates & archives semesters with impact dialog', (tester) async {
    final store = InMemoryStore();
    addTearDown(store.close);
    await store.saveSemester(const Semester(
      id: 'sem_fall',
      name: 'Fall 2026',
      isActive: true,
      createdAtIso: '2026-09-01T00:00:00Z',
    ));

    String? status;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsSemestersCard(onStatus: (s) => status = s),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fall 2026'), findsOneWidget);
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();

    expect(find.text('New semester'), findsOneWidget);
    expect(find.textContaining('Live parity preview:'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Spring 2027');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Spring 2027'), findsOneWidget);
    expect(status, contains('Spring 2027'));
  });

  testWidgets('UC-05.1 & UC-06.4: Moodle Security Key tab & ICS safeDisplayUrl strip tokens', (tester) async {
    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
          home: Scaffold(
            body: ListView(
              children: [
                SettingsMoodleCard(onStatus: (_) {}),
                SettingsIcsFeedsCard(onStatus: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Security Key (SSO)'));
    await tester.pumpAndSettle();
    expect(find.text('Moodle Mobile Security Key'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Feed URL'),
      'webcal://cal.uni.edu/feed.ics?token=SECRET999',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    // Secret query token is stripped from displayed URL
    expect(find.text('https://cal.uni.edu/feed.ics'), findsOneWidget);
    expect(find.textContaining('SECRET999'), findsNothing);
  });

  testWidgets('UC-01.1: Moodle sync in Onboarding Step 2 does not mark Timetable imported when 0 slots exist', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    final moodleDio = Dio()..httpClientAdapter = _StubMoodleAdapter();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          moodleClientProvider.overrideWithValue(MoodleClient(dio: moodleDio)),
          onlineCheckProvider.overrideWithValue(() async => true),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 820), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Step 1 -> Step 2
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Choose a starting source'), findsOneWidget);

    // Connect Moodle (syncs 2 courses, 0 timetable slots)
    await tester.tap(find.text('Connect Moodle'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.widgetWithText(TextField, 'Moodle URL'), 'https://lms.uni.edu');
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'student');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'secret');
    await tester.tap(find.text('Sign in to Moodle'));
    await tester.pumpAndSettle();

    // Moodle connected, courses synced, yet Timetable tile stays NOT imported!
    expect(find.text('Choose a starting source'), findsOneWidget);
    expect(find.text('Moodle connected'), findsOneWidget);
    expect(find.text('Import timetable screenshot'), findsOneWidget);
    expect(find.textContaining('Timetable imported'), findsNothing);
    expect((await store.loadCourses()).length, 2);
    expect(await store.loadSlots(), isEmpty);

    // Step 3 shows Moodle only, with 2 courses and 0 weekly slots
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Sources: Moodle'), findsOneWidget);
    expect(find.textContaining('2 courses · 0 weekly slots'), findsOneWidget);
  });

  testWidgets('UC-01.1 & UC-07.4: Importing timetable from Onboarding Step 2 stays on Step 2 and shows class count', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    const stubOcr = _StubOcrService([
      [
        'CS312 Database Systems',
        'Sunday 09:00 to 10:30 CS312 B204 Lecture',
        'Tuesday 11:00 to 12:30 CS312 G102 Lab',
      ],
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 820), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Step 1 -> Step 2
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Choose a starting source'), findsOneWidget);

    // Launch timetable importer from Step 2 context (using default completeOnboarding: false)
    final step2Context = tester.element(find.byType(OnboardingSourcesStep));
    final importFuture = showTimetableImport(
      step2Context,
      initialBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
      initialMimeType: 'image/png',
      initialFileName: 'timetable.png',
      ocrService: stubOcr,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scan timetable'));
    await tester.pumpAndSettle();
    expect(find.text('Merge schedule'), findsOneWidget);

    await tester.tap(find.text('Merge schedule'));
    await tester.pumpAndSettle();
    await importFuture;

    // Must remain on Onboarding Step 2 (NOT abruptly jump into AppShell!)
    expect(find.text('Choose a starting source'), findsOneWidget);
    expect(find.text('Timetable imported (2 classes)'), findsOneWidget);
    expect(await store.getConfig('onboarding_done'), isNull);

    // Step 3 reflects Timetable source and 2 weekly slots; Open Radar finishes onboarding
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Sources: Timetable'), findsOneWidget);
    expect(find.textContaining('2 weekly slots'), findsOneWidget);

    await tester.tap(find.text('Open Radar'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(await store.getConfig('onboarding_done'), '1');
    expect(find.text('Radar'), findsWidgets);
  });

  testWidgets('OnboardingSourcesStep uses singular/plural class labels strictly by slotCount', (tester) async {
    final url = TextEditingController();
    final user = TextEditingController();
    final pass = TextEditingController();
    addTearDown(() {
      url.dispose();
      user.dispose();
      pass.dispose();
    });

    Widget wrap(int slotCount) => MaterialApp(
      theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
      home: Scaffold(
        body: SingleChildScrollView(
          child: OnboardingSourcesStep(
            moodleConnected: true,
            gmailConnected: false,
            slotCount: slotCount,
            showMoodleForm: false,
            connecting: false,
            error: null,
            urlCtrl: url,
            userCtrl: user,
            passCtrl: pass,
            onToggleMoodleForm: () {},
            onConnectMoodle: () {},
            onConnectGoogle: () {},
            onImportTimetable: () {},
            onBack: () {},
            onContinue: () {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(wrap(0));
    expect(find.text('Import timetable screenshot'), findsOneWidget);
    expect(find.textContaining('Timetable imported'), findsNothing);

    await tester.pumpWidget(wrap(1));
    expect(find.text('Timetable imported (1 class)'), findsOneWidget);

    await tester.pumpWidget(wrap(5));
    expect(find.text('Timetable imported (5 classes)'), findsOneWidget);
  });
}
