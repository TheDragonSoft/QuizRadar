import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/util/date_formatters.dart';
import 'package:quizradar/ui/schedule/schedule_lane_layout.dart';

void main() {
  group('Human date formatters (Honesty Doctrine)', () {
    final ref = DateTime(2026, 12, 24, 11, 30);

    test('formats valid dates cleanly and returns — for null or invalid', () {
      expect(formatHumanDate('2026-12-28', now: ref), 'Mon, Dec 28');
      expect(formatHumanDate('2027-01-05', now: ref), 'Tue, Jan 5, 2027');
      expect(formatHumanDate('2026-12-24', now: ref, useRelative: true), 'Today');
      expect(formatHumanDate('2026-12-25', now: ref, useRelative: true), 'Tomorrow');
      expect(formatHumanDate(null, now: ref), kUnknownDisplay);
      expect(formatHumanDate('not-a-date', now: ref), kUnknownDisplay);
      expect(formatHumanDate('2026-02-31', now: ref), kUnknownDisplay);
    });

    test('never fabricates missing time in formatHumanDateTime', () {
      expect(formatHumanDateTime('2026-12-28', '10:00', now: ref), 'Mon, Dec 28 · 10:00');
      expect(formatHumanDateTime('2026-12-28', null, now: ref), 'Mon, Dec 28');
      expect(formatHumanDateTime('2026-12-28', '   ', now: ref), 'Mon, Dec 28');
      expect(formatHumanDateTime(null, '10:00', now: ref), kUnknownDisplay);
    });

    test('formats countdown labels and local timestamps without UTC jargon', () {
      expect(formatCountdownLabel(0), 'Today');
      expect(formatCountdownLabel(1), 'Tomorrow');
      expect(formatCountdownLabel(3), 'In 3d');
      expect(formatCountdownLabel(3, compact: true), '3d');
      expect(formatCountdownLabel(-2), '2d ago');
      expect(formatCountdownLabel(null), kUnknownDisplay);
      expect(formatHumanTimestamp('2026-12-24T09:15:00Z', now: ref), isNot(contains('UTC')));
      expect(formatHumanTimestamp(null, now: ref), kUnknownDisplay);
    });
  });

  group('Connected-component interval lane layout (Schedule)', () {
    test('assigns single lane to non-overlapping intervals', () {
      final placed = computeConnectedLanes(const [
        ScheduleGridEntry(startMinutes: 540, endMinutes: 600, payload: 'A'),
        ScheduleGridEntry(startMinutes: 600, endMinutes: 690, payload: 'B'),
      ]);
      expect(placed, hasLength(2));
      expect(placed.every((p) => p.lane == 0 && p.laneCount == 1), isTrue);
    });

    test('handles transitive overlap chain (A overlaps B, B overlaps C, A does not overlap C)', () {
      final placed = computeConnectedLanes(const [
        ScheduleGridEntry(startMinutes: 600, endMinutes: 720, payload: 'A'),
        ScheduleGridEntry(startMinutes: 660, endMinutes: 780, payload: 'B'),
        ScheduleGridEntry(startMinutes: 720, endMinutes: 840, payload: 'C'),
      ]);
      final byId = {for (final p in placed) p.entry.payload: p};
      expect(byId['A']!.laneCount, 2);
      expect(byId['B']!.laneCount, 2);
      expect(byId['C']!.laneCount, 2);
      expect(byId['A']!.lane, 0);
      expect(byId['B']!.lane, 1);
      expect(byId['C']!.lane, 0);
    });

    test('assessmentVisualEndMinutes respects valid endTime and defaults to +60m visual height', () {
      const timed = Assessment(
        id: 'a1',
        title: 'Midterm',
        type: AssessmentType.midtermExam,
        source: AssessmentSource.moodle,
        startTime: '10:00',
        endTime: '11:30',
      );
      const startOnly = Assessment(
        id: 'a2',
        title: 'Quiz 1',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.gmail,
        startTime: '14:00',
      );
      const lateNight = Assessment(
        id: 'a3',
        title: 'Late Online Quiz',
        type: AssessmentType.onlineQuiz,
        source: AssessmentSource.moodle,
        startTime: '23:45',
        endTime: '23:55',
      );
      const lateEvent = CustomCalendarEvent(
        id: 'e1',
        title: 'Late Study Wrap',
        dateIso: '2026-12-24',
        startTime: '23:50',
        endTime: '23:59',
      );
      expect(assessmentVisualEndMinutes(timed), 690);
      expect(assessmentVisualEndMinutes(startOnly), 900);
      expect(assessmentVisualEndMinutes(lateNight), 1440);
      expect(customEventVisualEndMinutes(lateEvent), 1440);
    });

    test('parseStrictGridMinutes rejects null, blank, and malformed times so 00:00 is never fabricated', () {
      expect(parseStrictGridMinutes('09:30'), 570);
      expect(parseStrictGridMinutes('23:59'), 1439);
      expect(parseStrictGridMinutes(null), isNull);
      expect(parseStrictGridMinutes(''), isNull);
      expect(parseStrictGridMinutes('   '), isNull);
      expect(parseStrictGridMinutes('9:5'), isNull);
      expect(parseStrictGridMinutes('25:00'), isNull);
      expect(parseStrictGridMinutes('TBA'), isNull);
    });
  });
}
