import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/timetable_ocr_parser.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/import/timetable_import_scaffold.dart';
import 'package:quizradar/ui/shared/observatory_ui.dart';

Future<void> _loadRealFonts() async {
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
    }
    await loader.load();
  }

  await loadFamily('PlusJakartaSans', [
    'assets/fonts/PlusJakartaSans-Variable.ttf',
  ]);
  await loadFamily('JetBrainsMono', [
    'assets/fonts/JetBrainsMono-Variable.ttf',
  ]);

  expect(File('assets/fonts/PlusJakartaSans-Variable.ttf').existsSync(), isTrue);
  expect(File('assets/fonts/JetBrainsMono-Variable.ttf').existsSync(), isTrue);

  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/flutter';
  final iconsFile = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (iconsFile.existsSync()) {
    final loader = FontLoader('MaterialIcons');
    final bytes = iconsFile.readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

void main() {
  final sampleResult = TimetableOcrParser.parseMultiPass([
    [
      'CS312 Database Systems',
      'CS315 Operating Systems',
      'Monday 10:00 to 11:30 CS312 Lecture',
      'Monday 11:00 to 12:30 CS315 G202 B Lab',
      'Wednesday 09:00 to 10:30 CS312 C212 O Lecture',
    ],
  ]);

  testWidgets(
    'UC-07.3 & UC-07.4: TimetableImportScaffold shows Needs-Review reasons, live overlap warning, and Merge/Replace toggle',
    (tester) async {
      var slots = List<ScoredOcrSlot>.from(sampleResult.effectiveScoredSlots);
      var mode = TimetableCommitMode.merge;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          home: StatefulBuilder(
            builder: (ctx, setState) => Scaffold(
              body: TimetableImportScaffold(
                isSheet: true,
                title: 'Import timetable',
                subtitle: 'On-device import',
                bodyCopy: 'Runs locally on this device.',
                isSharedSource: false,
                picking: false,
                extracting: false,
                applying: false,
                showOffReadCta: false,
                isImageOnlyPicker: true,
                result: sampleResult,
                scoredSlots: slots,
                commitMode: mode,
                onCommitModeChanged: (m) => setState(() => mode = m),
                onRemoveSlot: (id) => setState(
                  () => slots = slots.where((s) => s.slot.id != id).toList(),
                ),
                onReadOnDevice: () {},
                onPickFile: () {},
                onRetry: () {},
                onCancel: () {},
                onApply: () {},
                accentColor: ctx.obs.accent,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Needs review (1)'), findsOneWidget);
      expect(find.text('Room missing'), findsOneWidget);
      expect(find.text('1 time overlap found'), findsOneWidget);
      expect(find.text('Merge schedule'), findsOneWidget);

      // Toggle to Replace updates CTA label & explanation honestly
      await tester.ensureVisible(find.text('Replace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();
      expect(find.text('Replace schedule'), findsOneWidget);
      expect(find.textContaining('Exams, manual class changes, and grades stay intact'), findsOneWidget);

      // Removing the overlapping needs-review slot clears the overlap banner live!
      await tester.ensureVisible(find.byTooltip('Remove Database Systems slot').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove Database Systems slot').first);
      await tester.pumpAndSettle();
      expect(find.text('1 time overlap found'), findsNothing);
    },
  );

  testWidgets('Render real-font M3 review screenshots (Desktop + Mobile, Dawn + Night)', (tester) async {
    await _loadRealFonts();
    final outDir = Directory('build/review_screenshots/m3')..createSync(recursive: true);

    final configs = [
      ('desktop_dawn', const Size(1280, 800), AppThemeMode.solarDawn, false),
      ('desktop_night', const Size(1280, 800), AppThemeMode.obsidianNight, false),
      ('mobile_dawn', const Size(390, 844), AppThemeMode.solarDawn, true),
      ('mobile_night', const Size(390, 844), AppThemeMode.obsidianNight, true),
    ];

    for (final (name, size, themeMode, isSheet) in configs) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildObservatoryTheme(themeMode),
          home: RepaintBoundary(
            key: key,
            child: Builder(
              builder: (ctx) {
                final scaffold = TimetableImportScaffold(
                  isSheet: isSheet,
                  title: 'Import timetable',
                  subtitle: 'On-device import',
                  bodyCopy: 'Runs locally on this device. Uses fast offline text reading first.',
                  isSharedSource: false,
                  picking: false,
                  extracting: false,
                  applying: false,
                  showOffReadCta: false,
                  isImageOnlyPicker: true,
                  result: sampleResult,
                  scoredSlots: sampleResult.effectiveScoredSlots,
                  commitMode: TimetableCommitMode.merge,
                  onCommitModeChanged: (_) {},
                  onRemoveSlot: (_) {},
                  onEditSlotRoom: (_) {},
                  onReadOnDevice: () {},
                  onPickFile: () {},
                  onRetry: () {},
                  onCancel: () {},
                  onApply: () {},
                  accentColor: ctx.obs.accent,
                );
                return Scaffold(
                  backgroundColor: ctx.obs.canvas,
                  body: isSheet
                      ? Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            height: 740,
                            decoration: BoxDecoration(
                              color: ctx.obs.surface,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                              border: Border(top: BorderSide(color: ctx.obs.hairline)),
                            ),
                            child: scaffold,
                          ),
                        )
                      : Center(
                          child: Container(
                            width: 520,
                            constraints: const BoxConstraints(maxHeight: 720),
                            decoration: BoxDecoration(
                              color: ctx.obs.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: ctx.obs.hairline),
                            ),
                            child: scaffold,
                          ),
                        ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${outDir.path}/$name.png').writeAsBytesSync(byteData!.buffer.asUint8List());
      });
    }

    for (final (name, _, _, _) in configs) {
      expect(File('${outDir.path}/$name.png').existsSync(), isTrue);
    }
  });

  testWidgets('v8.1 Mobile Timetable Import sheet: 3-step bar, OcrPreviewSkeleton, sticky CTA, and 48dp buttons at 360x800 1.3x', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget buildSheet({bool extracting = false, bool withResult = false}) => MaterialApp(
      theme: buildObservatoryTheme(AppThemeMode.solarDawn),
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 800),
          textScaler: TextScaler.linear(1.3),
          disableAnimations: true,
        ),
        child: Scaffold(
          body: Builder(
            builder: (ctx) => TimetableImportScaffold(
              isSheet: true,
              title: 'Import timetable',
              subtitle: 'On-device import',
              bodyCopy: 'Runs locally on this device.',
              isSharedSource: false,
              picking: false,
              extracting: extracting,
              applying: false,
              showOffReadCta: false,
              isImageOnlyPicker: true,
              result: withResult ? sampleResult : null,
              scoredSlots: withResult ? sampleResult.effectiveScoredSlots : null,
              onRemoveSlot: (_) {},
              onEditSlotRoom: (_) {},
              onReadOnDevice: () {},
              onPickFile: () {},
              onRetry: () {},
              onCancel: () {},
              onApply: () {},
              accentColor: ctx.obs.accent,
            ),
          ),
        ),
      ),
    );

    // Step 1: Pick with sticky "Choose timetable image" CTA
    await tester.pumpWidget(buildSheet());
    await tester.pumpAndSettle();
    expect(find.text('1. Pick'), findsOneWidget);
    expect(find.text('2. Scan'), findsOneWidget);
    expect(find.text('3. Review'), findsOneWidget);
    expect(find.text('Choose timetable image'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Step 2: Scan with OcrPreviewSkeleton
    await tester.pumpWidget(buildSheet(extracting: true));
    await tester.pump();
    expect(find.byType(OcrPreviewSkeleton), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Step 3: Review with "Import N classes" summary and >= 48dp edit/remove buttons
    await tester.pumpWidget(buildSheet(withResult: true));
    await tester.pumpAndSettle();
    expect(find.text('Import 3 classes'), findsOneWidget);
    expect(find.text('Needs review (1)'), findsOneWidget);
    expect(find.text('Ready to import (2)'), findsOneWidget);

    final editBtnSize = tester.getSize(find.byTooltip('Edit room for Database Systems').first);
    final removeBtnSize = tester.getSize(find.byTooltip('Remove Database Systems slot').first);
    expect(editBtnSize.width, greaterThanOrEqualTo(48));
    expect(editBtnSize.height, greaterThanOrEqualTo(48));
    expect(removeBtnSize.width, greaterThanOrEqualTo(48));
    expect(removeBtnSize.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });
}
