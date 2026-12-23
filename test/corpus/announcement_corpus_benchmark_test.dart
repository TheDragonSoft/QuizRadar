import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';

ScheduleData _corpusSchedule() => const ScheduleData(
  semester: 'Spring 2027',
  courses: [
    Course(
      id: 'CS312',
      name: 'Software Engineering',
      aliases: ['SE', 'SWE'],
      studentSection: 'Group B',
      instructorEmail: 'layla@uni.edu',
    ),
    Course(
      id: 'CS304',
      name: 'Operating Systems',
      aliases: ['OS'],
      instructorEmail: 'karim@uni.edu',
    ),
    Course(
      id: 'MATH201',
      name: 'Linear Algebra',
      aliases: ['LA'],
      instructorEmail: 'sami@uni.edu',
    ),
  ],
  slots: [
    ScheduleSlot(id: 's1', courseId: 'CS312', dayIndex: 2, startTime: '09:00', endTime: '10:30', room: 'B204', slotType: 'Lecture'),
    ScheduleSlot(id: 's2', courseId: 'CS312', dayIndex: 2, startTime: '14:00', endTime: '16:00', room: 'Lab 2', slotType: 'Lab', group: 'Group B'),
    ScheduleSlot(id: 's3', courseId: 'CS304', dayIndex: 3, startTime: '13:00', endTime: '14:30', room: 'C101', slotType: 'Lecture'),
    // Intentionally ambiguous two Thursday slots for MATH201 (INV-01 test)
    ScheduleSlot(id: 's4', courseId: 'MATH201', dayIndex: 4, startTime: '09:00', endTime: '10:30', room: 'A101', slotType: 'Lecture'),
    ScheduleSlot(id: 's5', courseId: 'MATH201', dayIndex: 4, startTime: '13:00', endTime: '14:30', room: 'A202', slotType: 'Lecture'),
  ],
);

void main() {
  const parser = AnnouncementParser();
  final schedule = _corpusSchedule();

  test('UC-08.1 & UC-08.2: 20-fixture Announcement Gold Corpus achieves >= 95% accuracy with 0 fabricated fields', () {
    final files = Directory('test/fixtures/corpus/announcements')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThanOrEqualTo(20));

    var passed = 0;
    var fabricatedFields = 0;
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
            source: AssessmentSource.fromString(em['source'] as String?),
          ),
        ],
        schedule: schedule,
        refDate: DateTime.parse(data['ref_date'] as String),
        preferDayFirst: data['prefer_day_first'] as bool? ?? true,
      );

      var ok = true;
      if (res.assessments.length != exp['count']) {
        ok = false;
        failures.add('$name: expected count=${exp['count']}, got ${res.assessments.length}');
      }
      if (exp.containsKey('suppressed') && res.stats.skippedOtherSection != exp['suppressed']) {
        ok = false;
        failures.add('$name: expected suppressed=${exp['suppressed']}, got ${res.stats.skippedOtherSection}');
      }
      if (exp.containsKey('proposals')) {
        if (res.proposals.length != exp['proposals']) {
          ok = false;
          failures.add('$name: expected proposals=${exp['proposals']}, got ${res.proposals.length}');
        } else if (res.proposals.isNotEmpty) {
          final p = res.proposals.single;
          if (exp['proposalKind'] != null && p.kind.name != exp['proposalKind']) {
            ok = false;
            failures.add('$name: proposalKind=${p.kind.name}');
          }
          if (exp['proposalDateIso'] != null && p.dateIso != exp['proposalDateIso']) {
            ok = false;
            failures.add('$name: proposalDateIso=${p.dateIso}');
          }
          if (exp['proposalNewRoom'] != null && p.newRoom != exp['proposalNewRoom']) {
            ok = false;
            failures.add('$name: proposalNewRoom=${p.newRoom}');
          }
        }
      }
      if (res.assessments.isNotEmpty && exp['count'] == 1) {
        final got = res.assessments.single;
        // INV-02: inferred item must carry non-empty provenanceNote
        if (!got.satisfiesProvenanceInvariant) {
          ok = false;
          failures.add('$name: violated INV-02 provenanceNote');
        }
        if (exp.containsKey('courseId') && got.courseId != exp['courseId']) {
          ok = false;
          failures.add('$name: courseId expected ${exp['courseId']}, got ${got.courseId}');
        }
        if (exp.containsKey('type') && got.type.name != exp['type']) {
          ok = false;
          failures.add('$name: type expected ${exp['type']}, got ${got.type.name}');
        }
        if (exp.containsKey('dateIso')) {
          if (exp['dateIso'] == null && got.dateIso != null) fabricatedFields++;
          if (got.dateIso != exp['dateIso']) {
            ok = false;
            failures.add('$name: dateIso expected ${exp['dateIso']}, got ${got.dateIso}');
          }
        }
        if (exp.containsKey('startTime')) {
          if (exp['startTime'] == null && got.startTime != null) fabricatedFields++;
          if (got.startTime != exp['startTime']) {
            ok = false;
            failures.add('$name: startTime expected ${exp['startTime']}, got ${got.startTime}');
          }
        }
        if (exp.containsKey('room')) {
          if (exp['room'] == null && got.room != null) fabricatedFields++;
          if (got.room != exp['room']) {
            ok = false;
            failures.add('$name: room expected ${exp['room']}, got ${got.room}');
          }
        }
        if (exp['provenanceContains'] != null &&
            !(got.provenanceNote ?? '').contains(exp['provenanceContains'] as String)) {
          ok = false;
          failures.add('$name: provenanceNote missing ${exp['provenanceContains']}');
        }
        if (exp['hasWarning'] == true && got.warnings.isEmpty) {
          ok = false;
          failures.add('$name: expected warning');
        }
      }
      if (ok) passed++;
    }

    expect(fabricatedFields, 0, reason: 'INV-01 zero fabricated fields violated');
    final accuracy = passed / files.length;
    expect(accuracy, greaterThanOrEqualTo(0.95), reason: 'Failures: $failures');
  });
}
