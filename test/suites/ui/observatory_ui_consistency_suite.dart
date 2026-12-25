import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/shared/observatory_ui.dart';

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
}
