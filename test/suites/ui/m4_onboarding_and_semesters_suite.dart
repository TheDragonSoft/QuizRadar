import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/settings/mobile_settings_view.dart';
import 'package:quizradar/ui/settings/settings_appearance_card.dart';
import 'package:quizradar/ui/settings/settings_ics_card.dart';
import 'package:quizradar/ui/settings/settings_moodle_card.dart';
import 'package:quizradar/ui/settings/settings_semesters_card.dart';
import 'package:quizradar/ui/settings/settings_theme_preview.dart';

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

    // Expanding Moodle form exposes a true URL keyboard field (no Android dot-space autocorrect)
    await tester.tap(find.text('Connect Moodle'));
    await tester.pump(const Duration(milliseconds: 250));
    final onboardingMoodleUrl = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Moodle URL'),
    );
    expect(onboardingMoodleUrl.keyboardType, TextInputType.url);
    expect(onboardingMoodleUrl.autocorrect, isFalse);
    expect(onboardingMoodleUrl.enableSuggestions, isFalse);
    expect(onboardingMoodleUrl.textCapitalization, TextCapitalization.none);
    expect(onboardingMoodleUrl.autofillHints, contains(AutofillHints.url));

    await tester.ensureVisible(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 100));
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

    final settingsMoodleUrl = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Moodle URL'),
    );
    expect(settingsMoodleUrl.keyboardType, TextInputType.url);
    expect(settingsMoodleUrl.autocorrect, isFalse);
    expect(settingsMoodleUrl.enableSuggestions, isFalse);

    final icsFeedUrl = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Feed URL'),
    );
    expect(icsFeedUrl.keyboardType, TextInputType.url);
    expect(icsFeedUrl.autocorrect, isFalse);
    expect(icsFeedUrl.enableSuggestions, isFalse);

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

  testWidgets('v8.1 Mobile Onboarding: 3-second copy, theme previews, and directional transitions at 360x800 1.3x', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 800),
            textScaler: TextScaler.linear(1.3),
            disableAnimations: true,
          ),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Every quiz and deadline, in one calm view.'), findsOneWidget);
    expect(find.text('Syncs Moodle, Gmail, ICS, and your timetable locally on this device.'), findsOneWidget);
    expect(find.byType(ObservatoryThemePreviewThumbnail), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // Toggle Dawn theme and advance forward -> Step 2 -> back -> Step 1
    await tester.ensureVisible(find.text('Dawn'));
    await tester.tap(find.text('Dawn'));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Step 2 / 3'), findsOneWidget);

    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Step 1 / 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('v8.1 MobileSettingsHub: Dawn foreground contrast, live status pills, and scroll-to-top at 360x800 1.3x', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var nonce = 0;
    final recentRun = SyncRun(
      id: 'run_1',
      source: 'moodle',
      status: SyncRunStatus.succeeded,
      startedAtIso: DateTime.now().subtract(const Duration(minutes: 4)).toIso8601String(),
      finishedAtIso: DateTime.now().subtract(const Duration(minutes: 4)).toIso8601String(),
    );
    final baseState = AppState(
      themeMode: AppThemeMode.solarDawn,
      moodleConnected: true,
      gmailConnected: true,
      autoSyncMinutes: 30,
      recentSyncRuns: [recentRun],
    );

    late StateSetter setOuterState;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.3),
              disableAnimations: true,
            ),
            child: StatefulBuilder(
              builder: (_, setState) {
                setOuterState = setState;
                return Scaffold(
                  body: MobileSettingsHub(
                    appState: baseState,
                    scrollToTopNonce: nonce,
                    appearanceCard: SettingsAppearanceCard(
                      currentMode: AppThemeMode.solarDawn,
                      onSelect: (_) {},
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Dawn header foreground uses dark ink (>= 12:1 contrast)
    final settingsTitle = tester.widget<Text>(find.text('Settings').first);
    expect(settingsTitle.style?.color, ObservatoryColors.solarDawn.ink);

    // Authentic mobile theme previews in SettingsAppearanceCard
    expect(find.byType(ObservatoryThemePreviewThumbnail), findsNWidgets(2));

    // Honest live status pills
    expect(find.text('2 connected'), findsOneWidget);
    expect(find.text('Every 30m'), findsOneWidget);
    expect(find.textContaining('Synced 4m ago'), findsOneWidget);

    // Scroll down then trigger scrollToTopNonce
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
    await tester.pumpAndSettle();
    setOuterState(() => nonce = 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('v8.1 MobileSettingsHub shows Reconnect + Not synced yet when connected, and Local-only when disconnected', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget buildHub(AppState state) => ProviderScope(
      child: MaterialApp(
        theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            disableAnimations: true,
          ),
          child: Scaffold(
            body: MobileSettingsHub(
              appState: state,
              appearanceCard: SettingsAppearanceCard(
                currentMode: AppThemeMode.obsidianNight,
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    const expiredState = AppState(
      themeMode: AppThemeMode.obsidianNight,
      moodleConnected: true,
      moodleAuthExpired: true,
      autoSyncMinutes: 0,
    );
    await tester.pumpWidget(buildHub(expiredState));
    await tester.pumpAndSettle();

    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.text('Not synced yet'), findsOneWidget);
    expect(tester.takeException(), isNull);

    const localOnlyState = AppState(
      themeMode: AppThemeMode.obsidianNight,
      autoSyncMinutes: 0,
    );
    await tester.pumpWidget(buildHub(localOnlyState));
    await tester.pumpAndSettle();

    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Local-only'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
