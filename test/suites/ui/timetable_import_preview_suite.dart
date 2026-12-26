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

  testWidgets('UC-07.1: TimetableImportScaffold crop stage & failure diagnostics drawer ergonomics', (tester) async {
    var transform = OcrImageTransform.identity;
    var scanned = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
        home: StatefulBuilder(
          builder: (ctx, setState) => Scaffold(
            body: TimetableImportScaffold(
              isSheet: true,
              stage: TimetableImportStage.crop,
              title: 'Import timetable',
              subtitle: 'Offline text reading',
              bodyCopy: 'Runs offline on this device.',
              activeBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0]),
              fileName: 'schedule.png',
              isSharedSource: false,
              picking: false,
              extracting: false,
              applying: false,
              isImageOnlyPicker: true,
              transform: transform,
              onTransformChanged: (t) => setState(() => transform = t),
              onScan: () => scanned = true,
              onPickFile: () {},
              onCancel: () {},
              onApply: () {},
              accentColor: ctx.obs.accent,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Rotate 90°'), findsOneWidget);
    expect(find.text('Scan timetable'), findsOneWidget);
    await tester.tap(find.text('Rotate 90°'));
    await tester.pump();
    expect(transform.normalizedTurns, 1);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(transform.isIdentity, isTrue);
    await tester.tap(find.text('Scan timetable'));
    expect(scanned, isTrue);

    // Diagnostics error stage: collapsible detected text + Adjust crop
    var adjusted = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildObservatoryTheme(AppThemeMode.solarDawn),
        home: Scaffold(
          body: TimetableImportScaffold(
            isSheet: true,
            stage: TimetableImportStage.error,
            title: 'Import timetable',
            subtitle: 'Offline text reading',
            bodyCopy: 'Runs offline on this device.',
            activeBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0]),
            fileName: 'schedule.png',
            isSharedSource: false,
            picking: false,
            extracting: false,
            applying: false,
            isImageOnlyPicker: true,
            error: 'Read 2 lines of text, but could not match a weekly timetable grid.',
            detectedLines: const ['Sunday Monday', 'CS312 Hall A'],
            canAdjustCrop: true,
            onAdjustCrop: () => adjusted = true,
            onPickFile: () {},
            onCancel: () {},
            onApply: () {},
            accentColor: const Color(0xFF1D4ED8),
          ),
        ),
      ),
    );

    expect(find.text('Adjust crop'), findsOneWidget);
    expect(find.text('Show detected text (2 lines)'), findsOneWidget);
    await tester.tap(find.text('Show detected text (2 lines)'));
    await tester.pump();
    expect(find.text('Hide detected text'), findsOneWidget);
    expect(find.textContaining('CS312 Hall A'), findsOneWidget);
    await tester.tap(find.text('Adjust crop'));
    expect(adjusted, isTrue);
  });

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

    // Also render real-font Crop & Rotate and Failure Diagnostics screenshots
    late Uint8List mockPng;
    await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 320, 200), Paint()..color = const Color(0xFF101827));
      canvas.drawRect(const Rect.fromLTWH(24, 24, 272, 152), Paint()..color = const Color(0xFF1E293B));
      final pic = rec.endRecording();
      final img = await pic.toImage(320, 200);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      mockPng = bd!.buffer.asUint8List();
      img.dispose();
      pic.dispose();
    });

    Future<void> snapCustom(String name, Size size, AppThemeMode mode, bool isSheet, Widget Function(BuildContext) buildScaffold, {Future<void> Function()? afterPump}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildObservatoryTheme(mode),
          home: RepaintBoundary(
            key: key,
            child: Builder(
              builder: (ctx) => Scaffold(
                backgroundColor: ctx.obs.canvas,
                body: isSheet
                    ? Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: 760,
                          decoration: BoxDecoration(
                            color: ctx.obs.surface,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                            border: Border(top: BorderSide(color: ctx.obs.hairline)),
                          ),
                          child: buildScaffold(ctx),
                        ),
                      )
                    : Center(
                        child: Container(
                          width: 540,
                          height: 680,
                          decoration: BoxDecoration(
                            color: ctx.obs.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: ctx.obs.hairline),
                          ),
                          child: buildScaffold(ctx),
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (afterPump != null) {
        await afterPump();
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 1.0);
        final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${outDir.path}/$name.png').writeAsBytesSync(byteData!.buffer.asUint8List());
      });
      expect(File('${outDir.path}/$name.png').existsSync(), isTrue);
    }

    await snapCustom(
      'crop_mobile_night', const Size(390, 844), AppThemeMode.obsidianNight, true,
      (ctx) => TimetableImportScaffold(
        isSheet: true, stage: TimetableImportStage.crop, title: 'Import timetable',
        subtitle: 'Offline text reading', bodyCopy: 'Runs offline on this device.',
        activeBytes: mockPng, fileName: 'timetable.png', isSharedSource: false,
        picking: false, extracting: false, applying: false, isImageOnlyPicker: true,
        transform: const OcrImageTransform(crop: OcrCropRect(left: 0.08, top: 0.12, right: 0.92, bottom: 0.88)),
        onTransformChanged: (_) {}, onScan: () {}, onPickFile: () {}, onCancel: () {}, onApply: () {},
        accentColor: ctx.obs.accent,
      ),
    );
    await snapCustom(
      'crop_desktop_dawn', const Size(1280, 800), AppThemeMode.solarDawn, false,
      (ctx) => TimetableImportScaffold(
        isSheet: false, isDesktop: true, stage: TimetableImportStage.crop, title: 'Import timetable',
        subtitle: 'Offline text reading', bodyCopy: 'Runs offline on this device.',
        activeBytes: mockPng, fileName: 'timetable.png', isSharedSource: false,
        picking: false, extracting: false, applying: false, isImageOnlyPicker: true,
        transform: const OcrImageTransform(crop: OcrCropRect(left: 0.08, top: 0.12, right: 0.92, bottom: 0.88)),
        onTransformChanged: (_) {}, onScan: () {}, onPickFile: () {}, onCancel: () {}, onApply: () {},
        accentColor: ctx.obs.accent,
      ),
    );
    await snapCustom(
      'diagnostics_mobile_dawn', const Size(390, 844), AppThemeMode.solarDawn, true,
      (ctx) => TimetableImportScaffold(
        isSheet: true, stage: TimetableImportStage.error, title: 'Import timetable',
        subtitle: 'Offline text reading', bodyCopy: 'Runs offline on this device.',
        activeBytes: mockPng, fileName: 'timetable.png', isSharedSource: false,
        picking: false, extracting: false, applying: false, isImageOnlyPicker: true,
        error: 'Read 3 lines of text, but could not match a weekly timetable grid. Adjust the crop tightly around the grid or rotate and try again.',
        detectedLines: const ['Fall 2026 Portal', 'Sunday | Monday | Tuesday', 'CS312 Hall A'],
        canAdjustCrop: true, onAdjustCrop: () {}, onPickFile: () {}, onCancel: () {}, onApply: () {},
        accentColor: ctx.obs.accent,
      ),
      afterPump: () async {
        await tester.tap(find.text('Show detected text (3 lines)'));
      },
    );
  });
}
