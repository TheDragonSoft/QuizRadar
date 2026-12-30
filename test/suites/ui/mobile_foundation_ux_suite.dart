import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/shared/observatory_ui.dart';
import 'package:quizradar/ui/shell/app_shell.dart';
import 'package:quizradar/ui/shell/mobile_chrome.dart';
import 'package:quizradar/ui/shell/mobile_floating_dock.dart';
import 'package:quizradar/ui/shell/mobile_sky_painter.dart';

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

double _contrastRatio(Color a, Color b) {
  final l1 = math.max(a.computeLuminance(), b.computeLuminance());
  final l2 = math.min(a.computeLuminance(), b.computeLuminance());
  return (l1 + 0.05) / (l2 + 0.05);
}

Widget _wrapThemed(
  Widget child, {
  AppThemeMode mode = AppThemeMode.solarDawn,
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = true,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      textScaler: TextScaler.linear(textScale),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      theme: buildObservatoryTheme(mode),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  test('Edge-to-edge overlay style & Android predictive back theme tokens', () {
    final dawnStyle = observatorySystemUiOverlayStyle(AppThemeMode.solarDawn);
    expect(dawnStyle.statusBarColor, Colors.transparent);
    expect(dawnStyle.systemNavigationBarColor, Colors.transparent);
    expect(dawnStyle.systemNavigationBarContrastEnforced, isFalse);
    expect(dawnStyle.statusBarIconBrightness, Brightness.dark);
    expect(dawnStyle.systemNavigationBarIconBrightness, Brightness.dark);

    final nightStyle = observatorySystemUiOverlayStyle(AppThemeMode.obsidianNight);
    expect(nightStyle.statusBarColor, Colors.transparent);
    expect(nightStyle.systemNavigationBarColor, Colors.transparent);
    expect(nightStyle.systemNavigationBarContrastEnforced, isFalse);
    expect(nightStyle.statusBarIconBrightness, Brightness.light);
    expect(nightStyle.systemNavigationBarIconBrightness, Brightness.light);

    final theme = buildObservatoryTheme(AppThemeMode.obsidianNight);
    final builders = theme.pageTransitionsTheme.builders;
    expect(builders[TargetPlatform.android], isA<PredictiveBackPageTransitionsBuilder>());
    expect(builders[TargetPlatform.windows], isA<ObservatoryPageTransitionsBuilder>());
    expect(builders[TargetPlatform.linux], isA<ObservatoryPageTransitionsBuilder>());
    expect(builders[TargetPlatform.macOS], isA<ObservatoryPageTransitionsBuilder>());
  });

  test('Solar Dawn sunlit sky maintains >= 10:1 ink contrast & pure-OLED Night zenith', () {
    final dawnInk = ObservatorySkyTokens.headerForeground(AppThemeMode.solarDawn);
    expect(dawnInk, ObservatoryColors.solarDawn.ink);
    expect(ObservatorySkyTokens.headerForeground(AppThemeMode.obsidianNight), Colors.white);
    expect(_contrastRatio(dawnInk, ObservatorySkyTokens.dawnZenith), greaterThan(10.0));
    expect(_contrastRatio(dawnInk, ObservatorySkyTokens.dawnHorizon), greaterThan(12.0));
    expect(ObservatorySkyTokens.nightZenith, const Color(0xFF000000));
    expect(ObservatorySkyTokens.nightCosmos, const Color(0xFF070C1A));

    const p1 = MobileConstellationSkyPainter(isDawn: true, phase: 0.25);
    const p2 = MobileConstellationSkyPainter(isDawn: false, phase: 0.25);
    const p3 = MobileConstellationSkyPainter(isDawn: true, phase: 0.50);
    expect(p1.shouldRepaint(p2), isTrue);
    expect(p1.shouldRepaint(p3), isTrue);
    expect(p1.shouldRepaint(p1), isFalse);
  });

  testWidgets('MobileStarryTopBar enforces >= 48dp targets & interactive semester pill', (tester) async {
    var semesterTapped = false;
    var activityTapped = false;
    var searchTapped = false;
    var syncTapped = false;

    await tester.pumpWidget(_wrapThemed(
      MobileStarryTopBar(
        themeMode: AppThemeMode.solarDawn,
        semesterName: 'Spring 2027',
        isSyncing: false,
        unseenChangeCount: 3,
        showSearch: true,
        showSync: true,
        onTapSemester: () => semesterTapped = true,
        onTapActivity: () => activityTapped = true,
        onToggleSearch: () => searchTapped = true,
        onSync: () => syncTapped = true,
      ),
      size: const Size(360, 800),
    ));

    expect(tester.takeException(), isNull);
    final semFinder = find.bySemanticsLabel('Switch semester, Spring 2027');
    expect(semFinder, findsOneWidget);
    expect(tester.getSize(semFinder).height, greaterThanOrEqualTo(48.0));

    for (final tip in const ['What changed', 'Search', 'Sync sources']) {
      final btn = find.byTooltip(tip);
      expect(btn, findsOneWidget);
      final sz = tester.getSize(btn);
      expect(sz.width, greaterThanOrEqualTo(48.0));
      expect(sz.height, greaterThanOrEqualTo(48.0));
    }

    await tester.tap(find.text('Spring 2027'));
    await tester.tap(find.byTooltip('What changed'));
    await tester.tap(find.byTooltip('Search'));
    await tester.tap(find.byTooltip('Sync sources'));
    expect(semesterTapped, isTrue);
    expect(activityTapped, isTrue);
    expect(searchTapped, isTrue);
    expect(syncTapped, isTrue);
  });

  testWidgets('MobileCelestialSliverHeader collapses cleanly in CustomScrollView', (tester) async {
    await tester.pumpWidget(_wrapThemed(
      CustomScrollView(
        slivers: [
          MobileCelestialSliverHeader(
            themeMode: AppThemeMode.obsidianNight,
            semesterName: 'Spring 2027',
            isSyncing: false,
            title: 'Schedule',
            onTapSemester: () {},
            onSync: () {},
          ),
          SliverList.builder(
            itemCount: 20,
            itemBuilder: (_, i) => ListTile(title: Text('Row $i')),
          ),
        ],
      ),
      mode: AppThemeMode.obsidianNight,
      size: const Size(360, 800),
    ));

    expect(find.text('Schedule'), findsWidgets);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('MobileFloatingDock safe at 360x800 + 1.3x scale and hides FAB on Settings', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var fabTaps = 0;
    AppTab currentTab = AppTab.radar;

    Widget buildDock(AppTab tab, {bool isReadOnly = false}) => _wrapThemed(
      Align(
        alignment: Alignment.bottomCenter,
        child: MobileFloatingDock(
          activeTab: tab,
          unseenCount: 12,
          isReadOnly: isReadOnly,
          onSelectTab: (t) => currentTab = t,
          onTapFab: () => fabTaps++,
        ),
      ),
      size: const Size(360, 800),
      textScale: 1.3,
    );

    await tester.pumpWidget(buildDock(AppTab.radar));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('9+'), findsOneWidget);
    expect(find.byTooltip('Add assessment'), findsOneWidget);

    await tester.tap(find.byTooltip('Add assessment'));
    expect(fabTaps, 1);

    await tester.pumpWidget(buildDock(AppTab.schedule));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add event'), findsOneWidget);

    await tester.pumpWidget(buildDock(AppTab.courses));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add course'), findsOneWidget);

    // On Settings tab, FAB collapses and ignores taps
    await tester.pumpWidget(buildDock(AppTab.settings));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.add_rounded), warnIfMissed: false);
    expect(fabTaps, 1);
    expect(currentTab, isNotNull);
  });

  testWidgets('AppShell preserves tab state via IndexedStack and handles Back-to-Radar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    await store.setConfig('onboarding_done', '1');
    await store.setConfig('theme_mode', AppThemeMode.solarDawn.name);
    await store.saveSemester(const Semester(
      id: kDefaultSemesterId,
      name: 'Spring 2027',
      startDateIso: '2027-02-01',
      endDateIso: '2027-06-15',
      weekAAnchorIso: '2027-02-01',
      isActive: true,
      createdAtIso: '2027-01-15T00:00:00Z',
    ));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_NoopSecrets()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open mobile search on Radar
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close search'), findsOneWidget);

    // Switch to Settings via floating dock
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);

    // PopScope intercepts Back on Settings and returns to Radar
    final popFinder = find.byWidgetPredicate((w) => w is PopScope);
    final popScope = tester.widget<PopScope<dynamic>>(popFinder.first);
    expect(popScope.canPop, isFalse);
    popScope.onPopInvokedWithResult?.call(false, null);
    await tester.pumpAndSettle();

    // Radar state (open search bar) is preserved by IndexedStack!
    expect(find.byTooltip('Close search'), findsOneWidget);
    expect(tester.widget<PopScope<dynamic>>(popFinder.first).canPop, isTrue);

    await store.close();
  });

  testWidgets('ObservatoryEmptyState renders all 4 astronomical emblems cleanly', (tester) async {
    for (final kind in ObservatoryEmptyEmblemKind.values) {
      await tester.pumpWidget(_wrapThemed(
        ObservatoryEmptyState(
          emblem: kind,
          title: 'Title ${kind.name}',
          body: 'Plain, honest explanation for ${kind.name}.',
          primaryAction: FilledButton(onPressed: () {}, child: const Text('Primary')),
          secondaryAction: OutlinedButton(onPressed: () {}, child: const Text('Secondary')),
        ),
        mode: kind.index.isEven ? AppThemeMode.solarDawn : AppThemeMode.obsidianNight,
      ));
      expect(find.text('Title ${kind.name}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Adaptive mobile skeletons & ObservatoryStaggeredReveal respect reduced motion', (tester) async {
    await tester.pumpWidget(_wrapThemed(
      const SingleChildScrollView(
        child: Column(
          children: [
            RadarListSkeleton(count: 2, showHero: true),
            SizedBox(height: 12),
            ScheduleTimelineSkeleton(count: 2, showStrip: true),
            SizedBox(height: 12),
            CoursesListSkeleton(count: 2),
          ],
        ),
      ),
      size: const Size(360, 800),
      disableAnimations: true,
    ));
    await tester.pumpAndSettle();
    expect(find.byType(MobileNextUpHeroSkeleton), findsOneWidget);
    expect(find.byType(MobileScheduleStripSkeleton), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(_wrapThemed(
      const ObservatoryBootSkeleton(mode: AppThemeMode.solarDawn),
      size: const Size(360, 800),
      disableAnimations: true,
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Reduced motion passthrough
    await tester.pumpWidget(_wrapThemed(
      const ObservatoryStaggeredReveal(index: 3, child: Text('Instant')),
      disableAnimations: true,
    ));
    expect(find.text('Instant'), findsOneWidget);

    // Animated reveal settles cleanly
    await tester.pumpWidget(_wrapThemed(
      const ObservatoryStaggeredReveal(index: 2, child: Text('Staggered')),
      disableAnimations: false,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Staggered'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
