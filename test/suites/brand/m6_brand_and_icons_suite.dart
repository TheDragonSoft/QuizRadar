import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/theme/celestial_sky_painters.dart';
import 'package:quizradar/theme/tokens.dart';

Future<void> _loadJakartaFont() async {
  for (final (family, path) in const [
    ('PlusJakartaSans', 'assets/fonts/PlusJakartaSans-Variable.ttf'),
    ('JetBrainsMono', 'assets/fonts/JetBrainsMono-Variable.ttf'),
  ]) {
    final bytes = File(path).readAsBytesSync();
    final loader = FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

Future<void> _captureTo(WidgetTester tester, GlobalKey key, String outPath) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    final file = File(outPath);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  group('M6 Brand & Icon Asset Kit integrity (QG-ICONS)', () {
    test('all master SVGs, Windows ICOs, 3-state Tray ICOs, Android adaptive/notification icons, Linux & Web assets exist and have valid headers', () {
      const svgPaths = [
        'assets/brand/mark_master.svg',
        'assets/brand/mark_monochrome.svg',
        'assets/brand/mark_wordmark_dark.svg',
        'assets/brand/mark_wordmark_light.svg',
        'assets/brand/generated/web/favicon.svg',
      ];
      for (final p in svgPaths) {
        final f = File(p);
        expect(f.existsSync(), isTrue, reason: 'Missing SVG: $p');
        expect(f.readAsStringSync(), contains('<svg'));
      }

      const icoPaths = [
        'windows/runner/resources/app_icon.ico',
        'windows/runner/resources/tray_idle.ico',
        'windows/runner/resources/tray_syncing.ico',
        'windows/runner/resources/tray_attention.ico',
        'assets/brand/tray/tray_idle.ico',
        'assets/brand/tray/tray_syncing.ico',
        'assets/brand/tray/tray_attention.ico',
        'assets/brand/generated/windows/app_icon.ico',
        'assets/brand/generated/web/favicon.ico',
      ];
      for (final p in icoPaths) {
        final bytes = File(p).readAsBytesSync();
        expect(bytes.length, greaterThan(64), reason: 'Empty ICO: $p');
        // ICO magic header: 0x00 0x00 0x01 0x00
        expect(bytes.sublist(0, 4), [0, 0, 1, 0], reason: 'Invalid ICO header: $p');
      }

      const pngPaths = [
        'android/app/src/main/res/mipmap-mdpi/ic_launcher.png',
        'android/app/src/main/res/mipmap-hdpi/ic_launcher.png',
        'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png',
        'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png',
        'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
        'assets/brand/generated/linux/quizradar.png',
        'assets/brand/generated/web/apple-touch-icon.png',
        'assets/brand/generated/web/og-card.png',
      ];
      for (final p in pngPaths) {
        final bytes = File(p).readAsBytesSync();
        expect(bytes.length, greaterThan(100), reason: 'Empty PNG: $p');
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'Invalid PNG header: $p');
      }

      const xmlPaths = [
        'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
        'android/app/src/main/res/drawable/ic_launcher_background.xml',
        'android/app/src/main/res/drawable/ic_launcher_foreground.xml',
        'android/app/src/main/res/drawable/ic_launcher_monochrome.xml',
        'android/app/src/main/res/drawable/ic_stat_quizradar.xml',
      ];
      for (final p in xmlPaths) {
        final f = File(p);
        expect(f.existsSync(), isTrue, reason: 'Missing Android XML: $p');
        expect(f.readAsStringSync(), contains('xmlns:android'));
      }

      final rc = File('windows/runner/Runner.rc').readAsStringSync();
      expect(rc.indexOf('IDI_APP_ICON'), lessThan(rc.indexOf('IDI_TRAY_IDLE')));
      expect(rc, contains('IDI_TRAY_SYNCING'));
      expect(rc, contains('IDI_TRAY_ATTENTION'));
    });
  });

  final captureM6 = Platform.environment['CAPTURE_M6_ASSETS'] == '1';

  testWidgets('render real-font 1200x630 OG card and M6 light/dark icon contact sheets', (tester) async {
    await _loadJakartaFont();
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mark512 = MemoryImage(File('assets/brand/generated/linux/quizradar.png').readAsBytesSync());
    final mark192 = MemoryImage(File('assets/brand/generated/previews/mark_192.png').readAsBytesSync());
    final mark48 = MemoryImage(File('assets/brand/generated/previews/mark_48.png').readAsBytesSync());
    final mark32 = MemoryImage(File('assets/brand/generated/previews/mark_32.png').readAsBytesSync());
    final mark24 = MemoryImage(File('assets/brand/generated/previews/mark_24.png').readAsBytesSync());
    final mark16 = MemoryImage(File('assets/brand/generated/previews/mark_16.png').readAsBytesSync());
    final trayIdle = MemoryImage(File('assets/brand/generated/tray/tray_idle_48.png').readAsBytesSync());
    final traySync = MemoryImage(File('assets/brand/generated/tray/tray_syncing_48.png').readAsBytesSync());
    final trayAttn = MemoryImage(File('assets/brand/generated/tray/tray_attention_48.png').readAsBytesSync());
    final trayIdle16 = MemoryImage(File('assets/brand/generated/tray/tray_idle_16.png').readAsBytesSync());
    final traySync16 = MemoryImage(File('assets/brand/generated/tray/tray_syncing_16.png').readAsBytesSync());
    final trayAttn16 = MemoryImage(File('assets/brand/generated/tray/tray_attention_16.png').readAsBytesSync());
    final stat24 = MemoryImage(File('assets/brand/generated/previews/stat_24.png').readAsBytesSync());
    final adaptiveFg = MemoryImage(File('assets/brand/generated/previews/adaptive_fg_192.png').readAsBytesSync());

    // 1. Render 1200x630 real-font OG social card
    tester.view.physicalSize = const Size(1200, 630);
    tester.view.devicePixelRatio = 1.0;
    final ogKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
        home: RepaintBoundary(
          key: ogKey,
          child: Material(
            color: const Color(0xFF060A13),
            child: SizedBox(
              width: 1200,
              height: 630,
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: CustomPaint(
                      painter: CelestialSkyPainter(
                        mode: AppThemeMode.obsidianNight,
                        phase: 0.24,
                        reducedMotion: true,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -90,
                    bottom: -90,
                    child: Opacity(
                      opacity: 0.14,
                      child: Image(image: adaptiveFg, width: 520, height: 520),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 88, vertical: 76),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Image(image: mark192, width: 80, height: 80),
                            const SizedBox(width: 22),
                            const Text(
                              'QuizRadar',
                              style: TextStyle(
                                fontFamily: 'PlusJakartaSans',
                                fontSize: 46,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -1.0,
                                color: Color(0xFFF1F5FB),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 40),
                        const SizedBox(
                          width: 840,
                          child: Text(
                            'Every exam, class, and conflict — locked on your radar.',
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: 50,
                              fontWeight: FontWeight.w700,
                              height: 1.14,
                              letterSpacing: -1.2,
                              color: Color(0xFFF1F5FB),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        const SizedBox(
                          width: 780,
                          child: Text(
                            'Local-first Moodle, Gmail, ICS, and offline OCR sync for Windows and Android.',
                            style: TextStyle(
                              fontFamily: 'PlusJakartaSans',
                              fontSize: 24,
                              fontWeight: FontWeight.w400,
                              height: 1.4,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(adaptiveFg, ogKey.currentContext!));
    await tester.runAsync(() => precacheImage(mark192, ogKey.currentContext!));
    await _captureTo(tester, ogKey, 'assets/brand/generated/web/og-card.png');

    // 2. Render M6 Light & Dark Contact Sheets (1200x820)
    tester.view.physicalSize = const Size(1200, 820);
    for (final isLight in [true, false]) {
      final mode = isLight ? AppThemeMode.solarDawn : AppThemeMode.obsidianNight;
      final bg = isLight ? const Color(0xFFF8F6F0) : const Color(0xFF060A13);
      final card = isLight ? const Color(0xFFFFFFFF) : const Color(0xFF0D1424);
      final ink = isLight ? const Color(0xFF141923) : const Color(0xFFF1F5FB);
      final muted = isLight ? const Color(0xFF5A6475) : const Color(0xFF8A9CB8);
      final line = isLight ? const Color(0xFFE4DFD2) : const Color(0xFF1C2942);
      final sheetKey = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildObservatoryTheme(mode),
          home: RepaintBoundary(
            key: sheetKey,
            child: Material(
              color: bg,
              child: Padding(
                padding: const EdgeInsets.all(36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isLight ? 'QuizRadar v7.1 Brand & Icon Kit — Solar Dawn' : 'QuizRadar v7.1 Brand & Icon Kit — Obsidian Night',
                    style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 24, fontWeight: FontWeight.w700, color: ink),
                  ),
                  const SizedBox(height: 20),
                  // Row 1: App Icon Optical Sizes (16, 24, 32, 48, 192, 512 scaled)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('App Icon Optical Sizes (16px – 512px)', style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 15, fontWeight: FontWeight.w600, color: ink)),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final (lbl, img, sz) in [
                              ('16px', mark16, 16.0),
                              ('24px', mark24, 24.0),
                              ('32px', mark32, 32.0),
                              ('48px', mark48, 48.0),
                              ('192px', mark192, 128.0),
                              ('512px', mark512, 180.0),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 32),
                                child: Column(
                                  children: [
                                    Image(image: img, width: sz, height: sz, filterQuality: FilterQuality.none),
                                    const SizedBox(height: 8),
                                    Text(lbl, style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12, color: muted)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  // Row 2: Win32 Tray States on Light (#F3F3F3) and Dark (#1C1C1C) Taskbars + Android Adaptive Masks
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Win32 Tray States (48px & 16px on Light/Dark Taskbars)', style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 15, fontWeight: FontWeight.w600, color: ink)),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  for (final (lbl, img) in [('Idle', trayIdle), ('Syncing', traySync), ('Attention', trayAttn)])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 28),
                                      child: Column(children: [
                                        Image(image: img, width: 48, height: 48),
                                        const SizedBox(height: 6),
                                        Text(lbl, style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 12, color: muted)),
                                      ]),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              for (final (barLbl, barBg, barFg) in [
                                ('Win 11 Light Taskbar (#F3F3F3)', const Color(0xFFF3F3F3), const Color(0xFF1A1A1A)),
                                ('Win 11 Dark Taskbar (#1C1C1C)', const Color(0xFF1C1C1C), const Color(0xFFE5E7EB)),
                              ])
                                Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(color: barBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
                                  child: Row(
                                    children: [
                                      Expanded(child: Text(barLbl, style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11.5, color: barFg))),
                                      Image(image: trayIdle16, width: 16, height: 16, filterQuality: FilterQuality.none),
                                      const SizedBox(width: 12),
                                      Image(image: traySync16, width: 16, height: 16, filterQuality: FilterQuality.none),
                                      const SizedBox(width: 12),
                                      Image(image: trayAttn16, width: 16, height: 16, filterQuality: FilterQuality.none),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Android Adaptive Masks & Status Bar', style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 15, fontWeight: FontWeight.w600, color: ink)),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  for (final (lbl, rad) in [('Circle', 40.0), ('Squircle', 22.0), ('Rounded Sq.', 14.0)])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 28),
                                      child: Column(children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(rad),
                                          child: Container(
                                            width: 72,
                                            height: 72,
                                            decoration: const BoxDecoration(
                                              gradient: LinearGradient(
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                                colors: [Color(0xFF1E3A8A), Color(0xFF1D4ED8), Color(0xFF2563EB)],
                                              ),
                                            ),
                                            child: Image(image: adaptiveFg),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(lbl, style: TextStyle(fontFamily: 'PlusJakartaSans', fontSize: 12, color: muted)),
                                      ]),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(8)),
                                child: Row(
                                  children: [
                                    const Text('09:41', style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12, color: Colors.white)),
                                    const SizedBox(width: 12),
                                    Image(image: stat24, width: 18, height: 18),
                                    const SizedBox(width: 8),
                                    const Text('ic_stat_quizradar · 24dp monochrome vector', style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11, color: Color(0xFF94A3B8))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              ),
            ),
          ),
        ),
      );
      for (final img in [mark512, mark192, mark48, mark32, mark24, mark16, trayIdle, traySync, trayAttn, trayIdle16, traySync16, trayAttn16, stat24, adaptiveFg]) {
        await tester.runAsync(() => precacheImage(img, sheetKey.currentContext!));
      }
      await _captureTo(tester, sheetKey, isLight ? 'build/review_screenshots/m6/icon_sheet_light.png' : 'build/review_screenshots/m6/icon_sheet_dark.png');
    }
  }, skip: !captureM6);
}
