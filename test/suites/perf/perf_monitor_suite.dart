import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/app_settings.dart';
import 'package:quizradar/core/perf/perf_frame_observer.dart';
import 'package:quizradar/core/perf/perf_monitor.dart';
import 'package:quizradar/theme/theme_builder.dart';
import 'package:quizradar/ui/settings/settings_perf_monitor_card.dart';

void main() {
  group('PerfMonitor core telemetry', () {
    test('records sync/async spans, percentiles, ring-buffer cap & counters', () async {
      final monitor = PerfMonitor(maxSamplesPerSpan: 5, maxFrameSamples: 4);
      for (var i = 1; i <= 10; i++) {
        monitor.recordUs('db.load', PerfCategory.db, i * 1000);
      }
      final res = monitor.measureSync('plan.sort', PerfCategory.plan, () => 42);
      expect(res, 42);
      final asyncRes = await monitor.measureAsync(
        'sync.wave',
        PerfCategory.sync,
        () async => 'ok',
      );
      expect(asyncRes, 'ok');

      monitor.increment('db.queries', 3);
      monitor.increment('db.queries');
      expect(monitor.counter('db.queries'), 4);

      // Ring buffer retains last 5 samples (6..10ms), while totalCount tracks all 10.
      final dbSpan = monitor.span('db.load')!;
      expect(dbSpan.count, 10);
      expect(dbSpan.minMs, 6.0);
      expect(dbSpan.maxMs, 10.0);
      expect(dbSpan.p50Ms, 8.0);
      expect(dbSpan.avgMs, 5.5);

      monitor.recordFrameTiming(buildUs: 4000, rasterUs: 4000); // 8ms ok
      monitor.recordFrameTiming(buildUs: 12000, rasterUs: 8000); // 20ms >16ms
      monitor.recordFrameTiming(buildUs: 25000, rasterUs: 15000); // 40ms >32ms

      final snap = monitor.snapshot();
      expect(snap.frames.totalFrames, 3);
      expect(snap.frames.jankFrames16ms, 2);
      expect(snap.frames.severeJankFrames32ms, 1);
      expect(snap.toPrettyJson(), contains('"db.load"'));
      expect(snap.toMarkdownTable(), contains('`db.load`'));
      expect(snap.toMarkdownTable(), contains('`db.queries`'));

      monitor.reset();
      expect(monitor.snapshot().isEmpty, isTrue);
    });

    test('disabled PerfMonitor is a zero-recording pass-through', () {
      final monitor = PerfMonitor()..enabled = false;
      expect(monitor.measureSync('noop', PerfCategory.ui, () => 7), 7);
      monitor.recordUs('noop', PerfCategory.ui, 5000);
      monitor.increment('noop.count');
      monitor.recordFrameTiming(buildUs: 20000, rasterUs: 20000);
      expect(monitor.snapshot().isEmpty, isTrue);
    });
  });

  group('SettingsPerfMonitorCard widget', () {
    for (final mode in [AppThemeMode.solarDawn, AppThemeMode.obsidianNight]) {
      testWidgets('renders collapsed and expanded cleanly in ${mode.name}', (
        tester,
      ) async {
        final monitor = PerfMonitor();
        monitor.recordUs('db.load_courses', PerfCategory.db, 2400);
        monitor.increment('ui.root_rebuilds', 2);
        final observer = PerfFrameObserver(monitor: monitor);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildObservatoryTheme(mode),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SettingsPerfMonitorCard(
                  monitor: monitor,
                  frameObserver: observer,
                ),
              ),
            ),
          ),
        );

        expect(find.text('Performance monitor'), findsOneWidget);
        expect(find.text('db.load_courses'), findsNothing);

        await tester.tap(find.text('Performance monitor'));
        await tester.pumpAndSettle();

        expect(find.text('db.load_courses'), findsOneWidget);
        expect(find.text('ui.root_rebuilds: 2'), findsOneWidget);

        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();

        expect(find.textContaining('No timings recorded yet'), findsOneWidget);
        observer.stop();
      });
    }
  });
}
