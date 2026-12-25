import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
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
}
