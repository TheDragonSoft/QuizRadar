import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/ics_parser.dart';

void main() {
  const parser = IcsParser();
  const schedule = ScheduleData(
    courses: [
      Course(id: 'CS312', name: 'Database Systems'),
      Course(id: 'CS315', name: 'Operating Systems'),
    ],
  );

  test('UC-06.4–06.6: 10-fixture ICS Gold Corpus passes 100% with 0 fabricated fields', () {
    final files = Directory('test/fixtures/corpus/ics')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThanOrEqualTo(10));

    for (final file in files) {
      final fname = file.uri.pathSegments.last;
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final ics = data['ics'] as String;
      final importSlots = data['importRecurringSlots'] as bool? ?? false;
      final windowEnd = data['windowEndIso'] != null
          ? DateTime.parse(data['windowEndIso'] as String)
          : DateTime(2027, 6, 1);

      final res = parser.parseDetailed(
        ics,
        schedule: schedule,
        importRecurringSlots: importSlots,
        windowEnd: windowEnd,
      );
      final exp = data['expected'] as Map<String, dynamic>;

      expect(res.isValidCalendar, exp['isValidCalendar'], reason: '$fname isValidCalendar');
      if (exp.containsKey('assessmentCount')) {
        expect(res.assessments.length, exp['assessmentCount'], reason: '$fname assessmentCount');
      }
      if (exp.containsKey('minAssessments')) {
        expect(res.assessments.length, greaterThanOrEqualTo(exp['minAssessments'] as int), reason: fname);
      }
      if (exp.containsKey('maxAssessments')) {
        expect(res.assessments.length, lessThanOrEqualTo(exp['maxAssessments'] as int), reason: fname);
      }
      if (exp.containsKey('cancelledCount')) {
        expect(res.cancelledUids.length, exp['cancelledCount'], reason: '$fname cancelledCount');
      }
      if (exp.containsKey('recurringSlotCount')) {
        expect(res.recurringSlots.length, exp['recurringSlotCount'], reason: '$fname recurringSlotCount');
        // Verify opt-in safety: when importRecurringSlots == false, zero slots emitted
        final optOut = parser.parseDetailed(ics, schedule: schedule, importRecurringSlots: false);
        expect(optOut.recurringSlots, isEmpty, reason: '$fname opt-out must emit 0 slots');
      }
      if (exp.containsKey('expectedDayIndices')) {
        expect(
          res.recurringSlots.map((s) => s.dayIndex).toList(),
          exp['expectedDayIndices'],
          reason: '$fname dayIndices',
        );
      }
      if (exp.containsKey('excludedDateIso')) {
        expect(
          res.assessments.any((a) => a.dateIso == exp['excludedDateIso']),
          isFalse,
          reason: '$fname EXDATE must be excluded',
        );
      }
      if (res.assessments.isNotEmpty) {
        final first = res.assessments.first;
        if (exp.containsKey('firstCourseId')) {
          expect(first.courseId, exp['firstCourseId'], reason: '$fname firstCourseId');
        }
        if (exp.containsKey('firstTitle')) {
          expect(first.title, exp['firstTitle'], reason: '$fname firstTitle');
        }
        if (exp.containsKey('firstType')) {
          expect(first.type.name, exp['firstType'], reason: '$fname firstType');
        }
        if (exp.containsKey('firstRoom')) {
          expect(first.room, exp['firstRoom'], reason: '$fname firstRoom');
        }
        if (exp.containsKey('firstDateIso')) {
          expect(first.dateIso, exp['firstDateIso'], reason: '$fname firstDateIso');
        }
        if (exp.containsKey('firstStartTime')) {
          expect(first.startTime, exp['firstStartTime'], reason: '$fname firstStartTime');
        }
        if (exp.containsKey('firstEndTime')) {
          expect(first.endTime, exp['firstEndTime'], reason: '$fname firstEndTime');
        }
        if (exp['firstHasTime'] == true) {
          expect(first.startTime, isNotNull, reason: '$fname firstStartTime non-null');
        }
        if (exp.containsKey('expectedUtcIso')) {
          final expectedLocal = DateTime.parse(exp['expectedUtcIso'] as String).toLocal();
          final expectedDate =
              '${expectedLocal.year.toString().padLeft(4, '0')}-${expectedLocal.month.toString().padLeft(2, '0')}-${expectedLocal.day.toString().padLeft(2, '0')}';
          final expectedHm =
              '${expectedLocal.hour.toString().padLeft(2, '0')}:${expectedLocal.minute.toString().padLeft(2, '0')}';
          expect(first.dateIso, expectedDate, reason: '$fname TZID date');
          expect(first.startTime, expectedHm, reason: '$fname TZID time');
        }
        if (exp.containsKey('firstLifecycleState')) {
          expect(first.effectiveLifecycleState.name, exp['firstLifecycleState'], reason: fname);
        }
        if (exp.containsKey('provenanceContains')) {
          expect(first.provenanceNote ?? '', contains(exp['provenanceContains']), reason: fname);
        }
      }
    }
  });
}
