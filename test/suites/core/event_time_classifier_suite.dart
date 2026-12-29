import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/day_agenda_builder.dart';
import 'package:quizradar/core/plan/event_time_classifier.dart';
import 'package:quizradar/core/plan/schedule_resolver.dart';
import 'package:quizradar/core/util/date_formatters.dart';

Assessment _mkAssessment({
  String id = 'a1',
  String title = 'Item',
  AssessmentType type = AssessmentType.assignment,
  String? dateIso = '2026-12-30',
  String? startTime,
  String? endTime,
}) => Assessment(
  id: id,
  title: title,
  type: type,
  source: AssessmentSource.moodle,
  dateIso: dateIso,
  startTime: startTime,
  endTime: endTime,
);

void main() {
  group('EventTimeKind classification', () {
    test('undated for null, blank, or invalid calendar dates', () {
      expect(classifyAssessmentTime(_mkAssessment(dateIso: null)), EventTimeKind.undated);
      expect(classifyAssessmentTime(_mkAssessment(dateIso: '')), EventTimeKind.undated);
      expect(classifyAssessmentTime(_mkAssessment(dateIso: '2026-02-30')), EventTimeKind.undated);
      expect(
        classifyCustomEventTime(const CustomCalendarEvent(id: 'e1', title: 'Bad', dateIso: 'bad')),
        EventTimeKind.undated,
      );
      expect(formatAssessmentTimeBadge(_mkAssessment(dateIso: null)), 'Date TBA');
    });

    test('timeTba for dated assessment without startTime (never All day)', () {
      final a = _mkAssessment(type: AssessmentType.midtermExam, startTime: null);
      expect(classifyAssessmentTime(a), EventTimeKind.timeTba);
      expect(formatAssessmentTimeBadge(a), 'Time TBA');
    });

    test('allDay for dated custom event without startTime (even if endTime is stray)', () {
      const ev = CustomCalendarEvent(
        id: 'e1',
        title: 'Study day',
        dateIso: '2026-12-30',
        startTime: null,
        endTime: '16:00',
      );
      expect(classifyCustomEventTime(ev), EventTimeKind.allDay);
      expect(formatCustomEventTimeBadge(ev), 'All day');
    });

    test('dayDeadline for 23:55-23:59 on any type without valid endTime > start', () {
      for (final type in AssessmentType.values) {
        final a = _mkAssessment(type: type, startTime: '23:59');
        expect(classifyAssessmentTime(a), EventTimeKind.dayDeadline, reason: type.name);
        expect(formatAssessmentTimeBadge(a), 'Due 23:59');
      }
      final at2355 = _mkAssessment(type: AssessmentType.onlineQuiz, startTime: '23:55');
      expect(classifyAssessmentTime(at2355), EventTimeKind.dayDeadline);
      expect(formatAssessmentTimeBadge(at2355), 'Due 23:55');
    });

    test('dayDeadline for 00:00 on assignment/onlineQuiz/labAssessment, timedBlock for exams', () {
      for (final t in [AssessmentType.assignment, AssessmentType.onlineQuiz, AssessmentType.labAssessment]) {
        final a = _mkAssessment(type: t, startTime: '00:00');
        expect(classifyAssessmentTime(a), EventTimeKind.dayDeadline);
        expect(formatAssessmentTimeBadge(a), 'Due 00:00');
      }
      for (final t in [AssessmentType.midtermExam, AssessmentType.finalExam, AssessmentType.classQuiz]) {
        final a = _mkAssessment(type: t, startTime: '00:00');
        expect(classifyAssessmentTime(a), EventTimeKind.timedBlock);
        expect(formatAssessmentTimeBadge(a), '00:00');
      }
    });

    test('timedBlock for explicit start+end windows including late-night windows', () {
      final a = _mkAssessment(type: AssessmentType.onlineQuiz, startTime: '23:55', endTime: '23:59');
      expect(classifyAssessmentTime(a), EventTimeKind.timedBlock);
      expect(formatAssessmentTimeBadge(a), '23:55–23:59');

      final b = _mkAssessment(type: AssessmentType.midtermExam, startTime: '10:00', endTime: '12:00');
      expect(classifyAssessmentTime(b), EventTimeKind.timedBlock);
      expect(formatAssessmentTimeBadge(b), '10:00–12:00');

      final c = _mkAssessment(type: AssessmentType.classQuiz, startTime: '13:00');
      expect(classifyAssessmentTime(c), EventTimeKind.timedBlock);
      expect(formatAssessmentTimeBadge(c), '13:00');
    });

    test('boundary cases: 23:54 timed, malformed times never fabricate 00:00, inverted endTime ignored, leap years', () {
      // 23:54 is just below the 23:55 cutoff -> stays timedBlock
      final at2354 = _mkAssessment(type: AssessmentType.assignment, startTime: '23:54');
      expect(classifyAssessmentTime(at2354), EventTimeKind.timedBlock);
      expect(formatAssessmentTimeBadge(at2354), '23:54');

      // Malformed startTime strings -> timeTba / allDay, never 00:00
      for (final bad in ['25:00', '9:5', 'noon', '12:60', '   ']) {
        final a = _mkAssessment(type: AssessmentType.classQuiz, startTime: bad);
        expect(classifyAssessmentTime(a), EventTimeKind.timeTba, reason: bad);
        expect(formatAssessmentTimeBadge(a), 'Time TBA', reason: bad);

        final ev = CustomCalendarEvent(id: 'e_$bad', title: 'Bad', dateIso: '2026-12-30', startTime: bad);
        expect(classifyCustomEventTime(ev), EventTimeKind.allDay, reason: bad);
        expect(formatCustomEventTimeBadge(ev), 'All day', reason: bad);
      }

      // Equal or inverted endTime <= startTime ignored cleanly
      final equalCutoff = _mkAssessment(type: AssessmentType.assignment, startTime: '23:59', endTime: '23:59');
      expect(classifyAssessmentTime(equalCutoff), EventTimeKind.dayDeadline);
      expect(formatAssessmentTimeBadge(equalCutoff), 'Due 23:59');

      final inverted = _mkAssessment(type: AssessmentType.midtermExam, startTime: '14:00', endTime: '13:00');
      expect(classifyAssessmentTime(inverted), EventTimeKind.timedBlock);
      expect(formatAssessmentTimeBadge(inverted), '14:00');

      const invertedEv = CustomCalendarEvent(id: 'e_inv', title: 'Meet', dateIso: '2026-12-30', startTime: '14:00', endTime: '13:00');
      expect(formatCustomEventTimeBadge(invertedEv), '14:00');

      // Leap year validation
      expect(isValidIsoDate('2028-02-29'), isTrue);
      expect(isValidIsoDate('2026-02-29'), isFalse);
      expect(classifyAssessmentTime(_mkAssessment(dateIso: '2028-02-29', startTime: '10:00')), EventTimeKind.timedBlock);
      expect(classifyAssessmentTime(_mkAssessment(dateIso: '2026-02-29', startTime: '10:00')), EventTimeKind.undated);
    });
  });

  group('DayAgendaBuilder chronological merge & grouping', () {
    test('separates allDayAndDeadlines (dayDeadline -> timeTba -> allDay) and sorts timed chronologically', () {
      const sessionLate = ResolvedClassSession(
        id: 's1',
        courseId: 'CS1',
        courseName: 'Algorithms',
        colorHex: '#2563EB',
        dateIso: '2026-12-30',
        startTime: '16:00',
        endTime: '17:30',
      );
      final examEarly = _mkAssessment(
        id: 'ex1',
        title: 'Morning Quiz',
        type: AssessmentType.classQuiz,
        startTime: '09:00',
      );
      final deadline = _mkAssessment(
        id: 'hw1',
        title: 'Assignment 3',
        type: AssessmentType.assignment,
        startTime: '23:59',
      );
      final tbaExam = _mkAssessment(
        id: 'tba1',
        title: 'Oral Defense',
        type: AssessmentType.midtermExam,
        startTime: null,
      );
      final undated = _mkAssessment(id: 'u1', title: 'Undated', dateIso: null);
      const personalAllDay = CustomCalendarEvent(
        id: 'ev1',
        title: 'Career Fair',
        dateIso: '2026-12-30',
      );
      const personalTimed = CustomCalendarEvent(
        id: 'ev2',
        title: 'Study Group',
        dateIso: '2026-12-30',
        startTime: '12:00',
        endTime: '13:00',
      );

      final agenda = buildDayAgenda(
        sessions: [sessionLate],
        assessments: [examEarly, deadline, tbaExam, undated],
        customEvents: const [personalAllDay, personalTimed],
      );

      expect(agenda.allDayAndDeadlines.length, 3);
      expect(agenda.allDayAndDeadlines[0].timeKind, EventTimeKind.dayDeadline);
      expect(agenda.allDayAndDeadlines[1].timeKind, EventTimeKind.timeTba);
      expect(agenda.allDayAndDeadlines[2].timeKind, EventTimeKind.allDay);

      expect(agenda.timedItems.length, 3);
      expect(agenda.timedItems[0], isA<DayAgendaAssessment>()); // 09:00
      expect(agenda.timedItems[1], isA<DayAgendaCustomEvent>()); // 12:00
      expect(agenda.timedItems[2], isA<DayAgendaSession>()); // 16:00
    });
  });

  group('formatInlineCardMeta', () {
    test('drops null, blank, and em-dash placeholders cleanly', () {
      expect(formatInlineCardMeta(['Wed, Dec 30', 'Due 23:59', '—']), 'Wed, Dec 30 · Due 23:59');
      expect(formatInlineCardMeta(['—', null, '  ', '—']), '');
      expect(formatInlineCardMeta(['Sat, Dec 26', '10:00', 'Room C203']), 'Sat, Dec 26 · 10:00 · Room C203');
    });
  });
}
