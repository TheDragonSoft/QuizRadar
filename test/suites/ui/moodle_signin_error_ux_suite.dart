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
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/google_oauth.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/settings/settings_moodle_card.dart';
import 'package:quizradar/ui/shared/inline_error_banner.dart';
import 'package:quizradar/ui/shared/moodle_credentials_fields.dart';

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

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final Map<String, dynamic> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(handler(options)),
    200,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
  );

  @override
  void close({bool force = false}) {}
}

class _FailingGoogleOAuth extends GoogleOAuthClient {
  _FailingGoogleOAuth(this.error);
  final Object error;

  @override
  Future<GoogleTokenPair> signIn({
    required String clientId,
    String? clientSecret,
    Duration timeout = const Duration(minutes: 3),
  }) async => throw error;
}

MoodleClient _invalidLoginMoodleClient() {
  final dio = Dio()
    ..httpClientAdapter = _StubAdapter((opts) {
      if (opts.path.endsWith('/login/token.php')) {
        return {
          'error': 'Invalid login, please try again',
          'errorcode': 'invalidlogin',
        };
      }
      return {
        'exception': 'moodle_exception',
        'errorcode': 'invalidtoken',
        'message': 'Invalid token',
      };
    });
  return MoodleClient(dio: dio);
}

Future<void> _loadRealFonts() async {
  Future<void> loadFont(String family, String path) async {
    final bytes = File(path).readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await loadFont('PlusJakartaSans', 'assets/fonts/PlusJakartaSans-Variable.ttf');
  await loadFont('JetBrainsMono', 'assets/fonts/JetBrainsMono-Variable.ttf');

  final envRoot = Platform.environment['FLUTTER_ROOT'];
  final home = Platform.environment['HOME'] ?? '';
  final matPaths = [
    if (envRoot != null && envRoot.isNotEmpty)
      '$envRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    if (home.isNotEmpty)
      '$home/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  final matFile = matPaths.map(File.new).firstWhere((f) => f.existsSync());
  final matBytes = matFile.readAsBytesSync();
  final matLoader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.view(matBytes.buffer)));
  await matLoader.load();
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  final dir = Directory('build/review_screenshots/moodle_error');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('${dir.path}/$fileName').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  group('Moodle sign-in error formatting & validation helpers', () {
    test('formatUserError strips technical prefixes and redacts secrets', () {
      expect(
        formatUserError(
          const MoodleException('Incorrect username or password.'),
        ),
        'Incorrect username or password.',
      );
      expect(
        formatUserError(StateError('Google sign-in was cancelled.')),
        'Google sign-in was cancelled.',
      );
      expect(
        formatUserError(ArgumentError('Enter a valid URL.')),
        'Enter a valid URL.',
      );
      expect(
        formatUserError(Exception('Bad state: Failed wstoken=secret123')),
        'Failed wstoken=[REDACTED]',
      );
      expect(formatUserError(Exception(''), fallback: 'Fallback.'), 'Fallback.');
    });

    test('validateMoodleCredentials validates password and security-key modes', () {
      final passErrs = validateMoodleCredentials(
        url: '  ',
        useToken: false,
        username: '',
        password: '',
      );
      expect(passErrs?.url, 'Enter your Moodle URL.');
      expect(passErrs?.username, 'Enter your Moodle username.');
      expect(passErrs?.password, 'Enter your Moodle password.');

      final tokenErrs = validateMoodleCredentials(
        url: 'e-learning.uni.edu',
        useToken: true,
        token: ' ',
      );
      expect(tokenErrs?.url, isNull);
      expect(tokenErrs?.token, 'Enter your Moodle security key.');

      expect(
        validateMoodleCredentials(
          url: 'e-learning.uni.edu',
          useToken: false,
          username: '252789',
          password: 'pw',
        ),
        isNull,
      );
    });

    test('mapMoodleSignInError routes invalidFormat to URL and auth failure to top banner + auth highlight', () {
      final urlErr = mapMoodleSignInError(
        const MoodleException(
          'Enter a valid HTTPS Moodle URL.',
          kind: ConnectorErrorKind.invalidFormat,
        ),
      );
      expect(urlErr.url, 'Enter a valid HTTPS Moodle URL.');
      expect(urlErr.banner, isNull);

      final authErr = mapMoodleSignInError(
        const MoodleException(
          'Incorrect username or password. Check your Moodle login and try again.',
          kind: ConnectorErrorKind.invalidToken,
        ),
      );
      expect(authErr.banner, contains('Incorrect username or password'));
      expect(authErr.highlightAuthFields, isTrue);

      final redactedErr = mapMoodleSignInError(
        const MoodleException('Failed request wstoken=topsecret99'),
      );
      expect(redactedErr.banner, 'Failed request wstoken=[REDACTED]');
    });
  });

  testWidgets('Onboarding Step 2 shows wrong Moodle password inline at top of Moodle card (not at bottom)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          moodleClientProvider.overrideWithValue(_invalidLoginMoodleClient()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Advance Step 1 -> Step 2
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));

    // Expand Moodle sign-in card
    await tester.tap(find.text('Connect Moodle'));
    await tester.pump(const Duration(milliseconds: 250));

    // Empty submit validates locally without hitting network
    await tester.ensureVisible(find.text('Sign in to Moodle'));
    await tester.tap(find.text('Sign in to Moodle'));
    await tester.pump();
    expect(find.text('Enter your Moodle URL.'), findsOneWidget);
    expect(find.text('Enter your Moodle username.'), findsOneWidget);
    expect(find.text('Enter your Moodle password.'), findsOneWidget);

    // Fill invalid credentials
    await tester.enterText(
      find.widgetWithText(TextField, 'Moodle URL'),
      'e-learning.msa.edu.eg',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Username'), '252789');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'wrong');
    await tester.pump();

    // Password reveal toggle works
    expect(
      tester.widget<TextField>(find.widgetWithText(TextField, 'Password')).obscureText,
      isTrue,
    );
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.widgetWithText(TextField, 'Password')).obscureText,
      isFalse,
    );
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();

    // Submit wrong password
    await tester.ensureVisible(find.text('Sign in to Moodle'));
    await tester.tap(find.text('Sign in to Moodle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // Plain-language banner appears cleanly with zero MoodleException prefix
    const expectedMsg =
        'Incorrect username or password. Check your Moodle login and try again.';
    final banner = find.byType(InlineErrorBanner);
    expect(banner, findsOneWidget);
    expect(find.text(expectedMsg), findsOneWidget);
    expect(find.textContaining('MoodleException'), findsNothing);

    // Banner sits ABOVE Moodle URL and ABOVE Connect Gmail (top of Moodle card, not bottom)
    final bannerTop = tester.getTopLeft(banner).dy;
    final urlTop =
        tester.getTopLeft(find.widgetWithText(TextField, 'Moodle URL')).dy;
    final gmailTop = tester.getTopLeft(find.text('Connect Gmail')).dy;
    expect(bannerTop, lessThan(urlTop));
    expect(bannerTop, lessThan(gmailTop));

    // Editing the password clears the error banner automatically
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'fixed');
    await tester.pump();
    expect(find.byType(InlineErrorBanner), findsNothing);
  });

  testWidgets('Onboarding Step 2 anchors Gmail sign-in errors directly below Connect Gmail', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          googleOAuthProvider.overrideWithValue(
            _FailingGoogleOAuth(StateError('Google sign-in was cancelled.')),
          ),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.text('Connect Gmail'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final banner = find.byType(InlineErrorBanner);
    expect(banner, findsOneWidget);
    expect(find.text('Google sign-in was cancelled.'), findsOneWidget);
    expect(find.textContaining('Bad state'), findsNothing);

    final gmailBottom = tester.getBottomLeft(find.text('Connect Gmail')).dy;
    final bannerTop = tester.getTopLeft(banner).dy;
    final timetableTop =
        tester.getTopLeft(find.text('Import timetable screenshot')).dy;
    expect(bannerTop, greaterThan(gmailBottom));
    expect(bannerTop, lessThan(timetableTop));
  });

  testWidgets('SettingsMoodleCard renders inline error at top of form on mobile without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);
    String? statusMsg;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_MemSecrets()),
          moodleClientProvider.overrideWithValue(_invalidLoginMoodleClient()),
        ],
        child: MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [SettingsMoodleCard(onStatus: (s) => statusMsg = s)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Moodle URL'),
      'e-learning.msa.edu.eg',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Username'), '252789');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'bad');
    await tester.tap(find.text('Connect Moodle'));
    await tester.pumpAndSettle();

    final banner = find.byType(InlineErrorBanner);
    expect(banner, findsOneWidget);
    expect(find.textContaining('Incorrect username or password'), findsOneWidget);
    expect(find.textContaining('MoodleException'), findsNothing);
    expect(statusMsg, isNull); // Rendered inline, not leaked into hidden status banner

    final bannerTop = tester.getTopLeft(banner).dy;
    final urlTop =
        tester.getTopLeft(find.widgetWithText(TextField, 'Moodle URL')).dy;
    expect(bannerTop, lessThan(urlTop));

    // Switching tabs clears stale error and validates Security Key locally
    await tester.tap(find.text('Security Key (SSO)'));
    await tester.pumpAndSettle();
    expect(find.byType(InlineErrorBanner), findsNothing);

    await tester.tap(find.text('Connect Moodle'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your Moodle security key.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Moodle Mobile Security Key'),
      'bad_token',
    );
    await tester.tap(find.text('Connect Moodle'));
    await tester.pumpAndSettle();
    expect(find.byType(InlineErrorBanner), findsOneWidget);
    expect(find.textContaining('Moodle rejected this security key'), findsOneWidget);
  });

  testWidgets(
    'Render real-font review screenshots of Moodle inline sign-in error UX',
    skip: Platform.environment['CAPTURE_MOODLE_ERROR_SCREENSHOTS'] != '1',
    (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _loadRealFonts();
      final outDir = Directory('build/review_screenshots/moodle_error');
      if (outDir.existsSync()) outDir.deleteSync(recursive: true);
      outDir.createSync(recursive: true);

      Future<void> snapOnboarding({
        required Size size,
        required AppThemeMode mode,
        required String name,
      }) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = InMemoryStore();
        await store.setConfig('theme_mode', mode.name);
        await store.setConfig('onboarding_done', '0');
        final key = GlobalKey();

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(_MemSecrets()),
                moodleClientProvider.overrideWithValue(
                  _invalidLoginMoodleClient(),
                ),
              ],
              child: MediaQuery(
                data: MediaQueryData(size: size, disableAnimations: true),
                child: const QuizRadarApp(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Continue'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.text('Connect Moodle'));
        await tester.pump(const Duration(milliseconds: 250));
        await tester.enterText(
          find.widgetWithText(TextField, 'Moodle URL'),
          'e-learning.msa.edu.eg',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Username'),
          '252789',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Password'),
          'wrongpass',
        );
        await tester.ensureVisible(find.text('Sign in to Moodle'));
        await tester.tap(find.text('Sign in to Moodle'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 300));
        await _capturePng(tester, key, name);
        await store.close();
      }

      Future<void> snapSettings({
        required Size size,
        required AppThemeMode mode,
        required String name,
      }) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = InMemoryStore();
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(_MemSecrets()),
                moodleClientProvider.overrideWithValue(
                  _invalidLoginMoodleClient(),
                ),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildObservatoryTheme(mode),
                home: Scaffold(
                  appBar: AppBar(title: const Text('Connected Sources')),
                  body: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [SettingsMoodleCard(onStatus: (_) {})],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Moodle URL'),
          'e-learning.msa.edu.eg',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Username'),
          '252789',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Password'),
          'wrongpass',
        );
        await tester.tap(find.text('Connect Moodle'));
        await tester.pumpAndSettle();
        await _capturePng(tester, key, name);
        await store.close();
      }

      await snapOnboarding(
        size: const Size(390, 844),
        mode: AppThemeMode.obsidianNight,
        name: 'onboarding_moodle_error_mobile_night.png',
      );
      await snapOnboarding(
        size: const Size(390, 844),
        mode: AppThemeMode.solarDawn,
        name: 'onboarding_moodle_error_mobile_dawn.png',
      );
      await snapOnboarding(
        size: const Size(1366, 840),
        mode: AppThemeMode.obsidianNight,
        name: 'onboarding_moodle_error_desktop_night.png',
      );
      await snapSettings(
        size: const Size(390, 844),
        mode: AppThemeMode.obsidianNight,
        name: 'settings_moodle_error_mobile_night.png',
      );
      await snapSettings(
        size: const Size(390, 844),
        mode: AppThemeMode.solarDawn,
        name: 'settings_moodle_error_mobile_dawn.png',
      );

      tester.view.resetPhysicalSize();
      expect(outDir.listSync().length, 5);
    },
  );
}
