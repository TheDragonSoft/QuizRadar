import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/timetable_ocr_parser.dart';
import 'package:quizradar/core/models/models.dart';

void main() {
  test('UC-07.1–07.3: 10-fixture Timetable OCR Gold Corpus passes 100% with 0 fabricated rooms', () {
    final files = Directory('test/fixtures/corpus/timetables')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThanOrEqualTo(10));

    for (final file in files) {
      final fname = file.uri.pathSegments.last;
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final passes = (data['passes'] as List<dynamic>)
          .map((p) => (p as List<dynamic>).map((e) => e.toString()).toList())
          .toList();

      final draft = TimetableOcrParser.parseMultiPassDraft(passes);
      final overlaps = draft.detectOverlaps();
      final exp = data['expected'] as Map<String, dynamic>;

      expect(draft.courses.length, exp['courseCount'], reason: '$fname courseCount');
      expect(draft.slots.length, exp['slotCount'], reason: '$fname slotCount');

      if (exp.containsKey('highConfidenceCount')) {
        expect(draft.verifiedSlots.length, exp['highConfidenceCount'], reason: '$fname highConfidenceCount');
      }
      if (exp.containsKey('needsReviewCount')) {
        expect(draft.reviewSlots.length, exp['needsReviewCount'], reason: '$fname needsReviewCount');
      }
      if (exp.containsKey('overlapCount')) {
        expect(overlaps.length, exp['overlapCount'], reason: '$fname overlapCount');
      }
      if (exp['allRoomsNull'] == true) {
        expect(draft.slots.every((s) => s.slot.room == null), isTrue, reason: '$fname no fabricated rooms');
      }
      if (exp.containsKey('expectedReason')) {
        final reasonName = exp['expectedReason'] as String;
        expect(
          draft.slots.any((s) => s.reasons.any((r) => r.name == reasonName)),
          isTrue,
          reason: '$fname missing reason $reasonName',
        );
      }
      if (exp['hasWeekA'] == true) {
        expect(draft.slots.any((s) => s.slot.weekParity == WeekParity.weekA), isTrue, reason: fname);
      }
      if (exp['hasWeekB'] == true) {
        expect(draft.slots.any((s) => s.slot.weekParity == WeekParity.weekB), isTrue, reason: fname);
      }
      if (draft.slots.isNotEmpty) {
        final first = draft.slots.first.slot;
        if (exp.containsKey('firstCourseId')) {
          expect(first.courseId, exp['firstCourseId'], reason: '$fname firstCourseId');
        }
        if (exp.containsKey('firstDayIndex')) {
          expect(first.dayIndex, exp['firstDayIndex'], reason: '$fname firstDayIndex');
        }
        if (exp.containsKey('firstStartTime')) {
          expect(first.startTime, exp['firstStartTime'], reason: '$fname firstStartTime');
        }
        if (exp.containsKey('firstEndTime')) {
          expect(first.endTime, exp['firstEndTime'], reason: '$fname firstEndTime');
        }
        if (exp.containsKey('firstRoom')) {
          expect(first.room, exp['firstRoom'], reason: '$fname firstRoom');
        }
      }
      if (draft.slots.length >= 2 && exp.containsKey('secondDayIndex')) {
        expect(draft.slots[1].slot.dayIndex, exp['secondDayIndex'], reason: '$fname secondDayIndex');
      }
    }
  });
}
