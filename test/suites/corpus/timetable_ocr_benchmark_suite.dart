import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/timetable_ocr_parser.dart';
import 'package:quizradar/core/ai/vision_extractor.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/offline_ocr.dart';

class _ResponseStubOcr extends OfflineOcrService {
  const _ResponseStubOcr(this.response);
  final OcrExtractionResponse response;
  @override bool get isSupported => true;
  @override String get platformModelLabel => 'Offline text reader (Android)';
  @override
  Future<OcrExtractionResponse> extractDocument(
    Uint8List imageBytes, {
    String extension = 'png',
    OcrImageTransform transform = OcrImageTransform.identity,
  }) async => response;
}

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

  test('UC-07.1: 2D column-day weekly grid with AM/PM times, broad rooms & Moodle subject matching', () {
    const knownCourses = [
      Course(id: 'CS312', name: 'Database Systems'),
      Course(id: 'CS315', name: 'Operating Systems'),
    ];
    final boxes = <OcrWordBox>[
      // Top day headers
      const OcrWordBox(x: 0.25, y: 0.08, w: 0.14, h: 0.04, text: 'Sunday'),
      const OcrWordBox(x: 0.50, y: 0.08, w: 0.14, h: 0.04, text: 'Tuesday'),
      const OcrWordBox(x: 0.75, y: 0.08, w: 0.14, h: 0.04, text: 'Thursday'),
      // Row 1 time axis (12-hour AM/PM)
      const OcrWordBox(x: 0.02, y: 0.24, w: 0.16, h: 0.04, text: '8:30 AM - 10:00 AM'),
      // Sunday cell: printed with course code + Hall A
      const OcrWordBox(x: 0.25, y: 0.22, w: 0.12, h: 0.03, text: 'CS-312'),
      const OcrWordBox(x: 0.25, y: 0.26, w: 0.12, h: 0.03, text: 'Hall A'),
      // Tuesday cell: printed by full Moodle subject name ONLY (no course code) + Online
      const OcrWordBox(x: 0.50, y: 0.22, w: 0.16, h: 0.03, text: 'Operating'),
      const OcrWordBox(x: 0.50, y: 0.26, w: 0.16, h: 0.03, text: 'Systems Online'),
      // Row 2 time axis (PM)
      const OcrWordBox(x: 0.02, y: 0.48, w: 0.16, h: 0.04, text: '1:00 PM - 2:30 PM'),
      // Thursday cell: Lab 3
      const OcrWordBox(x: 0.75, y: 0.46, w: 0.14, h: 0.03, text: 'CS312 Lab 3'),
    ];

    final draft = TimetableOcrParser.parseDocumentPassesDraft(
      [OcrPassDocument(rows: const ['Sunday Tuesday Thursday'], boxes: boxes)],
      knownCourses: knownCourses,
    );

    expect(draft.slots.length, 3);
    final sun = draft.slots.firstWhere((s) => s.slot.dayIndex == 0);
    expect(sun.slot.courseId, 'CS312');
    expect(sun.slot.startTime, '08:30');
    expect(sun.slot.endTime, '10:00');
    expect(sun.slot.room, 'Hall A');

    final tue = draft.slots.firstWhere((s) => s.slot.dayIndex == 2);
    expect(tue.slot.courseId, 'CS315');
    expect(tue.slot.room, 'Online');
    expect(tue.reasons, contains(OcrReviewReason.matchedCourseByName));

    final thu = draft.slots.firstWhere((s) => s.slot.dayIndex == 4);
    expect(thu.slot.startTime, '13:00');
    expect(thu.slot.endTime, '14:30');
    expect(thu.slot.room, 'Lab 3');
  });

  test('UC-07.1: 2D grid with single start times flags inferredEndTime & wrapped mobile rows merge cleanly', () {
    final boxes = <OcrWordBox>[
      const OcrWordBox(x: 0.30, y: 0.08, w: 0.14, h: 0.04, text: 'Monday'),
      const OcrWordBox(x: 0.60, y: 0.08, w: 0.14, h: 0.04, text: 'Wednesday'),
      const OcrWordBox(x: 0.03, y: 0.25, w: 0.12, h: 0.04, text: '09:00'),
      const OcrWordBox(x: 0.30, y: 0.25, w: 0.16, h: 0.04, text: 'CS312 Room 204'),
      const OcrWordBox(x: 0.03, y: 0.45, w: 0.12, h: 0.04, text: '10:30'),
    ];
    final gridDraft = TimetableOcrParser.parseDocumentPassesDraft(
      [OcrPassDocument(rows: const [], boxes: boxes)],
    );
    expect(gridDraft.slots.length, 1);
    expect(gridDraft.slots.first.slot.startTime, '09:00');
    expect(gridDraft.slots.first.slot.endTime, '10:30');
    expect(gridDraft.slots.first.reasons, contains(OcrReviewReason.inferredEndTime));

    // Wrapped narrow mobile rows (time on line 1, course & room on line 2)
    final wrapped = TimetableOcrParser.parseMultiPassDraft([
      [
        'CS312 Database Systems',
        'Sunday 09:00 to 10:30',
        'CS312 Hall B Lecture',
      ],
    ]);
    expect(wrapped.slots.length, 1);
    expect(wrapped.slots.first.slot.courseId, 'CS312');
    expect(wrapped.slots.first.slot.room, 'Hall B');
  });

  test('UC-07.1: VisionExtractor surfaces canonical error codes and detectedLines for diagnostics', () async {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0]);

    final noText = VisionExtractor(
      offlineOcr: const _ResponseStubOcr(OcrExtractionResponse(ok: true)),
    );
    await expectLater(
      noText.extractOfflineOcrOnly(bytes: png, mimeType: 'image/png'),
      throwsA(isA<TimetableExtractionException>().having((e) => e.code, 'code', 'no_text_detected')),
    );

    final unparsed = VisionExtractor(
      offlineOcr: const _ResponseStubOcr(
        OcrExtractionResponse(
          ok: true,
          passes: [OcrPassDocument(rows: ['Header Only', 'Welcome Student'])],
        ),
      ),
    );
    await expectLater(
      unparsed.extractOfflineOcrOnly(bytes: png, mimeType: 'image/png'),
      throwsA(
        isA<TimetableExtractionException>()
            .having((e) => e.code, 'code', 'grid_unparsed')
            .having((e) => e.detectedLines, 'detectedLines', ['Header Only', 'Welcome Student']),
      ),
    );

    final timedOut = VisionExtractor(
      offlineOcr: const _ResponseStubOcr(OcrExtractionResponse(ok: false, errorCode: 'timeout')),
    );
    await expectLater(
      timedOut.extractOfflineOcrOnly(bytes: png, mimeType: 'image/png'),
      throwsA(isA<TimetableExtractionException>().having((e) => e.code, 'code', 'timeout')),
    );
  });
}
