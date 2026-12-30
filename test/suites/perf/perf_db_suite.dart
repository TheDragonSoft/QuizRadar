import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quizradar/core/backup/backup_service.dart';
import 'package:quizradar/core/db/local_store.dart';

import 'perf_benchmark_reporter.dart';
import 'perf_fixture_factory.dart';

void main() {
  group('Performance Benchmarks — SQLite DB & Backup Layer', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('qr_perf_db_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'SQLite disk-backed restore, bulk writes, scoped reads & cascade',
      timeout: const Timeout(Duration(seconds: 90)),
      () async {
      final benchIters = PerfBenchReporter.enabled ? 3 : 1;
      final dbPath = p.join(tempDir.path, 'bench.db');
      final store = PerfBenchReporter.enabled
          ? await LocalStore.open(dbPathOverride: dbPath)
          : await LocalStore.open(inMemory: true);
      try {
        // Seed 21 config keys to mirror real cold-start kv workload.
        for (var i = 0; i < 21; i++) {
          await store.setConfig('cfg_key_$i', 'value_$i');
        }

        // Benchmark: 21 sequential getConfig reads (cold-start pattern)
        await PerfBenchReporter.measureAsync(
          'db.config_read_21',
          domain: 'db',
          warmup: PerfBenchReporter.enabled ? 1 : 0,
          iterations: PerfBenchReporter.enabled ? 5 : 1,
          fn: () async {
            for (var i = 0; i < 21; i++) {
              await store.getConfig('cfg_key_$i');
            }
          },
        );

        // Benchmark: Backup restore (650+ rows across 9 tables)
        final payload = PerfFixtureFactory.buildBackupPayload();
        await PerfBenchReporter.measureAsync(
          'db.backup_restore_650_rows',
          domain: 'db',
          warmup: 0,
          iterations: PerfBenchReporter.enabled ? 2 : 1,
          fn: () async {
            await store.applyBackupRestoreAtomic(payload, replace: true);
          },
        );

        // Seed archived semester data so multi-semester scans are realistic
        for (final archId in PerfFixtureFactory.archivedSemesterIds) {
          final archCourses = PerfFixtureFactory.buildCourses(
            semesterId: archId,
            count: 8,
            idOffset: archId == 'sem_spring_2026' ? 20 : 40,
          );
          await store.saveCourses(archCourses);
          final archAssessments = PerfFixtureFactory.buildAssessments(
            archCourses,
            count: 150,
            idPrefix: 'arch',
          );
          await store.upsertAssessments(archAssessments);
          await store.upsertEvidence(
            PerfFixtureFactory.buildEvidence(archAssessments, count: 200),
          );
          await store.upsertGradeItems(
            PerfFixtureFactory.buildGradeItems(archCourses, count: 200),
          );
        }

        final activeCourses = await store.loadCourses(
          semesterId: PerfFixtureFactory.activeSemesterId,
        );
        final activeAssessments = await store.loadAssessments(
          semesterId: PerfFixtureFactory.activeSemesterId,
        );
        await store.upsertEvidence(
          PerfFixtureFactory.buildEvidence(activeAssessments, count: 400),
        );
        await store.upsertGradeItems(
          PerfFixtureFactory.buildGradeItems(activeCourses, count: 500),
        );
        await store.addChangeEvents(
          PerfFixtureFactory.buildChangeEvents(activeCourses, count: 200),
        );

        // Benchmark: Multi-semester active-semester reads
        await PerfBenchReporter.measureAsync(
          'db.semester_reload_reads',
          domain: 'db',
          warmup: PerfBenchReporter.enabled ? 1 : 0,
          iterations: PerfBenchReporter.enabled ? 5 : 1,
          fn: () async {
            final c = await store.loadCourses(
              semesterId: PerfFixtureFactory.activeSemesterId,
            );
            final a = await store.loadAssessments(
              semesterId: PerfFixtureFactory.activeSemesterId,
            );
            final g = await store.loadGradeItems(
              semesterId: PerfFixtureFactory.activeSemesterId,
            );
            final ev = await store.loadEvidence();
            final ch = await store.loadChangeEvents(limit: 200);
            expect(c.length, 12);
            expect(a.length, 250);
            expect(g.length, 500);
            expect(ev.length, greaterThanOrEqualTo(400));
            expect(ch.length, 200);
          },
        );

        // Benchmark: 50 slot writes (replaceAllSlots / import)
        final extraSlots = PerfFixtureFactory.buildSlots(
          activeCourses.take(10).toList(),
          slotsPerCourse: 5,
        );
        await PerfBenchReporter.measureAsync(
          'db.replace_50_slots',
          domain: 'db',
          warmup: PerfBenchReporter.enabled ? 1 : 0,
          iterations: benchIters,
          fn: () async {
            await store.replaceAllSlots(extraSlots);
          },
        );

        // Benchmark: Course delete cascade (hits change_events + assessments + slots)
        final victimCourseId = activeCourses.last.id;
        await PerfBenchReporter.measureAsync(
          'db.course_delete_cascade',
          domain: 'db',
          warmup: 0,
          iterations: 1,
          fn: () async {
            await store.deleteCourseCascade(victimCourseId);
          },
        );

        // Benchmark: BackupService buildPayload + exportPlainJson + inspectBytes
        const backupService = BackupService();
        var exportedJson = '';
        await PerfBenchReporter.measureAsync(
          'backup.export_plain_json',
          domain: 'db',
          warmup: PerfBenchReporter.enabled ? 1 : 0,
          iterations: benchIters,
          fn: () async {
            exportedJson = await backupService.exportPlainJson(store);
            expect(exportedJson.isNotEmpty, isTrue);
          },
        );

        final exportedBytes = Uint8List.fromList(utf8.encode(exportedJson));
        await PerfBenchReporter.measureAsync(
          'backup.inspect_plain_json',
          domain: 'db',
          warmup: PerfBenchReporter.enabled ? 1 : 0,
          iterations: benchIters,
          fn: () async {
            final inspected = await backupService.inspectBytes(exportedBytes);
            expect(inspected.preview.courseCount, greaterThan(0));
          },
        );
      } finally {
        await store.close();
      }
    });
  });
}
