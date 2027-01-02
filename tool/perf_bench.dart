import 'dart:convert';
import 'dart:io';

import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/core/plan/conflict_detector.dart';
import 'package:quizradar/core/reconcile/reconciliation_engine.dart';

const int _warmupRuns = 3;
const int _sampleRuns = 15;

typedef _ParserFixture = ({RawEmail email, DateTime refDate, bool preferDayFirst});

typedef _ReconcileCase = ({
  Assessment candidate,
  AssessmentEvidence incomingEvidence,
  List<Assessment> existingAssessments,
  List<AssessmentEvidence> existingEvidence,
  Map<String, AssessmentOverride> overrides,
  Set<String> splitExclusions,
});

ScheduleData _parserSchedule() => const ScheduleData(
  semester: 'Spring 2027',
  courses: [
    Course(id: 'CS312', name: 'Software Engineering', aliases: ['SE', 'SWE'], studentSection: 'Group B', instructorEmail: 'layla@uni.edu'),
    Course(id: 'CS304', name: 'Operating Systems', aliases: ['OS'], instructorEmail: 'karim@uni.edu'),
    Course(id: 'MATH201', name: 'Linear Algebra', aliases: ['LA'], instructorEmail: 'sami@uni.edu'),
  ],
  slots: [
    ScheduleSlot(id: 's1', courseId: 'CS312', dayIndex: 2, startTime: '09:00', endTime: '10:30', room: 'B204', slotType: 'Lecture'),
    ScheduleSlot(id: 's2', courseId: 'CS312', dayIndex: 2, startTime: '14:00', endTime: '16:00', room: 'Lab 2', slotType: 'Lab', group: 'Group B'),
    ScheduleSlot(id: 's3', courseId: 'CS304', dayIndex: 3, startTime: '13:00', endTime: '14:30', room: 'C101', slotType: 'Lecture'),
    ScheduleSlot(id: 's4', courseId: 'MATH201', dayIndex: 4, startTime: '09:00', endTime: '10:30', room: 'A101', slotType: 'Lecture'),
    ScheduleSlot(id: 's5', courseId: 'MATH201', dayIndex: 4, startTime: '13:00', endTime: '14:30', room: 'A202', slotType: 'Lecture'),
  ],
);

List<File> _sortedJsonFiles(String dirPath) => Directory(dirPath)
    .listSync()
    .whereType<File>()
    .where((f) => f.path.endsWith('.json'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

List<_ParserFixture> _loadParserFixtures() {
  final fixtures = <_ParserFixture>[];
  for (final dir in const ['test/fixtures/corpus/announcements', 'test/fixtures/corpus/emails']) {
    for (final file in _sortedJsonFiles(dir)) {
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final em = data['email'] as Map<String, dynamic>;
      fixtures.add((
        email: RawEmail(
          id: em['id'] as String,
          subject: em['subject'] as String,
          from: em['from'] as String,
          date: em['date'] as String,
          body: em['body'] as String,
          source: AssessmentSource.fromString(em['source'] as String?),
        ),
        refDate: DateTime.parse(data['ref_date'] as String),
        preferDayFirst: data['prefer_day_first'] as bool? ?? true,
      ));
    }
  }
  return fixtures;
}

List<_ReconcileCase> _loadReconcileCases() {
  final cases = <_ReconcileCase>[];
  for (final file in _sortedJsonFiles('test/fixtures/corpus/reconciliation')) {
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final rawOverrides = data['overrides'] as Map<String, dynamic>? ?? const {};
    cases.add((
      candidate: Assessment.fromJson(data['incoming'] as Map<String, dynamic>),
      incomingEvidence: AssessmentEvidence.fromJson(data['incomingEvidence'] as Map<String, dynamic>),
      existingAssessments: (data['existing'] as List<dynamic>).map((e) => Assessment.fromJson(e as Map<String, dynamic>)).toList(),
      existingEvidence: (data['existingEvidence'] as List<dynamic>).map((e) => AssessmentEvidence.fromJson(e as Map<String, dynamic>)).toList(),
      overrides: {for (final entry in rawOverrides.entries) entry.key: AssessmentOverride.fromJson(entry.value as Map<String, dynamic>)},
      splitExclusions: (data['splitExclusions'] as List<dynamic>? ?? const []).map((e) => e.toString()).toSet(),
    ));
  }
  return cases;
}

(ScheduleData, List<Assessment>, List<ScheduleException>) _buildSemesterWorkload() {
  const courses = [
    Course(id: 'CS312', name: 'Software Engineering'),
    Course(id: 'CS320', name: 'Database Systems'),
    Course(id: 'CS304', name: 'Operating Systems'),
    Course(id: 'CS346', name: 'Computer Networks'),
    Course(id: 'MATH201', name: 'Linear Algebra'),
    Course(id: 'MATH240', name: 'Probability & Statistics'),
    Course(id: 'CS355', name: 'Artificial Intelligence'),
    Course(id: 'CS361', name: 'Compiler Design'),
  ];
  final slots = <ScheduleSlot>[];
  for (var i = 0; i < courses.length; i++) {
    final c = courses[i];
    final startHour = 8 + (i % 4) * 2;
    final hh = startHour.toString().padLeft(2, '0');
    final endHh = (startHour + 1).toString().padLeft(2, '0');
    slots.addAll([
      ScheduleSlot(id: 'sl_${c.id}_lec', courseId: c.id, dayIndex: i % 5, startTime: '$hh:00', endTime: '$endHh:30', room: 'B${100 + i}', slotType: 'Lecture'),
      ScheduleSlot(id: 'sl_${c.id}_lab', courseId: c.id, dayIndex: (i + 2) % 5, startTime: '$hh:30', endTime: '${(startHour + 2).toString().padLeft(2, '0')}:00', room: 'Lab ${i + 1}', slotType: 'Lab'),
      ScheduleSlot(id: 'sl_${c.id}_tut', courseId: c.id, dayIndex: (i + 4) % 5, startTime: '$hh:00', endTime: '$endHh:00', room: 'C${200 + i}', slotType: 'Tutorial'),
    ]);
  }
  final baseDate = DateTime(2027, 3, 12);
  final assessments = <Assessment>[];
  for (var i = 0; i < 96; i++) {
    final c = courses[i % courses.length];
    final dt = baseDate.add(Duration(days: (i * 2) % 75));
    final dateIso = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    final hour = 8 + (i % 8);
    final hasTime = i % 6 != 0;
    assessments.add(
      Assessment(
        id: 'sem_a_$i',
        courseId: c.id,
        courseName: c.name,
        title: 'Assessment ${i + 1}',
        type: AssessmentType.values[i % AssessmentType.values.length],
        source: AssessmentSource.values[i % AssessmentSource.values.length],
        dateIso: i % 17 == 0 ? null : dateIso,
        startTime: hasTime ? '${hour.toString().padLeft(2, '0')}:15' : null,
        endTime: hasTime && i % 3 == 0 ? '${(hour + 1).toString().padLeft(2, '0')}:15' : null,
        room: hasTime ? 'Hall ${(i % 5) + 1}' : null,
        lifecycleState: i % 19 == 0 ? AssessmentLifecycleState.dismissed : null,
        submissionStatus: i % 13 == 0 ? SubmissionStatus.submitted : SubmissionStatus.unknown,
        provenanceNote: 'Deterministic benchmark item',
      ),
    );
  }
  const exceptions = [
    ScheduleException(id: 'ex1', slotId: 'sl_CS312_lec', dateIso: '2027-03-16', kind: ScheduleExceptionKind.cancelled),
    ScheduleException(id: 'ex2', slotId: 'sl_CS320_lab', dateIso: '2027-03-18', kind: ScheduleExceptionKind.cancelled),
    ScheduleException(id: 'ex3', slotId: 'sl_CS304_tut', dateIso: '2027-03-22', kind: ScheduleExceptionKind.cancelled),
    ScheduleException(id: 'ex4', slotId: 'sl_CS346_lec', dateIso: '2027-03-25', kind: ScheduleExceptionKind.cancelled),
  ];
  return (ScheduleData(semester: 'Spring 2027', courses: courses, slots: slots), assessments, exceptions);
}

List<double> _measure(void Function() workload) {
  for (var i = 0; i < _warmupRuns; i++) {
    workload();
  }
  final samples = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < _sampleRuns; i++) {
    sw
      ..reset()
      ..start();
    workload();
    sw.stop();
    samples.add(sw.elapsedMicroseconds / 1000.0);
  }
  return samples;
}

void main(List<String> args) {
  String? outPath;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out' && i + 1 < args.length) {
      outPath = args[i + 1];
      break;
    }
  }
  outPath ??= Platform.environment['PERF_OUT'];
  if (outPath == null || outPath.trim().isEmpty) {
    stderr.writeln('Usage: dart run tool/perf_bench.dart --out <path>');
    exit(1);
  }

  final surface = Platform.environment['PERF_SURFACE'] ?? 'core';
  final revision = Platform.environment['PERF_REVISION'] ?? 'local';

  const parser = AnnouncementParser();
  final parserSchedule = _parserSchedule();
  final parserFixtures = _loadParserFixtures();

  const reconciler = ReconciliationEngine();
  final reconcileCases = _loadReconcileCases();
  final nowUtc = DateTime.utc(2027, 3, 10, 12, 0);

  const detector = ConflictDetector();
  final (semesterSchedule, semesterAssessments, semesterExceptions) = _buildSemesterWorkload();
  final refDate = DateTime(2027, 3, 10);
  var sink = 0;

  final parserSamples = _measure(() {
    for (var rep = 0; rep < 15; rep++) {
      for (final fx in parserFixtures) {
        final res = parser.parseBatch([fx.email], schedule: parserSchedule, refDate: fx.refDate, preferDayFirst: fx.preferDayFirst);
        sink += res.assessments.length + res.proposals.length;
      }
    }
  });

  final reconcileSamples = _measure(() {
    for (var rep = 0; rep < 120; rep++) {
      for (final c in reconcileCases) {
        final res = reconciler.reconcile(
          candidate: c.candidate,
          incomingEvidence: c.incomingEvidence,
          existingAssessments: c.existingAssessments,
          existingEvidence: c.existingEvidence,
          overrides: c.overrides,
          splitExclusions: c.splitExclusions,
          nowUtc: nowUtc,
        );
        sink += res.evidenceToUpsert.length;
      }
    }
  });

  final conflictSamples = _measure(() {
    for (var rep = 0; rep < 8; rep++) {
      final crunches = detector.detectCrunchClusters(semesterAssessments, refDate: refDate, courses: semesterSchedule.courses);
      final collisions = detector.detectClassCollisions(
        assessments: semesterAssessments,
        schedule: semesterSchedule,
        refDate: refDate,
        exceptions: semesterExceptions,
      );
      sink += crunches.length + collisions.length;
    }
  });

  if (sink == -1) stderr.writeln('unreachable');

  final payload = <String, Object?>{
    'schemaVersion': 1,
    'surface': surface,
    'revision': revision,
    'scenarios': [
      {'id': 'parser_gold_corpus', 'unit': 'ms', 'direction': 'lower-is-better', 'samples': parserSamples},
      {'id': 'reconciliation_batch', 'unit': 'ms', 'direction': 'lower-is-better', 'samples': reconcileSamples},
      {'id': 'conflict_detection', 'unit': 'ms', 'direction': 'lower-is-better', 'samples': conflictSamples},
    ],
  };

  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(payload)}\n');
}
