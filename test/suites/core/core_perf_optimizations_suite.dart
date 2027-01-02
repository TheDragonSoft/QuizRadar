import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/timetable_ocr_parser.dart';
import 'package:quizradar/core/backup/backup_service.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/core/parse/ics_parser.dart';
import 'package:quizradar/core/plan/day_agenda_builder.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/core/plan/schedule_resolver.dart';
import 'package:quizradar/core/util/iso_date_fast.dart';

String _bigIntTopicKeyReference(String assessmentId, String topicText) {
  final normalized =
      '$assessmentId::${topicText.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final code in normalized.codeUnits) {
    hash ^= BigInt.from(code);
    hash = (hash * prime) & mask;
  }
  return 'h${hash.toRadixString(16).padLeft(16, '0')}';
}

void main() {
  group('iso_date_fast & ScheduleData.findCourse', () {
    test('validates calendar dates, leap years, clock minutes, and course codes', () {
      expect(isValidStrictIsoDate('2024-02-29'), isTrue);
      expect(isValidStrictIsoDate('2025-02-29'), isFalse);
      expect(isValidStrictIsoDate('2027-04-31'), isFalse);
      expect(parseIsoDateDays('1970-01-01'), 0);
      expect(parseIsoDateDays('2027-03-15'), daysFromCivil(2027, 3, 15));
      expect(parseStrictIsoDateUtc('2027-03-15'), DateTime.utc(2027, 3, 15));

      expect(parseClockMinutesStrict('09:30'), 570);
      expect(parseClockMinutesStrict('9:05'), 545);
      expect(parseClockMinutesStrict('23:59'), 1439);
      expect(parseClockMinutesStrict('24:00'), isNull);
      expect(parseClockMinutesStrict('12:60'), isNull);

      expect(normalizeCourseCodeFast('CS312'), 'CS312');
      expect(normalizeCourseCodeFast('cs-312 _ a'), 'CS312A');
      expect(Course.normalizeCourseCode('se 101'), 'SE101');
    });

    test('ScheduleData.findCourse Expando cache resolves const & mutable schedules', () {
      const constSchedule = ScheduleData(
        courses: [
          Course(id: 'CS312', name: 'Software Engineering', aliases: ['SWE', 'CS-312']),
          Course(id: 'MATH201', name: 'Linear Algebra', aliases: ['LA']),
        ],
        slots: [
          ScheduleSlot(
            id: 's1',
            courseId: 'cs-312',
            dayIndex: 2,
            startTime: '09:00',
            endTime: '10:30',
          ),
        ],
      );
      expect(constSchedule.findCourse('swe')?.id, 'CS312');
      expect(constSchedule.findCourse('la')?.id, 'MATH201');
      expect(constSchedule.slotsForCourse('SWE').length, 1);

      final mutableCourses = <Course>[
        const Course(id: 'CS312', name: 'Software Engineering'),
      ];
      final mutableSchedule = ScheduleData(courses: mutableCourses);
      expect(mutableSchedule.findCourse('CS304'), isNull);
      mutableCourses.add(const Course(id: 'CS304', name: 'Operating Systems'));
      expect(mutableSchedule.findCourse('CS304')?.name, 'Operating Systems');

      const matcher = CourseMatcher();
      expect(
        matcher
            .match(
              text: 'Operating Systems quiz tomorrow',
              from: 'prof@uni.edu',
              schedule: mutableSchedule,
            )
            .course
            ?.id,
        'CS304',
      );
    });
  });

  group('Planner zero-alloc topicKeyFor & DayAgendaBuilder', () {
    test('topicKeyFor matches BigInt FNV-1a reference across ASCII and Arabic inputs', () {
      const samples = [
        ('a1', 'Chapter 3: Normalization'),
        ('a1', '  CHAPTER   3:\tNormalization \n '),
        ('moodle:99', 'UML Diagrams & Design Patterns'),
        ('ar:1', '  مراجعة   الفصل الثالث  '),
        ('empty', '   '),
      ];
      for (final (id, topic) in samples) {
        expect(topicKeyFor(id, topic), _bigIntTopicKeyReference(id, topic));
      }
    });

    test('buildDayAgenda partitions and orders deadlines, TBA, all-day, and timed items', () {
      final schedule = const ScheduleData(
        courses: [Course(id: 'CS312', name: 'Software Engineering')],
        slots: [
          ScheduleSlot(
            id: 's1',
            courseId: 'CS312',
            dayIndex: 1, // Monday
            startTime: '10:00',
            endTime: '11:30',
            room: 'B204',
          ),
        ],
      );
      final sessions = ScheduleResolver.resolveForDate(
        date: DateTime(2027, 3, 15), // Monday
        courses: schedule.courses,
        slots: schedule.slots,
        exceptions: const [],
      );
      final agenda = buildDayAgenda(
        sessions: sessions,
        assessments: const [
          Assessment(
            id: 'a_tba',
            title: 'Quiz TBA',
            type: AssessmentType.classQuiz,
            source: AssessmentSource.gmail,
            dateIso: '2027-03-15',
          ),
          Assessment(
            id: 'a_due',
            title: 'HW 1',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2027-03-15',
            startTime: '23:59',
          ),
          Assessment(
            id: 'a_timed',
            title: 'Lab Quiz',
            type: AssessmentType.labAssessment,
            source: AssessmentSource.moodle,
            dateIso: '2027-03-15',
            startTime: '09:00',
            endTime: '09:45',
          ),
        ],
        customEvents: const [
          CustomCalendarEvent(
            id: 'ev1',
            title: 'Hackathon',
            dateIso: '2027-03-15',
          ),
        ],
      );

      expect(agenda.allDayAndDeadlines.length, 3);
      expect(agenda.allDayAndDeadlines.first.sortTitle, 'hw 1');
      expect(agenda.timedItems.length, 2);
      expect(agenda.timedItems.first.startMinutes, 540); // 09:00 before 10:00
      expect(agenda.timedItems.last.startMinutes, 600);
    });
  });

  group('IcsParser WEEKLY RRULE fast-forward, OCR, ConflictDetector & Backup', () {
    test('IcsParser fast-forwards multi-year WEEKLY RRULE into window and respects EXDATE', () {
      const ics = '''
BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:weekly-quiz-1
SUMMARY:CS312 Weekly Quiz
DTSTART;TZID=Africa/Cairo:20200105T100000
DTEND;TZID=Africa/Cairo:20200105T110000
RRULE:FREQ=WEEKLY;BYDAY=SU
EXDATE;TZID=Africa/Cairo:20270314T100000
END:VEVENT
END:VCALENDAR
''';
      const parser = IcsParser();
      const schedule = ScheduleData(
        courses: [Course(id: 'CS312', name: 'Software Engineering')],
      );
      final res = parser.parseDetailed(
        ics,
        schedule: schedule,
        windowStart: DateTime(2027, 3, 1),
        windowEnd: DateTime(2027, 3, 31),
      );
      final dates = res.assessments.map((a) => a.dateIso).toList();
      expect(dates, ['2027-03-07', '2027-03-21', '2027-03-28']);
    });

    test('TimetableOcrParser merges passes without fabricating missing rooms', () {
      final draft = TimetableOcrParser.parseMultiPassDraft([
        [
          'CS312 - Software Engineering',
          'Monday 09:00 - 10:30 CS312 Lecture',
        ],
        [
          'Monday 09:00 - 10:30 CS312 Lecture Room B204',
          'Tuesday 13:00 - 14:30 MATH201 Lab',
        ],
      ]);
      expect(draft.slots.length, 2);
      final csSlot = draft.slots.firstWhere((s) => s.slot.courseId == 'CS312');
      final mathSlot = draft.slots.firstWhere((s) => s.slot.courseId == 'MATH201');
      expect(csSlot.slot.room, 'B204');
      expect(mathSlot.slot.room, isNull); // Honesty Doctrine
    });

    test('ConflictDetector excludes own-course aliases and cancelled class slots', () {
      const detector = ConflictDetector();
      const schedule = ScheduleData(
        courses: [
          Course(id: 'CS312', name: 'Software Engineering', aliases: ['SWE']),
          Course(id: 'CS304', name: 'Operating Systems'),
        ],
        slots: [
          ScheduleSlot(
            id: 's_se',
            courseId: 'CS312',
            dayIndex: 1,
            startTime: '09:00',
            endTime: '10:30',
          ),
          ScheduleSlot(
            id: 's_os',
            courseId: 'CS304',
            dayIndex: 1,
            startTime: '09:30',
            endTime: '11:00',
          ),
        ],
      );
      const assessments = [
        Assessment(
          id: 'q1',
          courseId: 'SWE',
          courseName: 'Software Engineering',
          title: 'SE Quiz 1',
          type: AssessmentType.classQuiz,
          source: AssessmentSource.moodle,
          dateIso: '2027-03-15', // Monday
          startTime: '09:45',
          endTime: '10:15',
        ),
      ];

      final collisions = detector.detectClassCollisions(
        assessments: assessments,
        schedule: schedule,
        refDate: DateTime(2027, 3, 10),
      );
      expect(collisions.length, 1);
      expect(collisions.single.slotId, 's_os');
      expect(collisions.single.slotCourseName, 'Operating Systems');

      final afterCancel = detector.detectClassCollisions(
        assessments: assessments,
        schedule: schedule,
        refDate: DateTime(2027, 3, 10),
        exceptions: const [
          ScheduleException(
            id: 'ex1',
            slotId: 's_os',
            dateIso: '2027-03-15',
            kind: ScheduleExceptionKind.cancelled,
          ),
        ],
      );
      expect(afterCancel, isEmpty);
    });

    test('BackupService isolate export/inspect roundtrip preserves payload cleanly', () async {
      final db = InMemoryStore();
      await db.saveCourses(const [
        Course(id: 'CS312', name: 'Software Engineering'),
      ]);
      await db.upsertAssessments(const [
        Assessment(
          id: 'manual:1',
          courseId: 'CS312',
          courseName: 'Software Engineering',
          title: 'Project Demo',
          type: AssessmentType.assignment,
          source: AssessmentSource.manual,
          dateIso: '2027-04-02',
        ),
      ]);

      const service = BackupService();
      final plainJson = await service.exportPlainJson(db);
      final plainInspected = await service.inspectBytes(
        Uint8List.fromList(utf8.encode(plainJson)),
      );
      expect(plainInspected.preview.wasEncrypted, isFalse);
      expect(plainInspected.preview.courseCount, 1);
      expect(plainInspected.preview.assessmentCount, 1);

      final encrypted = await service.exportEncrypted(
        db,
        'correct-horse-battery',
        iterations: 1000,
      );
      final encInspected = await service.inspectBytes(
        encrypted,
        passphrase: 'correct-horse-battery',
      );
      expect(encInspected.preview.wasEncrypted, isTrue);
      expect(encInspected.payload.courses.single.id, 'CS312');
      expect(encInspected.payload.assessments.single.id, 'manual:1');
    });
  });
}
