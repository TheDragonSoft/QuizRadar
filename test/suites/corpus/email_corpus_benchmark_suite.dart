import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';

ScheduleData _emailSchedule() => const ScheduleData(
  semester: 'Spring 2027',
  courses: [
    Course(id: 'CS312', name: 'Software Engineering', aliases: ['SE', 'SWE'], instructorEmail: 'layla@uni.edu'),
    Course(id: 'CS304', name: 'Operating Systems', aliases: ['OS'], instructorEmail: 'karim@uni.edu'),
  ],
  slots: [
    ScheduleSlot(id: 's1', courseId: 'CS312', dayIndex: 2, startTime: '09:00', endTime: '10:30', room: 'B204', slotType: 'Lecture'),
    ScheduleSlot(id: 's2', courseId: 'CS304', dayIndex: 3, startTime: '13:00', endTime: '14:30', room: 'C101', slotType: 'Lecture'),
  ],
);

void main() {
  const parser = AnnouncementParser();
  final schedule = _emailSchedule();

  test('UC-06.3 & UC-08.1: 15-fixture Email Gold Corpus achieves >= 95% accuracy with 0 fabricated fields', () {
    final files = Directory('test/fixtures/corpus/emails')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThanOrEqualTo(15));

    var passed = 0;
    var fabricated = 0;
    final failures = <String>[];

    for (final file in files) {
      final name = file.uri.pathSegments.last;
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final em = data['email'] as Map<String, dynamic>;
      final exp = data['expected'] as Map<String, dynamic>;
      final res = parser.parseBatch(
        [
          RawEmail(
            id: em['id'] as String,
            subject: em['subject'] as String,
            from: em['from'] as String,
            date: em['date'] as String,
            body: em['body'] as String,
          ),
        ],
        schedule: schedule,
        refDate: DateTime.parse(data['ref_date'] as String),
      );

      var ok = true;
      if (res.assessments.length != exp['count']) {
        ok = false;
        failures.add('$name: expected count=${exp['count']}, got ${res.assessments.length}');
      }
      if (exp.containsKey('skippedStale') && res.stats.skippedStale != exp['skippedStale']) {
        ok = false;
        failures.add('$name: skippedStale=${res.stats.skippedStale}');
      }
      if (res.assessments.isNotEmpty && exp['count'] == 1) {
        final got = res.assessments.single;
        if (exp.containsKey('courseId') && got.courseId != exp['courseId']) {
          ok = false;
          failures.add('$name: courseId=${got.courseId}');
        }
        if (exp.containsKey('type') && got.type.name != exp['type']) {
          ok = false;
          failures.add('$name: type=${got.type.name}');
        }
        if (exp.containsKey('dateIso')) {
          if (exp['dateIso'] == null && got.dateIso != null) fabricated++;
          if (got.dateIso != exp['dateIso']) {
            ok = false;
            failures.add('$name: dateIso=${got.dateIso}');
          }
        }
        if (exp.containsKey('startTime')) {
          if (exp['startTime'] == null && got.startTime != null) fabricated++;
          if (got.startTime != exp['startTime']) {
            ok = false;
            failures.add('$name: startTime=${got.startTime}');
          }
        }
        if (exp.containsKey('room')) {
          if (exp['room'] == null && got.room != null) fabricated++;
          if (got.room != exp['room']) {
            ok = false;
            failures.add('$name: room=${got.room}');
          }
        }
        if (exp['hasWarning'] == true && got.warnings.isEmpty) {
          ok = false;
          failures.add('$name: missing warning');
        }
      }
      if (ok) passed++;
    }

    expect(fabricated, 0, reason: 'INV-01 zero fabricated fields violated');
    expect(passed / files.length, greaterThanOrEqualTo(0.95), reason: 'Failures: $failures');
  });
}
