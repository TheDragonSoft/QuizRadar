import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/schedule_resolver.dart';
import 'package:quizradar/core/util/external_url_guard.dart';
import 'package:quizradar/state/course_moodle_link.dart';

void main() {
  group('ExternalUrlGuard & formatRoomLabel', () {
    test('accepts valid https and http URLs with non-empty host', () {
      expect(ExternalUrlGuard.parseSafeHttpUri('https://moodle.uni.edu/mod/quiz?id=5'), isNotNull);
      expect(ExternalUrlGuard.parseSafeHttpUri('http://localhost:8080/syllabus'), isNotNull);
      expect(ExternalUrlGuard.isSafeHttpUrl('https://uni.edu'), isTrue);
    });

    test('rejects dangerous or malformed URL schemes', () {
      expect(ExternalUrlGuard.parseSafeHttpUri(null), isNull);
      expect(ExternalUrlGuard.parseSafeHttpUri(''), isNull);
      expect(ExternalUrlGuard.parseSafeHttpUri('javascript:alert(1)'), isNull);
      expect(ExternalUrlGuard.parseSafeHttpUri('file:///etc/passwd'), isNull);
      expect(ExternalUrlGuard.parseSafeHttpUri('data:text/html,<h1>x</h1>'), isNull);
      expect(ExternalUrlGuard.parseSafeHttpUri('https://'), isNull);
    });

    test('formatRoomLabel avoids redundant Room Hall C phrasing', () {
      expect(formatRoomLabel(null), '—');
      expect(formatRoomLabel('   '), '—');
      expect(formatRoomLabel('C203'), 'Room C203');
      expect(formatRoomLabel('Hall C'), 'Hall C');
      expect(formatRoomLabel('Lab 2'), 'Lab 2');
      expect(formatRoomLabel('Room B101'), 'Room B101');
      expect(formatRoomLabel('Online'), 'Online');
    });
  });

  group('CourseMoodleLinkHelper', () {
    test('links, rejects duplicate moodleId in same semester, and unlinks cleanly', () async {
      final db = InMemoryStore();
      addTearDown(db.close);
      const c1 = Course(id: 'CSE241', name: 'EDA', moodleId: 401);
      const c2 = Course(id: 'CSE252', name: 'Embedded');
      await db.saveCourses(const [c1, c2]);

      await expectLater(
        () => CourseMoodleLinkHelper.link(
          db: db,
          semesterCourses: const [c1, c2],
          courseId: 'CSE252',
          moodleId: 401,
        ),
        throwsArgumentError,
      );

      final linked = await CourseMoodleLinkHelper.link(
        db: db,
        semesterCourses: const [c1, c2],
        courseId: 'CSE252',
        moodleId: 402,
      );
      expect(linked.moodleId, 402);

      final unlinked = await CourseMoodleLinkHelper.unlink(
        db: db,
        semesterCourses: [c1, linked],
        courseId: 'CSE252',
      );
      expect(unlinked.moodleId, isNull);
    });
  });

  group('ScheduleResolver (parity, exceptions, todayBriefing)', () {
    const semester = Semester(
      id: 'sem_1',
      name: 'Fall 2026',
      weekAAnchorIso: '2026-09-21', // Monday = Week A
      isActive: true,
      createdAtIso: '2026-09-01T00:00:00Z',
    );
    const courses = [
      Course(id: 'CSE241', name: 'Electronic Design Automation'),
      Course(id: 'CSE252', name: 'Embedded Systems'),
    ];
    const slots = [
      ScheduleSlot(
        id: 's_all',
        courseId: 'CSE241',
        dayIndex: 1, // Mon
        startTime: '09:00',
        endTime: '10:30',
        room: 'C201',
        weekParity: WeekParity.every,
      ),
      ScheduleSlot(
        id: 's_week_b',
        courseId: 'CSE252',
        dayIndex: 1, // Mon
        startTime: '11:00',
        endTime: '12:30',
        room: 'Lab 2',
        weekParity: WeekParity.weekB,
      ),
    ];

    test('filters by Week A / Week B parity using Semester anchor', () {
      final monWeekA = DateTime(2026, 9, 21);
      final monWeekB = DateTime(2026, 9, 28);

      final resA = ScheduleResolver.resolveForDate(
        date: monWeekA,
        slots: slots,
        courses: courses,
        exceptions: const [],
        semester: semester,
      );
      expect(resA.map((e) => e.baseSlot?.id), ['s_all']);

      final resB = ScheduleResolver.resolveForDate(
        date: monWeekB,
        slots: slots,
        courses: courses,
        exceptions: const [],
        semester: semester,
      );
      expect(resB.map((e) => e.baseSlot?.id), ['s_all', 's_week_b']);
    });

    test('applies cancelled, rescheduled, and extraSession exceptions on target date only', () {
      final monWeekB = DateTime(2026, 9, 28);
      const exceptions = [
        ScheduleException(
          id: 'ex_cancel',
          slotId: 's_all',
          dateIso: '2026-09-28',
          kind: ScheduleExceptionKind.cancelled,
          reason: 'Prof travelling',
        ),
        ScheduleException(
          id: 'ex_move',
          slotId: 's_week_b',
          dateIso: '2026-09-28',
          kind: ScheduleExceptionKind.rescheduled,
          newStartTime: '14:00',
          newEndTime: '15:30',
          newRoom: 'Hall A',
        ),
        ScheduleException(
          id: 'ex_extra',
          slotId: 'extra:CSE241',
          dateIso: '2026-09-28',
          kind: ScheduleExceptionKind.extraSession,
          newStartTime: '16:00',
          newEndTime: '17:00',
          newRoom: 'D101',
          reason: 'Makeup review',
        ),
      ];

      final res = ScheduleResolver.resolveForDate(
        date: monWeekB,
        slots: slots,
        courses: courses,
        exceptions: exceptions,
        semester: semester,
      );

      final cancelled = res.firstWhere((e) => e.baseSlot?.id == 's_all');
      expect(cancelled.isCancelled, isTrue);

      final moved = res.firstWhere((e) => e.baseSlot?.id == 's_week_b');
      expect(moved.isMoved, isTrue);
      expect(moved.startTime, '14:00');
      expect(moved.room, 'Hall A');

      final extra = res.firstWhere((e) => e.isExtra);
      expect(extra.courseName, 'Electronic Design Automation');
      expect(extra.startTime, '16:00');
      expect(extra.room, 'D101');
    });

    test('todayBriefing excludes cancelled classes and identifies next upcoming class', () {
      final now = DateTime(2026, 9, 28, 10, 0);
      final briefing = ScheduleResolver.todayBriefing(
        nowLocal: now,
        slots: slots,
        courses: courses,
        exceptions: const [
          ScheduleException(
            id: 'ex_c',
            slotId: 's_all',
            dateIso: '2026-09-28',
            kind: ScheduleExceptionKind.cancelled,
          ),
        ],
        semester: semester,
      );

      expect(briefing.remainingCount, 1);
      expect(briefing.nextClass?.baseSlot?.id, 's_week_b');
      expect(briefing.nextClass?.startTime, '11:00');
    });
  });
}
