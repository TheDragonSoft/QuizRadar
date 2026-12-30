import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/theme_builder.dart';
import 'package:quizradar/ui/courses/courses_screen.dart';
import 'package:quizradar/ui/radar/radar_screen.dart';
import 'package:quizradar/ui/schedule/schedule_screen.dart';

import 'perf_benchmark_reporter.dart';
import 'perf_fixture_factory.dart';

class _MemSecrets extends SecureSecretStore {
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

class _NoopNotifications extends NotificationService {
  @override
  Future<int> syncExamReminders(
    List<Assessment> assessments, {
    required bool enabled,
    DateTime? nowLocal,
    QuietHoursConfig config = const QuietHoursConfig(),
    List<Course> courses = const [],
  }) async => 0;
}

Future<InMemoryStore> _seedUiStore({int assessmentCount = 150}) async {
  final store = InMemoryStore();
  for (final s in PerfFixtureFactory.buildSemesters()) {
    await store.saveSemester(s);
  }
  await store.switchActiveSemester(PerfFixtureFactory.activeSemesterId);
  final courses = PerfFixtureFactory.buildCourses(count: 12);
  await store.saveCourses(courses);
  await store.replaceAllSlots(
    PerfFixtureFactory.buildSlots(courses, slotsPerCourse: 5),
  );
  final assessments = PerfFixtureFactory.buildAssessments(
    courses,
    count: assessmentCount,
  );
  await store.upsertAssessments(assessments);
  await store.upsertGradeItems(
    PerfFixtureFactory.buildGradeItems(courses, count: 240),
  );
  await store.setConfig('onboarding_done', 'true');
  return store;
}

void main() {
  group('Performance Benchmarks — UI Rendering & Rebuilds', () {
    test('ThemeData identity stability across buildObservatoryTheme calls', () {
      var equalCount = 0;
      for (final mode in AppThemeMode.values) {
        final a = buildObservatoryTheme(mode);
        final b = buildObservatoryTheme(mode);
        if (identical(a, b) || a == b) equalCount++;
      }
      // Report non-equal theme rebuild count (0 is optimal; 3 means every rebuild thrashes AnimatedTheme)
      final nonEqualModes = AppThemeMode.values.length - equalCount;
      PerfBenchReporter.reportValue(
        'ui.theme_non_equal_modes',
        domain: 'ui',
        value: nonEqualModes,
        unit: 'modes',
      );
      expect(nonEqualModes, 0);
    });

    testWidgets('QuizRadarApp root Theme rebuilds & Radar/Schedule/Courses mount latency', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = await _seedUiStore(assessmentCount: 150);
      final overrides = [
        localStoreProvider.overrideWithValue(store),
        secureStoreProvider.overrideWithValue(_MemSecrets()),
        notificationServiceProvider.overrideWithValue(_NoopNotifications()),
      ];

      // 1. Measure RadarScreen mount + settle with 150 assessments
      final swRadar = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
            home: Scaffold(
              body: RadarScreen(
                onSelectAssessment: (_) {},
                onSelectChange: (_) {},
                onOpenSettings: () {},
                onOpenSchedule: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      swRadar.stop();
      expect(find.byType(RadarScreen), findsOneWidget);

      PerfBenchReporter.reportValue(
        'ui.radar_mount_150_ms',
        domain: 'ui',
        value: swRadar.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );

      // 2. Measure ScheduleScreen week grid mount with 60 slots + 150 assessments
      final swSchedule = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
            home: Scaffold(
              body: ScheduleScreen(onSelectAssessment: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      swSchedule.stop();
      expect(find.byType(ScheduleScreen), findsOneWidget);

      PerfBenchReporter.reportValue(
        'ui.schedule_mount_60slots_ms',
        domain: 'ui',
        value: swSchedule.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );

      // 3. Measure CoursesScreen mount with 12 courses x 150 assessments x 240 grades
      final swCourses = Stopwatch()..start();
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides,
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
            home: Scaffold(body: CoursesScreen(onSelectAssessment: (_) {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      swCourses.stop();
      expect(find.byType(CoursesScreen), findsOneWidget);

      PerfBenchReporter.reportValue(
        'ui.courses_mount_12x240_ms',
        domain: 'ui',
        value: swCourses.elapsedMicroseconds / 1000.0,
        unit: 'ms',
      );

      // 4. Measure QuizRadarApp root MaterialApp rebuilds on unrelated state mutation
      final container = ProviderContainer(overrides: overrides);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const QuizRadarApp(),
        ),
      );
      await tester.pumpAndSettle();

      final initialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      final initialTheme = initialApp.theme;
      var materialAppThemeChanges = 0;

      // Trigger 5 unrelated radar mutations (pin toggles)
      final firstId = (await store.loadAssessments()).first.id;
      for (var i = 0; i < 5; i++) {
        await container.read(radarNotifierProvider.notifier).togglePin(firstId);
        await tester.pump();
        final nextTheme = tester.widget<MaterialApp>(find.byType(MaterialApp)).theme;
        if (!identical(initialTheme, nextTheme) && initialTheme != nextTheme) {
          materialAppThemeChanges++;
        }
      }
      await tester.pumpAndSettle();

      PerfBenchReporter.reportValue(
        'ui.root_theme_thrashes_per_5_mutations',
        domain: 'ui',
        value: materialAppThemeChanges,
        unit: 'thrashes',
      );
      expect(materialAppThemeChanges, 0);
    });
  });
}
