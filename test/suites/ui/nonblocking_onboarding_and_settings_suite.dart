import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/settings/settings_moodle_card.dart';
import 'package:quizradar/ui/settings/settings_screen.dart';
import 'package:quizradar/ui/settings/settings_status_banner.dart';
import 'package:quizradar/ui/settings/settings_sync_diagnostics_card.dart';
import 'package:quizradar/ui/shared/busy_label.dart';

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
  @override Future<void> clearGmailTokens() async { _m.remove('g'); _m.remove('gr'); }
  @override Future<String?> readGeminiApiKey() async => _m['k'];
  @override Future<void> writeGeminiApiKey(String k) async => _m['k'] = k;
  @override Future<void> clearGeminiApiKey() async => _m.remove('k');
  @override Future<void> clearAll() async => _m.clear();
}

class _NoopNotifications extends NotificationService {
  @override
  Future<int> syncExamReminders(
    List<Assessment> assessments, {
    required bool enabled,
    DateTime? nowLocal,
    QuietHoursConfig config = const QuietHoursConfig(),
    List<Course> courses = const [],
  }) async => 0;

  @override
  Future<bool> notifyNewChanges(
    List<ChangeEvent> changes, {
    required bool enabled,
    QuietHoursConfig quietHours = const QuietHoursConfig(),
    List<Course> courses = const [],
    DateTime? nowLocal,
  }) async => false;
}

class _DelayedAdapter implements HttpClientAdapter {
  _DelayedAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions o) handler;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object v) => ResponseBody.fromString(
  jsonEncode(v),
  200,
  headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
);

MoodleClient _gatedMoodleClient(Completer<void> syncGate) {
  final dio = Dio()
    ..httpClientAdapter = _DelayedAdapter((opts) async {
      if (opts.path.endsWith('/login/token.php')) {
        return _json({'token': 'tok_live_1'});
      }
      final fn = (opts.data as Map<String, dynamic>)['wsfunction'] as String;
      switch (fn) {
        case 'core_webservice_get_site_info':
          return _json({
            'sitename': 'Engineering LMS', 'userid': 42, 'fullname': 'Student',
            'username': 'stu', 'siteurl': 'https://lms.uni.edu',
          });
        case 'core_enrol_get_users_courses':
          await syncGate.future;
          return _json([
            {'id': 10, 'shortname': 'CSE241', 'fullname': 'Electronic Design Automation'},
          ]);
        case 'mod_assign_get_assignments':
          return _json({'courses': []});
        case 'mod_quiz_get_quizzes_by_courses':
          return _json({'quizzes': []});
        case 'mod_forum_get_forums_by_courses':
          return _json([]);
        case 'gradereport_user_get_grade_items':
          return _json({'usergrades': []});
        default:
          return _json({});
      }
    });
  return MoodleClient(dio: dio);
}

Future<void> _loadRealFonts() async {
  Future<void> loadFont(String family, String path) async {
    final bytes = File(path).readAsBytesSync();
    final loader = FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await loadFont('PlusJakartaSans', 'assets/fonts/PlusJakartaSans-Variable.ttf');
  await loadFont('JetBrainsMono', 'assets/fonts/JetBrainsMono-Variable.ttf');
  final home = Platform.environment['HOME'] ?? '';
  final mat = File('$home/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (mat.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(mat.readAsBytesSync().buffer)));
    await loader.load();
  }
}

Future<void> _capturePng(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Directory('build/review_screenshots/nonblocking');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    File('${dir.path}/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('UC-01.1: Onboarding Moodle connect never blocks Continue or Open Radar & shows live sync feedback', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    final syncGate = Completer<void>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
          moodleClientProvider.overrideWithValue(_gatedMoodleClient(syncGate)),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 820), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Step 1 -> Step 2
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Expand Moodle form and sign in while background sync stays pending
    await tester.tap(find.text('Connect Moodle'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Moodle URL'), 'https://lms.uni.edu');
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'stu');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await tester.tap(find.text('Sign in to Moodle'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    // Auth finished -> tile shows live syncing spinner while Continue stays enabled!
    expect(find.text('Moodle connected'), findsOneWidget);
    expect(find.text('Syncing courses and deadlines in the background…'), findsOneWidget);
    expect(find.byType(ObservatorySpinner), findsWidgets);

    // Timetable tile is NOT falsely marked imported when 0 weekly slots exist
    expect(find.text('Import timetable screenshot'), findsOneWidget);

    // Continue MUST be immediately tappable while Moodle sync is still running
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 200));

    // Step 3 shows calm background sync note & Open Radar is immediately enabled
    expect(find.textContaining('Syncing in the background'), findsOneWidget);
    await tester.tap(find.text('Open Radar'));
    await tester.pump(const Duration(milliseconds: 250));

    // Shell shows non-blocking 2px hairline + cohesive Radar syncing state while empty & syncing
    expect(find.byType(ObservatorySyncHairline), findsOneWidget);
    expect(find.text('Syncing Moodle…'), findsWidgets);
    expect(find.text('Courses and deadlines will appear here as soon as sync finishes.'), findsOneWidget);
    expect(find.text('Clear sky — no upcoming exams or deadlines.'), findsNothing);

    // Complete background sync -> courses appear live & syncing copy clears
    syncGate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(ObservatorySyncHairline), findsNothing);
    expect(find.text('Courses and deadlines will appear here as soon as sync finishes.'), findsNothing);
    expect((await store.loadCourses()).any((c) => c.name == 'Electronic Design Automation'), isTrue);
  });

  testWidgets('UC-01.1: Onboarding timetable tile tracks weekly slots, not Moodle courses', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.saveCourse(const Course(id: 'CS312', name: 'Database Systems', moodleId: 10));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 820), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // 1 course exists, 0 slots -> must NOT claim timetable is imported
    expect(find.text('Import timetable screenshot'), findsOneWidget);
    expect(find.textContaining('Timetable imported'), findsNothing);
  });

  testWidgets('UC-10.2: Mobile Settings subpages rebuild reactively and render inline status banners', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('onboarding_done', '1');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
        ],
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
          home: const MediaQuery(
            data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
            child: Scaffold(body: SettingsScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Open AI & Updates subpage and verify Include pre-releases switch updates reactively!
    await tester.tap(find.text('Timetable AI & App Updates'));
    await tester.pumpAndSettle();

    final swFinder = find.byType(SwitchListTile);
    await tester.ensureVisible(swFinder);
    expect(tester.widget<SwitchListTile>(swFinder).value, isFalse);
    await tester.tap(swFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(swFinder).value, isTrue);

    // 2. Navigate back and open Connected Sources -> trigger invalid ICS URL -> banner visible in subpage!
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connected Sources'));
    await tester.pumpAndSettle();

    final listScrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final feedField = find.widgetWithText(TextField, 'Feed URL');
    await tester.scrollUntilVisible(feedField, 250, scrollable: listScrollable);
    await tester.enterText(feedField, 'http://insecure.uni.edu/cal.ics');
    final addBtn = find.widgetWithText(FilledButton, 'Add');
    await tester.scrollUntilVisible(addBtn, 150, scrollable: listScrollable);
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    // Pinned SettingsStatusBanner is immediately visible without scrolling back up!
    expect(find.byType(SettingsStatusBanner), findsOneWidget);
    expect(find.textContaining('Could not add calendar feed:'), findsOneWidget);
    expect(find.textContaining('https:// or webcal://'), findsOneWidget);

    await tester.tap(find.byTooltip('Dismiss message'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsStatusBanner), findsNothing);
  });

  testWidgets('UC-05.1: SettingsMoodleCard reports honest background-sync status immediately after auth', (tester) async {
    final store = InMemoryStore();
    addTearDown(store.close);
    final syncGate = Completer<void>();
    String? latestStatus;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          notificationServiceProvider.overrideWithValue(_NoopNotifications()),
          moodleClientProvider.overrideWithValue(_gatedMoodleClient(syncGate)),
        ],
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(600, 800), disableAnimations: true),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SettingsMoodleCard(onStatus: (s) => latestStatus = s),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Moodle URL'), 'https://lms.uni.edu');
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'stu');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await tester.tap(find.text('Connect Moodle'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(latestStatus, 'Connected to Engineering LMS.');
    expect(find.byType(BusyLabel), findsOneWidget);
    expect(find.text('Syncing…'), findsOneWidget);
    expect(find.text('Fetching courses and deadlines…'), findsOneWidget);

    syncGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Sync now'), findsOneWidget);
  });

  testWidgets('UC-01.1: Onboarding Step 2 shows synced counts on partialSuccess with data, and warning only on failure or empty partial', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Future<void> pumpStep2({
      required SyncRunStatus moodleStatus,
      required bool withData,
      SyncRunStatus? gmailStatus,
    }) async {
      final store = InMemoryStore();
      addTearDown(store.close);
      await store.setConfig('moodle_url', 'https://e-learning.msa.edu.eg');
      if (withData) {
        await store.saveCourse(const Course(id: 'CSE452', name: 'Software Engineering', moodleId: 1743));
        await store.upsertAssessments([
          const Assessment(
            id: 'moodle_assign_1',
            courseId: 'CSE452',
            title: 'Sprint 1 Submission',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
          ),
        ]);
      }
      await store.recordSyncRun(SyncRun(
        id: 'run_moodle_1',
        source: 'moodle',
        status: moodleStatus,
        startedAtIso: '2026-12-27T16:12:00Z',
        finishedAtIso: '2026-12-27T16:12:07Z',
        itemsFetched: withData ? 1 : 0,
        errorMessage: moodleStatus == SyncRunStatus.partialSuccess
            ? 'Moodle returned a server gradebook error for Software Engineering; its assignments and announcements still synced.'
            : 'Request timed out after 60 seconds',
      ));
      if (gmailStatus != null) {
        await store.setConfig('gmail_email', 'student@uni.edu');
        await store.recordSyncRun(SyncRun(
          id: 'run_gmail_1',
          source: 'gmail',
          status: gmailStatus,
          startedAtIso: '2026-12-27T16:12:00Z',
          finishedAtIso: '2026-12-27T16:12:02Z',
          itemsFetched: 2,
          errorMessage: 'Skipped 1 unreadable message.',
        ));
      }
      final secrets = _MemSecrets();
      await secrets.writeMoodleToken('tok-test');
      if (gmailStatus != null) {
        await secrets.writeGmailAccessToken('gmail-tok');
      }

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(secrets),
            notificationServiceProvider.overrideWithValue(_NoopNotifications()),
          ],
          child: const MediaQuery(
            data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
            child: QuizRadarApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }

    // 1. partialSuccess WITH synced courses/assessments -> green check + counts + calm note pointer
    await pumpStep2(
      moodleStatus: SyncRunStatus.partialSuccess,
      withData: true,
      gmailStatus: SyncRunStatus.partialSuccess,
    );
    expect(find.text('Moodle connected'), findsOneWidget);
    expect(find.text('Synced 1 course, 1 assessment. Minor server note in Settings.'), findsOneWidget);
    expect(find.text('Connected, but sync hit an issue — retry in Settings.'), findsNothing);
    expect(find.text('Gmail connected'), findsOneWidget);
    expect(find.text('Gmail synced with a minor note — details in Settings.'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);

    // 2. partialSuccess WITH 0 courses & 0 assessments -> warning icon + retry hint
    await pumpStep2(moodleStatus: SyncRunStatus.partialSuccess, withData: false);
    expect(find.text('Connected, but sync hit an issue — retry in Settings.'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    // 3. failedTransient even WITH cached data -> warning icon + retry hint
    await pumpStep2(moodleStatus: SyncRunStatus.failedTransient, withData: true);
    expect(find.text('Connected, but sync hit an issue — retry in Settings.'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('UC-10.2: SettingsSyncDiagnosticsCard styles partialSuccess notes in warning color instead of critical red', (tester) async {
    final store = InMemoryStore();
    addTearDown(store.close);
    await store.setConfig('moodle_url', 'https://e-learning.msa.edu.eg');
    const noteMsg = 'Moodle returned a server gradebook error for Software Engineering; its assignments and announcements still synced.';
    const failMsg = 'Request timed out after 60 seconds';
    await store.recordSyncRun(SyncRun(
      id: 'run_partial',
      source: 'moodle',
      status: SyncRunStatus.partialSuccess,
      startedAtIso: '2026-12-27T16:12:00Z',
      finishedAtIso: '2026-12-27T16:12:07Z',
      itemsFetched: 132,
      errorMessage: noteMsg,
    ));
    await store.recordSyncRun(SyncRun(
      id: 'run_failed',
      source: 'gmail',
      status: SyncRunStatus.failedTransient,
      startedAtIso: '2026-12-27T16:10:00Z',
      finishedAtIso: '2026-12-27T16:11:00Z',
      itemsFetched: 0,
      errorMessage: failMsg,
    ));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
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

    await tester.tap(find.textContaining('Recent sync runs'));
    await tester.pumpAndSettle();

    final noteText = tester.widget<Text>(find.text(noteMsg));
    final failText = tester.widget<Text>(find.text(failMsg));
    final obs = buildObservatoryTheme(AppThemeMode.obsidianNight).extension<ObservatoryColors>()!;
    expect(noteText.style?.color, obs.high);
    expect(failText.style?.color, obs.critical);
  });

  testWidgets(
    'Capture real-font review screenshots for non-blocking onboarding & mobile settings subpage',
    skip: Platform.environment['CAPTURE_NONBLOCKING_SCREENSHOTS'] != '1',
    (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _loadRealFonts();

      // 1. Mobile Dawn: Onboarding Step 2 syncing + Radar first-sync reassurance
      {
        const size = Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = InMemoryStore();
        await store.setConfig('theme_mode', AppThemeMode.solarDawn.name);
        final syncGate = Completer<void>();
        final key = GlobalKey();

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(_MemSecrets()),
                notificationServiceProvider.overrideWithValue(_NoopNotifications()),
                moodleClientProvider.overrideWithValue(_gatedMoodleClient(syncGate)),
              ],
              child: const MediaQuery(
                data: MediaQueryData(size: size, disableAnimations: true),
                child: QuizRadarApp(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect Moodle'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Moodle URL'), 'https://lms.uni.edu');
        await tester.enterText(find.widgetWithText(TextField, 'Username'), 'stu');
        await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
        await tester.tap(find.text('Sign in to Moodle'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        await _capturePng(tester, key, 'onboarding_step2_syncing_mobile_dawn.png');

        await tester.tap(find.text('Continue'));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.tap(find.text('Open Radar'));
        await tester.pump(const Duration(milliseconds: 250));
        await _capturePng(tester, key, 'radar_first_sync_reassurance_mobile_dawn.png');

        syncGate.complete();
        await tester.pumpAndSettle();
        await store.close();
      }

      // 2. Desktop Night: Onboarding Step 2 syncing
      {
        const size = Size(1366, 840);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = InMemoryStore();
        await store.setConfig('theme_mode', AppThemeMode.obsidianNight.name);
        final syncGate = Completer<void>();
        final key = GlobalKey();

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(_MemSecrets()),
                notificationServiceProvider.overrideWithValue(_NoopNotifications()),
                moodleClientProvider.overrideWithValue(_gatedMoodleClient(syncGate)),
              ],
              child: const MediaQuery(
                data: MediaQueryData(size: size, disableAnimations: true),
                child: QuizRadarApp(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect Moodle'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Moodle URL'), 'https://lms.uni.edu');
        await tester.enterText(find.widgetWithText(TextField, 'Username'), 'stu');
        await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
        await tester.tap(find.text('Sign in to Moodle'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        await _capturePng(tester, key, 'onboarding_step2_syncing_desktop_night.png');

        syncGate.complete();
        await tester.pumpAndSettle();
        await store.close();
      }

      // 3. Mobile Night: Settings Connected Sources subpage with live inline status banner + sync hairline
      {
        const size = Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = InMemoryStore();
        await store.setConfig('onboarding_done', '1');
        final syncGate = Completer<void>();
        final key = GlobalKey();

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(_MemSecrets()),
                notificationServiceProvider.overrideWithValue(_NoopNotifications()),
                moodleClientProvider.overrideWithValue(_gatedMoodleClient(syncGate)),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
                home: const MediaQuery(
                  data: MediaQueryData(size: size, disableAnimations: true),
                  child: Scaffold(body: SettingsScreen()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connected Sources'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Moodle URL'), 'https://lms.uni.edu');
        await tester.enterText(find.widgetWithText(TextField, 'Username'), 'stu');
        await tester.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
        await tester.tap(find.text('Connect Moodle'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        await _capturePng(tester, key, 'mobile_settings_subpage_banner_night.png');

        syncGate.complete();
        await tester.pumpAndSettle();
        await store.close();
      }

      tester.view.resetPhysicalSize();
      expect(Directory('build/review_screenshots/nonblocking').listSync().length, greaterThanOrEqualTo(4));
    },
  );

  testWidgets(
    'Capture real-font review screenshots for onboarding partialSuccess synced tile',
    skip: Platform.environment['CAPTURE_NONBLOCKING_SCREENSHOTS'] != '1',
    (tester) async {
      await _loadRealFonts();
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final (mode, tag) in [
        (AppThemeMode.obsidianNight, 'night'),
        (AppThemeMode.solarDawn, 'dawn'),
      ]) {
        const size = Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = InMemoryStore();
        await store.setConfig('theme_mode', mode.name);
        await store.setConfig('moodle_url', 'https://e-learning.msa.edu.eg');
        for (var i = 1; i <= 6; i++) {
          await store.saveCourse(Course(id: 'CSE40$i', name: 'Course $i', moodleId: 1700 + i));
        }
        await store.upsertAssessments([
          for (var i = 1; i <= 132; i++)
            Assessment(
              id: 'moodle_assign_$i',
              courseId: 'CSE401',
              title: 'Assignment $i',
              type: AssessmentType.assignment,
              source: AssessmentSource.moodle,
            ),
        ]);
        await store.recordSyncRun(SyncRun(
          id: 'run_partial_$tag',
          source: 'moodle',
          status: SyncRunStatus.partialSuccess,
          startedAtIso: '2026-12-27T16:12:00Z',
          finishedAtIso: '2026-12-27T16:12:07Z',
          itemsFetched: 132,
          errorMessage: 'Moodle returned a server gradebook error for Software Engineering; its assignments and announcements still synced.',
        ));
        final secrets = _MemSecrets();
        await secrets.writeMoodleToken('tok-test');
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              key: UniqueKey(),
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(secrets),
                notificationServiceProvider.overrideWithValue(_NoopNotifications()),
              ],
              child: const MediaQuery(
                data: MediaQueryData(size: size, disableAnimations: true),
                child: QuizRadarApp(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await _capturePng(tester, key, 'onboarding_step2_partial_synced_mobile_$tag.png');
        await store.close();
      }
    },
  );
}
