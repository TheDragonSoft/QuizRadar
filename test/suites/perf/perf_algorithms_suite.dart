import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/timetable_ocr_parser.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/core/parse/ics_parser.dart';
import 'package:quizradar/core/plan/day_agenda_builder.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/core/plan/schedule_resolver.dart';
import 'package:quizradar/core/reconcile/reconciliation_engine.dart';

import 'perf_benchmark_reporter.dart';
import 'perf_fixture_factory.dart';

void main() {
  group('Performance Benchmarks — Core Algorithms & Parsers', () {
    final semester = PerfFixtureFactory.buildSemesters().first;
    final courses = PerfFixtureFactory.buildCourses(count: 12);
    final slots = PerfFixtureFactory.buildSlots(courses, slotsPerCourse: 5);
    final exceptions = PerfFixtureFactory.buildExceptions(slots, count: 20);
    final schedule = ScheduleData(
      semester: semester.name,
      courses: courses,
      slots: slots,
    );
    final assessments = PerfFixtureFactory.buildAssessments(
      courses,
      count: 300,
    );
    final evidence = PerfFixtureFactory.buildEvidence(assessments, count: 400);
    final emails = PerfFixtureFactory.buildEmails(courses, count: 50);
    final icsFeed = PerfFixtureFactory.buildStressIcsFeed(
      courses,
      eventCount: 150,
    );
    final ocrPasses = PerfFixtureFactory.buildStressOcrPasses();

    test('Reconciliation batch (150 incoming x 300 existing x 400 evidence)', () {
      const engine = ReconciliationEngine();
      final incoming = List<Assessment>.generate(150, (i) {
        final base = assessments[i % assessments.length];
        return Assessment(
          id: 'gmail_inc_$i',
          semesterId: base.semesterId,
          courseId: base.courseId,
          courseName: base.courseName,
          title: i.isEven ? base.title : '${base.title} Updated',
          type: base.type,
          source: AssessmentSource.gmail,
          dateIso: base.dateIso,
          startTime: base.startTime,
          room: base.room,
        );
      });
      final incomingEv = PerfFixtureFactory.buildEvidence(incoming, count: 150);

      PerfBenchReporter.measureSync(
        'algo.reconcile_150x300x400',
        domain: 'algorithms',
        warmup: 1,
        iterations: 3,
        fn: () {
          final working = List<Assessment>.of(assessments);
          final workingEv = List<AssessmentEvidence>.of(evidence);
          for (var i = 0; i < incoming.length; i++) {
            final res = engine.reconcile(
              candidate: incoming[i],
              incomingEvidence: incomingEv[i],
              existingAssessments: working,
              existingEvidence: workingEv,
              overrides: const {},
              splitExclusions: const {},
              nowUtc: PerfFixtureFactory.refNow,
            );
            final idx = working.indexWhere((a) => a.id == res.assessment.id);
            if (idx >= 0) {
              working[idx] = res.assessment;
            } else {
              working.add(res.assessment);
            }
          }
          expect(working.length, greaterThanOrEqualTo(300));
        },
      );
    });

    test('AnnouncementParser.parseBatch (50 bilingual HTML emails)', () {
      const parser = AnnouncementParser();
      PerfBenchReporter.measureSync(
        'algo.announcement_parse_50',
        domain: 'algorithms',
        warmup: 1,
        iterations: 5,
        fn: () {
          final res = parser.parseBatch(
            emails,
            schedule: schedule,
            refDate: PerfFixtureFactory.refNow,
            weekAAnchorIso: semester.weekAAnchorIso,
          );
          expect(res.assessments.isNotEmpty, isTrue);
        },
      );
    });

    test('IcsParser.parseDetailed (150 VEVENTs + 3-year WEEKLY RRULEs)', () {
      const parser = IcsParser();
      PerfBenchReporter.measureSync(
        'algo.ics_parse_150_with_rrule',
        domain: 'algorithms',
        warmup: 1,
        iterations: 5,
        fn: () {
          final res = parser.parseDetailed(
            icsFeed,
            schedule: schedule,
            windowStart: PerfFixtureFactory.refNow.subtract(
              const Duration(days: 60),
            ),
            windowEnd: PerfFixtureFactory.refNow.add(const Duration(days: 180)),
          );
          expect(res.isValidCalendar, isTrue);
          expect(res.assessments.isNotEmpty, isTrue);
        },
      );
    });

    test('TimetableOcrParser.parseMultiPassDraft (2 passes x 16 rows)', () {
      PerfBenchReporter.measureSync(
        'algo.ocr_multipass_2x16',
        domain: 'algorithms',
        warmup: 1,
        iterations: 10,
        fn: () {
          final draft = TimetableOcrParser.parseMultiPassDraft(ocrPasses);
          expect(draft.slots.isNotEmpty, isTrue);
        },
      );
    });

    test('sortForRadar (300 assessments x 5) & topicKeyFor (2000 calls)', () {
      PerfBenchReporter.measureSync(
        'algo.sort_for_radar_300x5',
        domain: 'algorithms',
        warmup: 1,
        iterations: 3,
        fn: () {
          for (var i = 0; i < 5; i++) {
            final sorted = sortForRadar(assessments, PerfFixtureFactory.refNow);
            expect(sorted.length, 300);
          }
        },
      );

      PerfBenchReporter.measureSync(
        'algo.topic_key_for_2000',
        domain: 'algorithms',
        warmup: 2,
        iterations: 5,
        fn: () {
          var last = '';
          for (var i = 0; i < 2000; i++) {
            last = topicKeyFor(
              'CSE210',
              'Chapter ${(i % 12) + 1}: Memory Management & Paging',
            );
          }
          expect(last.isNotEmpty, isTrue);
        },
      );
    });

    test('ConflictDetector, ScheduleResolver, ScheduleData.findCourse & DayAgenda', () {
      const detector = ConflictDetector();

      PerfBenchReporter.measureSync(
        'algo.detect_class_collisions_300x60',
        domain: 'algorithms',
        warmup: 2,
        iterations: 10,
        fn: () {
          final cols = detector.detectClassCollisions(
            assessments: assessments,
            schedule: schedule,
            exceptions: exceptions,
            refDate: PerfFixtureFactory.refNow,
            weekAAnchorIso: semester.weekAAnchorIso,
          );
          expect(cols, isA<List<ClassCollision>>());
        },
      );

      PerfBenchReporter.measureSync(
        'algo.schedule_resolve_7d_x20',
        domain: 'algorithms',
        warmup: 2,
        iterations: 10,
        fn: () {
          var total = 0;
          for (var iter = 0; iter < 20; iter++) {
            for (var d = 0; d < 7; d++) {
              final sessions = ScheduleResolver.resolveForDate(
                date: PerfFixtureFactory.refNow.add(Duration(days: d)),
                courses: courses,
                slots: slots,
                exceptions: exceptions,
                semester: semester,
              );
              total += sessions.length;
            }
          }
          expect(total, greaterThan(0));
        },
      );

      PerfBenchReporter.measureSync(
        'algo.find_course_5000',
        domain: 'algorithms',
        warmup: 2,
        iterations: 5,
        fn: () {
          var hits = 0;
          for (var i = 0; i < 5000; i++) {
            final c = courses[i % courses.length];
            final found = schedule.findCourse(c.aliases.first);
            if (found != null) hits++;
          }
          expect(hits, 5000);
        },
      );

      final daySessions = ScheduleResolver.resolveForDate(
        date: PerfFixtureFactory.refNow,
        courses: courses,
        slots: slots,
        exceptions: exceptions,
        semester: semester,
      );
      final dayAssessments = assessments.take(40).toList();
      PerfBenchReporter.measureSync(
        'algo.day_agenda_100',
        domain: 'algorithms',
        warmup: 2,
        iterations: 5,
        fn: () {
          for (var i = 0; i < 100; i++) {
            final agenda = buildDayAgenda(
              sessions: daySessions,
              assessments: dayAssessments,
              customEvents: const [],
            );
            expect(agenda.totalCount, greaterThan(0));
          }
        },
      );
    });
  });
}
