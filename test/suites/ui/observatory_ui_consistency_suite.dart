import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/courses/course_attendance_bar.dart';
import 'package:quizradar/ui/courses/course_detail_screen.dart';
import 'package:quizradar/ui/courses/course_grades_tab.dart';
import 'package:quizradar/ui/courses/course_what_if_card.dart';
import 'package:quizradar/ui/courses/mobile_courses_view.dart';
import 'package:quizradar/ui/shared/observatory_ui.dart';

class _MemSecrets extends SecureSecretStore {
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

Widget _harness({
  required Widget child,
  AppThemeMode mode = AppThemeMode.obsidianNight,
  bool disableAnimations = true,
  Size? size,
}) {
  final content = MaterialApp(
    theme: buildObservatoryTheme(mode),
    home: MediaQuery(
      data: MediaQueryData(
        size: size ?? const Size(360, 800),
        disableAnimations: disableAnimations,
      ),
      child: child,
    ),
  );
  return content;
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('ObservatoryMotion', () {
    testWidgets('resolve respects disableAnimations', (tester) async {
      late Duration reduced;
      late Duration enabled;

      await tester.pumpWidget(
        _harness(
          disableAnimations: true,
          child: Builder(
            builder: (context) {
              reduced = ObservatoryMotion.resolve(
                context,
                ObservatoryMotion.standard,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        _harness(
          disableAnimations: false,
          child: Builder(
            builder: (context) {
              enabled = ObservatoryMotion.resolve(
                context,
                ObservatoryMotion.standard,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(reduced, Duration.zero);
      expect(enabled, ObservatoryMotion.standard);
      expect(enabled.inMilliseconds, greaterThan(0));
    });

    testWidgets('staggerDelay clamps and zeroes under reduced motion', (
      tester,
    ) async {
      late Duration reduced;
      late Duration clampedLow;
      late Duration mid;
      late Duration clampedHigh;

      await tester.pumpWidget(
        _harness(
          disableAnimations: true,
          child: Builder(
            builder: (context) {
              reduced = ObservatoryMotion.staggerDelay(context, 4);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        _harness(
          disableAnimations: false,
          child: Builder(
            builder: (context) {
              clampedLow = ObservatoryMotion.staggerDelay(context, -2);
              mid = ObservatoryMotion.staggerDelay(context, 3);
              clampedHigh = ObservatoryMotion.staggerDelay(
                context,
                99,
                maxItems: 5,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(reduced, Duration.zero);
      expect(clampedLow, Duration.zero);
      expect(mid, const Duration(milliseconds: 96));
      expect(clampedHigh, const Duration(milliseconds: 160));
    });
  });

  group('ObservatorySkeleton & ObservatoryBootSkeleton', () {
    for (final mode in [AppThemeMode.solarDawn, AppThemeMode.obsidianNight]) {
      for (final size in [const Size(360, 800), const Size(1280, 800)]) {
        testWidgets(
          'boot and section skeletons settle cleanly in ${mode.name} at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
            _setViewport(tester, size);

            await tester.pumpWidget(
              _harness(
                mode: mode,
                size: size,
                disableAnimations: true,
                child: ObservatoryBootSkeleton(mode: mode),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(
              _harness(
                mode: mode,
                size: size,
                disableAnimations: true,
                child: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        RadarListSkeleton(
                          count: 2,
                          showHero: true,
                          statusTitle: 'Syncing assessments',
                          statusSubtitle: 'Checking Moodle feed',
                        ),
                        SizedBox(height: 16),
                        ScheduleTimelineSkeleton(count: 2),
                        SizedBox(height: 16),
                        CoursesListSkeleton(count: 2),
                        SizedBox(height: 16),
                        OcrPreviewSkeleton(
                          stageLabel: 'Reading timetable rows',
                          rows: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.text('Syncing assessments'), findsOneWidget);
            expect(find.text('Checking Moodle feed'), findsOneWidget);
            expect(find.text('Reading timetable rows'), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('ObservatoryInteractiveCard', () {
    testWidgets('handles tap, mouse hover, and selected state', (tester) async {
      _setViewport(tester, const Size(1280, 800));
      var tapped = 0;

      Widget buildCard({required bool selected}) => _harness(
        size: const Size(1280, 800),
        child: Scaffold(
          body: Center(
            child: ObservatoryInteractiveCard(
              selected: selected,
              semanticLabel: 'Algorithms quiz',
              semanticSelected: selected,
              padding: const EdgeInsets.all(16),
              onTap: () => tapped++,
              child: const Text('Algorithms'),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildCard(selected: false));
      final cardFinder = find.byType(ObservatoryInteractiveCard);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      await gesture.moveTo(tester.getCenter(cardFinder));
      await tester.pumpAndSettle();

      await tester.tap(cardFinder);
      await tester.pumpAndSettle();
      expect(tapped, 1);

      final hoveredContainer = tester.widget<AnimatedContainer>(
        find.descendant(
          of: cardFinder,
          matching: find.byType(AnimatedContainer),
        ),
      );
      final hoveredDecoration = hoveredContainer.decoration! as BoxDecoration;
      expect(hoveredDecoration.color, ObservatoryColors.obsidianNight.surfaceHover);

      await tester.pumpWidget(buildCard(selected: true));
      await tester.pumpAndSettle();
      final selectedContainer = tester.widget<AnimatedContainer>(
        find.descendant(
          of: cardFinder,
          matching: find.byType(AnimatedContainer),
        ),
      );
      final selectedDecoration = selectedContainer.decoration! as BoxDecoration;
      expect(
        selectedDecoration.color,
        ObservatoryColors.obsidianNight.surfaceElevated,
      );
      expect(
        (selectedDecoration.border! as Border).top.color,
        ObservatoryColors.obsidianNight.accent,
      );
    });
  });

  group('ObservatoryPopupMenuButton & ObservatoryDropdown', () {
    testWidgets('popup button hit target, items, divider, and selection', (
      tester,
    ) async {
      _setViewport(tester, const Size(360, 800));
      String? selected;

      await tester.pumpWidget(
        _harness(
          size: const Size(360, 800),
          child: Scaffold(
            body: Center(
              child: ObservatoryPopupMenuButton<String>(
                tooltip: 'Course actions',
                onSelected: (v) => selected = v,
                actions: const [
                  ObservatoryMenuAction(
                    value: 'edit',
                    label: 'Edit course',
                    icon: Icons.edit_outlined,
                    shortcutHint: 'E',
                  ),
                  ObservatoryMenuAction(
                    value: 'delete',
                    label: 'Remove course',
                    icon: Icons.delete_outline_rounded,
                    destructive: true,
                    dividerBefore: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final buttonSize = tester.getSize(
        find.byType(ObservatoryPopupMenuButton<String>),
      );
      expect(buttonSize.width, greaterThanOrEqualTo(48));
      expect(buttonSize.height, greaterThanOrEqualTo(48));

      await tester.tap(find.byType(ObservatoryPopupMenuButton<String>));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
      expect(find.text('E'), findsOneWidget);
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      expect(find.text('Remove course'), findsOneWidget);

      await tester.tap(find.text('Remove course'));
      await tester.pumpAndSettle();
      expect(selected, 'delete');
    });

    testWidgets('ObservatoryDropdown selects item cleanly', (tester) async {
      _setViewport(tester, const Size(360, 800));
      String value = 'all';

      await tester.pumpWidget(
        _harness(
          size: const Size(360, 800),
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Center(
                child: ObservatoryDropdown<String>(
                  value: value,
                  semanticLabel: 'Filter assessments',
                  onChanged: (next) {
                    if (next != null) setState(() => value = next);
                  },
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All')),
                    DropdownMenuItem(value: 'quizzes', child: Text('Quizzes')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quizzes').last);
      await tester.pumpAndSettle();

      expect(value, 'quizzes');
      expect(tester.takeException(), isNull);
    });
  });

  group('Observatory overlays & subpage scaffold', () {
    for (final size in [const Size(360, 800), const Size(1280, 800)]) {
      testWidgets(
        'sheet, dialog, and subpage scaffold render without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          _setViewport(tester, size);
          var backPressed = 0;

          await tester.pumpWidget(
            _harness(
              size: size,
              child: ObservatorySubpageScaffold(
                title: 'Sync details',
                subtitle: 'Last updated just now',
                isSyncing: true,
                onBack: () => backPressed++,
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const ObservatorySheetFrame(
                      title: 'Import preview',
                      subtitle: 'Review parsed slots',
                      showCloseButton: true,
                      child: Text('Sheet body'),
                    ),
                    const SizedBox(height: 16),
                    ObservatoryDialogFrame(
                      title: 'Connection note',
                      subtitle: 'Local storage only',
                      icon: Icons.info_outline_rounded,
                      actions: [
                        TextButton(onPressed: () {}, child: const Text('Close')),
                      ],
                      child: const Text('Dialog body'),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final backBtn = find.byTooltip('Back');
          final backSize = tester.getSize(backBtn);
          expect(backSize.width, greaterThanOrEqualTo(48));
          expect(backSize.height, greaterThanOrEqualTo(48));
          expect(find.byType(ObservatorySyncHairline), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.tap(backBtn);
          await tester.pumpAndSettle();
          expect(backPressed, 1);
        },
      );
    }

    testWidgets('showObservatoryConfirmDialog returns false and true', (
      tester,
    ) async {
      _setViewport(tester, const Size(360, 800));
      bool? result;

      await tester.pumpWidget(
        _harness(
          size: const Size(360, 800),
          child: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showObservatoryConfirmDialog(
                      context,
                      title: 'Clear cache',
                      body: 'This removes cached schedule snapshots.',
                      confirmLabel: 'Clear',
                      destructive: true,
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });

  group('showObservatoryToast', () {
    for (final entry in [
      (const Size(360, 800), true, 'dock clearance on mobile'),
      (const Size(1280, 800), false, 'compact margin on desktop'),
    ]) {
      final (size, isMobile, label) = entry;
      testWidgets('uses $label', (tester) async {
        _setViewport(tester, size);

        await tester.pumpWidget(
          _harness(
            size: size,
            child: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        showObservatoryToast(context, 'Snapshot saved'),
                    child: const Text('Toast'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Toast'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
        final margin = snackBar.margin! as EdgeInsets;
        expect(snackBar.behavior, SnackBarBehavior.floating);
        if (isMobile) {
          expect(margin.bottom, greaterThanOrEqualTo(80));
        } else {
          expect(margin.bottom, lessThanOrEqualTo(24));
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Mobile Courses & Grades v8.1 overhaul', () {
    testWidgets(
      'MobileCoursesView renders orbital color badges, clean overflow menu, honest summaries, attendance bar, pull-to-refresh, and empty state',
      (tester) async {
        _setViewport(tester, const Size(360, 800));
        var refreshCount = 0;
        var mergeTapped = false;
        var addTapped = false;
        final tomorrow = DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10);

        const c1 = Course(
          id: 'MTH201',
          name: 'Linear Algebra',
          colorHex: '#2563EB',
          studentSection: 'Sec 2',
          instructorName: 'Dr. Omar',
          attendanceTargetPercent: 75,
        );
        const c2 = Course(
          id: 'course_new',
          name: 'Signals and Systems',
          colorHex: '#10B981',
        );

        final populatedState = AppState(
          themeMode: AppThemeMode.solarDawn,
          courses: const [c1, c2],
          assessments: [
            Assessment(
              id: 'a1',
              courseId: 'MTH201',
              courseName: 'Linear Algebra',
              title: 'Quiz 2',
              type: AssessmentType.midtermExam,
              source: AssessmentSource.moodle,
              dateIso: tomorrow,
              startTime: '10:00',
            ),
          ],
          grades: const [
            GradeItem(
              id: 'g_att',
              courseId: 'MTH201',
              name: 'Attendance',
              rawScore: 71.5,
              maxScore: 100,
              isAttendance: true,
            ),
            GradeItem(
              id: 'g_cw',
              courseId: 'MTH201',
              name: 'Midterm',
              rawScore: 86,
              maxScore: 100,
            ),
          ],
        );

        await tester.pumpWidget(
          _harness(
            mode: AppThemeMode.solarDawn,
            size: const Size(360, 800),
            child: Scaffold(
              body: MobileCoursesView(
                appState: populatedState,
                isReadOnly: false,
                onAddCourse: () => addTapped = true,
                onOpenCourse: (_) {},
                onEditCourse: (_) {},
                onMergeCourse: (_) => mergeTapped = true,
                onDeleteCourse: (_) {},
                onSync: () {},
                onRefresh: () async => refreshCount++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CourseOrbitalBadge), findsNWidgets(2));
        expect(find.text('Merge ⇄'), findsNothing);
        expect(find.text('Linear Algebra'), findsOneWidget);
        expect(find.text('Signals and Systems'), findsOneWidget);
        expect(find.text('1 upcoming'), findsOneWidget);
        expect(find.text('86.0% avg'), findsOneWidget);
        expect(find.text('No grades yet · No upcoming deadlines'), findsOneWidget);
        expect(find.byType(CourseAttendanceProgressBar), findsOneWidget);
        expect(find.text('71.5% · Target 75%'), findsOneWidget);
        expect(find.text(kUnknownDisplay), findsNothing);

        final overflowBtn = find.byTooltip('Course actions');
        expect(overflowBtn, findsOneWidget);
        final btnSize = tester.getSize(overflowBtn);
        expect(btnSize.width, greaterThanOrEqualTo(48));
        expect(btnSize.height, greaterThanOrEqualTo(48));

        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();
        expect(find.text('Add course'), findsOneWidget);
        expect(find.text('Merge duplicate courses…'), findsOneWidget);
        await tester.tap(find.text('Merge duplicate courses…'));
        await tester.pumpAndSettle();
        expect(mergeTapped, isTrue);

        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add course'));
        await tester.pumpAndSettle();
        expect(addTapped, isTrue);

        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, 320),
          1000,
        );
        await tester.pumpAndSettle();
        expect(refreshCount, 1);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _harness(
            mode: AppThemeMode.obsidianNight,
            size: const Size(360, 800),
            child: Scaffold(
              body: MobileCoursesView(
                appState: const AppState(),
                isReadOnly: false,
                onAddCourse: () {},
                onOpenCourse: (_) {},
                onEditCourse: (_) {},
                onMergeCourse: (_) {},
                onDeleteCourse: (_) {},
                onSync: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ObservatoryEmptyState), findsOneWidget);
        expect(find.text('No courses yet'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CourseDetailScreen renders title once on mobile push while desktop split keeps header',
      (tester) async {
        _setViewport(tester, const Size(360, 800));
        final store = InMemoryStore();
        addTearDown(store.close);
        const course = Course(
          id: 'MTH201',
          name: 'Linear Algebra',
          colorHex: '#2563EB',
          studentSection: 'Sec 2',
        );
        await store.saveCourse(course);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStoreProvider.overrideWithValue(store),
              secureStoreProvider.overrideWithValue(_MemSecrets()),
            ],
            child: _harness(
              size: const Size(360, 800),
              child: CourseDetailScreen(
                courseId: 'MTH201',
                onEdit: (_) {},
                onSelectAssessment: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Linear Algebra'), findsOneWidget);
        expect(find.byType(CourseOrbitalBadge), findsOneWidget);
        expect(find.text('MTH201 · Sec 2'), findsOneWidget);
        expect(tester.takeException(), isNull);

        _setViewport(tester, const Size(1280, 800));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStoreProvider.overrideWithValue(store),
              secureStoreProvider.overrideWithValue(_MemSecrets()),
            ],
            child: _harness(
              size: const Size(1280, 800),
              child: Scaffold(
                body: CourseDetailBody(
                  course: course,
                  appState: const AppState(courses: [course]),
                  onEdit: () {},
                  onSelectAssessment: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Linear Algebra'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CourseGradesTab renders attendance progress bars and CourseWhatIfCard slider fits at 360x800 with 1.3x text scale',
      (tester) async {
        _setViewport(tester, const Size(360, 800));
        const courseWithWeights = Course(
          id: 'CSE241',
          name: 'Digital Logic',
          attendanceTargetPercent: 75,
          syllabusWeights: [
            SyllabusWeight(id: 'sw1', label: 'Midterm', weightPercent: 40),
            SyllabusWeight(id: 'sw2', label: 'Final', weightPercent: 60),
          ],
        );
        const grades = [
          GradeItem(
            id: 'att1',
            courseId: 'CSE241',
            name: 'Lecture Attendance',
            rawScore: 71.5,
            maxScore: 100,
            isAttendance: true,
          ),
          GradeItem(
            id: 'cw1',
            courseId: 'CSE241',
            name: 'Midterm',
            rawScore: 34,
            maxScore: 40,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.solarDawn),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(360, 800),
                disableAnimations: true,
                textScaler: TextScaler.linear(1.3),
              ),
              child: Scaffold(
                body: CourseGradesTab(
                  course: courseWithWeights,
                  grades: grades,
                  isReadOnly: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CourseAttendanceProgressBar), findsOneWidget);
        expect(find.text('Below 75% target'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byType(CourseWhatIfCard),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Try a score'), findsOneWidget);
        expect(find.textContaining('Current average:'), findsOneWidget);
        final slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.semanticFormatterCallback, isNotNull);
        expect(slider.semanticFormatterCallback!(85), '85 percent target');

        await tester.tap(find.text('A (90%)'));
        await tester.pumpAndSettle();
        expect(find.text('Target 90%'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _harness(
            size: const Size(360, 800),
            child: const Scaffold(
              body: CourseWhatIfCard(
                course: Course(id: 'CSE100', name: 'Intro'),
                courseworkGrades: [],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Add weights to calculate average'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
