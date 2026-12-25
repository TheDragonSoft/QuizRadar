import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/core/parse/ics_parser.dart';

void main() {
  late ScheduleData schedule;
  const parser = AnnouncementParser();

  setUpAll(() {
    final raw = File('test/fixtures/schedule/schedule.json').readAsStringSync();
    schedule = ScheduleData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  });

  group('24 Golden Email Fixtures (ported from v5)', () {
    final fixtureFiles = Directory('test/fixtures/email')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    test('all 24 fixtures exist', () {
      expect(fixtureFiles.length, 24);
    });

    for (final file in fixtureFiles) {
      final name = file.uri.pathSegments.last;
      test(name, () {
        final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final refDate = DateTime.parse(data['ref_date'] as String);
        final emails = (data['emails'] as List<dynamic>).map((raw) {
          final m = raw as Map<String, dynamic>;
          return RawEmail(
            id: m['id'] as String,
            subject: m['subject'] as String,
            from: m['from'] as String,
            date: m['date'] as String,
            body: m['body'] as String,
            snippet: m['snippet'] as String?,
          );
        }).toList();

        final result = parser.parseBatch(
          emails,
          schedule: schedule,
          refDate: refDate,
        );

        final exp = data['expected'] as Map<String, dynamic>;
        final expStats = exp['stats'] as Map<String, dynamic>;
        expect(result.stats.scanned, expStats['scanned'], reason: '$name scanned');
        expect(result.stats.candidates, expStats['candidates'], reason: '$name candidates');
        expect(result.stats.parsed, expStats['parsed'], reason: '$name parsed');
        expect(
          result.stats.skippedDuplicates,
          expStats['skipped_duplicates'],
          reason: '$name skipped_duplicates',
        );
        if (expStats.containsKey('skipped_stale')) {
          expect(result.stats.skippedStale, expStats['skipped_stale']);
        }

        final expItems = (exp['items'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
        expect(result.assessments.length, expItems.length, reason: '$name items len');

        for (var i = 0; i < expItems.length; i++) {
          final got = result.assessments[i];
          final want = expItems[i];
          expect(got.id, want['id'], reason: '$name[$i] id');
          if (want.containsKey('course')) {
            expect(got.courseId, want['course'], reason: '$name[$i] course');
          }
          if (want.containsKey('title')) {
            expect(got.title, want['title'], reason: '$name[$i] title');
          }
          if (want.containsKey('type')) {
            expect(got.type.label, want['type'], reason: '$name[$i] type');
          }
          if (want.containsKey('date')) {
            expect(got.dateIso, want['date'], reason: '$name[$i] date');
          }
          if (want.containsKey('start_time')) {
            expect(got.startTime, want['start_time'], reason: '$name[$i] start_time');
          }
          if (want.containsKey('end_time')) {
            expect(got.endTime, want['end_time'], reason: '$name[$i] end_time');
          }
          if (want.containsKey('room')) {
            expect(got.room, want['room'], reason: '$name[$i] room');
          }
          if (want.containsKey('url')) {
            expect(got.sourceUrl, want['url'], reason: '$name[$i] url');
          }
          if (want.containsKey('warning_count')) {
            expect(got.warnings.length, want['warning_count'], reason: '$name[$i] warnings');
          }
          if (want.containsKey('topics')) {
            expect(got.topics, want['topics'], reason: '$name[$i] topics');
          }
        }
      });
    }
  });

  group('ICS parser & exporter', () {
    test('parses moodle-export.ics and round-trips export', () {
      const icsParser = IcsParser();
      final content = File('test/fixtures/ics/moodle-export.ics').readAsStringSync();
      final parsed = icsParser.parse(content, schedule: schedule);
      expect(parsed, isNotEmpty);

      final exported = icsParser.export(parsed);
      expect(exported, contains('BEGIN:VCALENDAR'));
      expect(exported, contains('BEGIN:VEVENT'));
    });
  });
}
