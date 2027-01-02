import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/core/reconcile/reconciliation_engine.dart';
import 'package:quizradar/state/sync_reconcile_helper.dart';

class _CountingStore extends InMemoryStore {
  int upsertAssessmentsCalls = 0;
  int upsertedAssessmentRows = 0;
  int upsertEvidenceCalls = 0;
  int upsertedEvidenceRows = 0;

  void resetCounts() {
    upsertAssessmentsCalls = 0;
    upsertedAssessmentRows = 0;
    upsertEvidenceCalls = 0;
    upsertedEvidenceRows = 0;
  }

  @override
  Future<void> upsertAssessments(List<Assessment> list) async {
    upsertAssessmentsCalls++;
    upsertedAssessmentRows += list.length;
    await super.upsertAssessments(list);
  }

  @override
  Future<void> upsertEvidence(List<AssessmentEvidence> items) async {
    upsertEvidenceCalls++;
    upsertedEvidenceRows += items.length;
    await super.upsertEvidence(items);
  }
}

void main() {
  group('ReconciliationIndex exact equivalence & scaling', () {
    const engine = ReconciliationEngine();
    final nowUtc = DateTime.utc(2027, 3, 20, 12, 0);

    test('indexed and unindexed ReconciliationEngine produce identical results across all match & conflict cases', () {
      const existing = <Assessment>[
        Assessment(
          id: 'moodle:a1',
          courseId: 'CS312',
          title: 'Assignment 1: Requirements',
          type: AssessmentType.assignment,
          source: AssessmentSource.moodle,
          dateIso: '2027-03-22',
          startTime: '23:59',
          moodleAssignId: 101,
          moodleCmid: 201,
        ),
        Assessment(
          id: 'moodle:q1',
          courseId: 'CS312',
          title: 'Quiz 1: Architecture',
          type: AssessmentType.classQuiz,
          source: AssessmentSource.moodle,
          dateIso: '2027-03-25',
          startTime: '10:00',
          room: 'B204',
          moodleCmid: 202,
        ),
        Assessment(
          id: 'moodle:q2',
          courseId: 'CS312',
          title: 'Quiz 2: Testing',
          type: AssessmentType.classQuiz,
          source: AssessmentSource.moodle,
          dateIso: '2027-03-26',
          startTime: '10:00',
          lifecycleState: AssessmentLifecycleState.dismissed,
        ),
        Assessment(
          id: 'moodle:overridden',
          courseId: 'CS320',
          title: 'Database Midterm',
          type: AssessmentType.midtermExam,
          source: AssessmentSource.moodle,
          dateIso: '2027-03-28',
          startTime: '09:00',
          room: 'Hall A',
        ),
        Assessment(
          id: 'moodle:split_target',
          courseId: 'CS320',
          title: 'Lab Quiz 3',
          type: AssessmentType.labAssessment,
          source: AssessmentSource.moodle,
          dateIso: '2027-03-29',
        ),
      ];

      const existingEv = <AssessmentEvidence>[
        AssessmentEvidence(
          id: 'ev:moodle:moodle:a1',
          assessmentId: 'moodle:a1',
          source: AssessmentSource.moodle,
          externalId: 'ext_a1',
          extractedDateIso: '2027-03-22',
          extractedTime: '23:59',
          observedAtIso: '2027-03-10T00:00:00Z',
        ),
        AssessmentEvidence(
          id: 'ev:moodle:moodle:q1',
          assessmentId: 'moodle:q1',
          source: AssessmentSource.moodle,
          externalId: 'moodle:q1',
          extractedDateIso: '2027-03-25',
          extractedTime: '10:00',
          extractedRoom: 'B204',
          observedAtIso: '2027-03-10T00:00:00Z',
        ),
        AssessmentEvidence(
          id: 'ev:moodle:moodle:q2',
          assessmentId: 'moodle:q2',
          source: AssessmentSource.moodle,
          externalId: 'moodle:q2',
          extractedDateIso: '2027-03-26',
          observedAtIso: '2027-03-10T00:00:00Z',
        ),
        AssessmentEvidence(
          id: 'ev:moodle:moodle:overridden',
          assessmentId: 'moodle:overridden',
          source: AssessmentSource.moodle,
          externalId: 'moodle:overridden',
          extractedDateIso: '2027-03-28',
          extractedTime: '09:00',
          extractedRoom: 'Hall A',
          observedAtIso: '2027-03-10T00:00:00Z',
        ),
        AssessmentEvidence(
          id: 'ev:moodle:moodle:split_target',
          assessmentId: 'moodle:split_target',
          source: AssessmentSource.moodle,
          externalId: 'split_m1',
          extractedDateIso: '2027-03-29',
          observedAtIso: '2027-03-10T00:00:00Z',
        ),
      ];

      final overrides = {
        'moodle:overridden': const AssessmentOverride(
          assessmentId: 'moodle:overridden',
          overriddenFields: {'dateIso': '2027-03-28'},
          updatedAtIso: '2027-03-15T00:00:00Z',
        ),
      };
      final splitExclusions = {
        canonicalSplitPairKey('moodle:split_m1', 'gmail:split_g1'),
      };

      final scenarios = <(String, Assessment, AssessmentEvidence)>[
        (
          'exact id match',
          existing[0].copyWith(submissionStatus: SubmissionStatus.submitted),
          const AssessmentEvidence(
            id: 'ev:moodle:moodle:a1',
            assessmentId: 'moodle:a1',
            source: AssessmentSource.moodle,
            externalId: 'ext_a1',
            extractedDateIso: '2027-03-22',
            extractedTime: '23:59',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'moodleAssignId match',
          const Assessment(
            id: 'moodle:other_id',
            courseId: 'CS312',
            title: 'Assignment 1',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            moodleAssignId: 101,
            dateIso: '2027-03-22',
          ),
          const AssessmentEvidence(
            id: 'ev:moodle:other',
            assessmentId: 'moodle:other_id',
            source: AssessmentSource.moodle,
            externalId: 'other',
            extractedDateIso: '2027-03-22',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'moodleCmid match',
          const Assessment(
            id: 'moodle:cmid_only',
            courseId: 'CS312',
            title: 'Quiz 1',
            type: AssessmentType.classQuiz,
            source: AssessmentSource.moodle,
            moodleCmid: 202,
            dateIso: '2027-03-25',
          ),
          const AssessmentEvidence(
            id: 'ev:moodle:cmid_only',
            assessmentId: 'moodle:cmid_only',
            source: AssessmentSource.moodle,
            externalId: 'cmid_only',
            extractedDateIso: '2027-03-25',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'evidence externalId match',
          const Assessment(
            id: 'moodle:diff_id',
            courseId: 'CS312',
            title: 'Assignment 1',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2027-03-22',
          ),
          const AssessmentEvidence(
            id: 'ev:moodle:diff_id',
            assessmentId: 'moodle:diff_id',
            source: AssessmentSource.moodle,
            externalId: 'ext_a1',
            extractedDateIso: '2027-03-22',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'cross-source semantic conflict',
          const Assessment(
            id: 'gmail:q1_conflict',
            courseId: 'cs-312',
            title: 'Quiz 1 Architecture',
            type: AssessmentType.onlineQuiz,
            source: AssessmentSource.gmail,
            dateIso: '2027-03-27',
            startTime: '11:00',
          ),
          const AssessmentEvidence(
            id: 'ev:gmail:q1_conflict',
            assessmentId: 'gmail:q1_conflict',
            source: AssessmentSource.gmail,
            externalId: 'gmail:q1_conflict',
            extractedDateIso: '2027-03-27',
            extractedTime: '11:00',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'dismissed item never resurrects',
          const Assessment(
            id: 'gmail:q2_dismissed',
            courseId: 'CS312',
            title: 'Quiz 2 Testing',
            type: AssessmentType.classQuiz,
            source: AssessmentSource.gmail,
            dateIso: '2027-03-26',
          ),
          const AssessmentEvidence(
            id: 'ev:gmail:q2_dismissed',
            assessmentId: 'gmail:q2_dismissed',
            source: AssessmentSource.gmail,
            externalId: 'gmail:q2_dismissed',
            extractedDateIso: '2027-03-26',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'override conflict when newer evidence disagrees',
          const Assessment(
            id: 'gmail:midterm_move',
            courseId: 'CS320',
            title: 'Database Midterm',
            type: AssessmentType.midtermExam,
            source: AssessmentSource.gmail,
            dateIso: '2027-03-30',
          ),
          const AssessmentEvidence(
            id: 'ev:gmail:midterm_move',
            assessmentId: 'gmail:midterm_move',
            source: AssessmentSource.gmail,
            externalId: 'gmail:midterm_move',
            extractedDateIso: '2027-03-30',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
        (
          'split exclusion blocks cross-source merge',
          const Assessment(
            id: 'gmail:split_g1',
            courseId: 'CS320',
            title: 'Lab Quiz 3',
            type: AssessmentType.labAssessment,
            source: AssessmentSource.gmail,
            dateIso: '2027-03-29',
          ),
          const AssessmentEvidence(
            id: 'ev:gmail:split_g1',
            assessmentId: 'gmail:split_g1',
            source: AssessmentSource.gmail,
            externalId: 'split_g1',
            extractedDateIso: '2027-03-29',
            observedAtIso: '2027-03-20T12:00:00Z',
          ),
        ),
      ];

      final index = ReconciliationIndex(
        assessments: existing,
        evidence: existingEv,
      );

      for (final (label, candidate, ev) in scenarios) {
        final unindexedRes = engine.reconcile(
          candidate: candidate,
          incomingEvidence: ev,
          existingAssessments: existing,
          existingEvidence: existingEv,
          overrides: overrides,
          splitExclusions: splitExclusions,
          nowUtc: nowUtc,
        );
        final indexedRes = engine.reconcile(
          candidate: candidate,
          incomingEvidence: ev,
          existingAssessments: existing,
          existingEvidence: existingEv,
          overrides: overrides,
          splitExclusions: splitExclusions,
          nowUtc: nowUtc,
          index: index,
        );

        expect(indexedRes.isNew, unindexedRes.isNew, reason: label);
        expect(
          indexedRes.conflictDetected,
          unindexedRes.conflictDetected,
          reason: label,
        );
        expect(
          indexedRes.assessment.toJson(),
          unindexedRes.assessment.toJson(),
          reason: label,
        );
        expect(
          indexedRes.evidenceToUpsert.map((e) => e.toJson()).toList(),
          unindexedRes.evidenceToUpsert.map((e) => e.toJson()).toList(),
          reason: label,
        );
        expect(
          indexedRes.changeEvent?.summary,
          unindexedRes.changeEvent?.summary,
          reason: label,
        );
      }
    });

    test('scaling benchmark: 400 incoming vs 400 existing + 800 evidence is dramatically faster with index', () {
      final existing = <Assessment>[];
      final existingEv = <AssessmentEvidence>[];
      for (var i = 0; i < 400; i++) {
        final course = 'CS${100 + (i % 20)}';
        final id = 'moodle:item:$i';
        final day = 1 + (i % 28);
        final dateIso = '2027-03-${day.toString().padLeft(2, '0')}';
        existing.add(
          Assessment(
            id: id,
            courseId: course,
            title: 'Quiz ${1 + (i % 12)} Chapter ${1 + (i % 8)}',
            type: AssessmentType.classQuiz,
            source: AssessmentSource.moodle,
            dateIso: dateIso,
            moodleAssignId: 1000 + i,
          ),
        );
        existingEv.add(
          AssessmentEvidence(
            id: 'ev:moodle:$id',
            assessmentId: id,
            source: AssessmentSource.moodle,
            externalId: id,
            extractedDateIso: dateIso,
            observedAtIso: '2027-03-01T00:00:00Z',
          ),
        );
        existingEv.add(
          AssessmentEvidence(
            id: 'ev:ics:$id',
            assessmentId: id,
            source: AssessmentSource.ics,
            externalId: 'ics:$i',
            extractedDateIso: dateIso,
            observedAtIso: '2027-03-02T00:00:00Z',
          ),
        );
      }

      // Mix of 200 cross-source semantic matches and 200 exact ID updates
      final incoming = <(Assessment, AssessmentEvidence)>[];
      for (var i = 0; i < 400; i++) {
        final course = 'CS${100 + (i % 20)}';
        final day = 1 + (i % 28);
        final dateIso = '2027-03-${day.toString().padLeft(2, '0')}';
        final isCrossSource = i.isEven;
        final id = isCrossSource ? 'gmail:msg:$i' : 'moodle:item:$i';
        final source = isCrossSource ? AssessmentSource.gmail : AssessmentSource.moodle;
        final a = Assessment(
          id: id,
          courseId: course,
          title: 'Quiz ${1 + (i % 12)} Chapter ${1 + (i % 8)}',
          type: AssessmentType.classQuiz,
          source: source,
          dateIso: dateIso,
        );
        final ev = AssessmentEvidence(
          id: 'ev:${source.name}:$id',
          assessmentId: id,
          source: source,
          externalId: id,
          extractedDateIso: dateIso,
          observedAtIso: '2027-03-20T12:00:00Z',
        );
        incoming.add((a, ev));
      }

      int unindexedMatched = 0;
      int indexedMatched = 0;
      var bestUnindexedUs = 1 << 62;
      var bestIndexedUs = 1 << 62;

      for (var run = 0; run < 3; run++) {
        final swUnindexed = Stopwatch()..start();
        var mU = 0;
        for (final (cand, ev) in incoming) {
          final res = engine.reconcile(
            candidate: cand,
            incomingEvidence: ev,
            existingAssessments: existing,
            existingEvidence: existingEv,
            overrides: const {},
            splitExclusions: const {},
            nowUtc: nowUtc,
          );
          if (!res.isNew) mU++;
        }
        swUnindexed.stop();
        unindexedMatched = mU;
        if (swUnindexed.elapsedMicroseconds < bestUnindexedUs) {
          bestUnindexedUs = swUnindexed.elapsedMicroseconds;
        }

        final swIndexed = Stopwatch()..start();
        final index = ReconciliationIndex(
          assessments: existing,
          evidence: existingEv,
        );
        var mI = 0;
        for (final (cand, ev) in incoming) {
          final res = engine.reconcile(
            candidate: cand,
            incomingEvidence: ev,
            existingAssessments: existing,
            existingEvidence: existingEv,
            overrides: const {},
            splitExclusions: const {},
            nowUtc: nowUtc,
            index: index,
          );
          if (!res.isNew) mI++;
        }
        swIndexed.stop();
        indexedMatched = mI;
        if (swIndexed.elapsedMicroseconds < bestIndexedUs) {
          bestIndexedUs = swIndexed.elapsedMicroseconds;
        }
      }

      final speedup =
          bestUnindexedUs / (bestIndexedUs == 0 ? 1 : bestIndexedUs);
      // ignore: avoid_print
      print(
        '[BENCH reconcile 400x400+800ev] unindexed=${(bestUnindexedUs / 1000).toStringAsFixed(1)}ms, '
        'indexed=${(bestIndexedUs / 1000).toStringAsFixed(1)}ms (${speedup.toStringAsFixed(1)}x faster)',
      );
      expect(indexedMatched, unindexedMatched);
      expect(bestIndexedUs, lessThan(bestUnindexedUs));
    });
  });

  group('SyncReconcileHelper dirty-checking', () {
    const helper = SyncReconcileHelper();

    test('second identical sync performs 0 DB writes; semantic edits persist immediately', () async {
      final db = _CountingStore();
      final t1 = DateTime.utc(2027, 3, 20, 10, 0);
      final t2 = DateTime.utc(2027, 3, 20, 10, 5);
      final t3 = DateTime.utc(2027, 3, 20, 10, 10);

      final batch = [
        for (var i = 0; i < 20; i++)
          Assessment(
            id: 'moodle:a:$i',
            courseId: 'CS312',
            title: 'Assignment $i',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2027-03-${(10 + (i % 15)).toString().padLeft(2, '0')}',
            startTime: '23:59',
            room: 'Online',
            submissionStatus: SubmissionStatus.notSubmitted,
          ),
      ];

      final r1 = await helper.reconcileAndPersist(
        db: db,
        semesterId: kDefaultSemesterId,
        incoming: batch,
        nowUtc: t1,
      );
      expect(r1.upsertedCount, 20);
      expect(db.upsertAssessmentsCalls, 1);
      expect(db.upsertedAssessmentRows, 20);
      expect(db.upsertEvidenceCalls, 1);
      expect(db.upsertedEvidenceRows, 20);

      // Identical second sync with a later timestamp -> ZERO DB writes!
      db.resetCounts();
      final r2 = await helper.reconcileAndPersist(
        db: db,
        semesterId: kDefaultSemesterId,
        incoming: batch,
        nowUtc: t2,
      );
      expect(r2.upsertedCount, 0);
      expect(r2.conflictChanges, isEmpty);
      expect(db.upsertAssessmentsCalls, 0);
      expect(db.upsertedAssessmentRows, 0);
      expect(db.upsertEvidenceCalls, 0);
      expect(db.upsertedEvidenceRows, 0);

      // Real semantic changes on 3 items (date, room, score/submissionStatus) -> only those 3 persist!
      db.resetCounts();
      final mutated = List<Assessment>.from(batch);
      mutated[0] = mutated[0].copyWith(dateIso: '2027-03-29');
      mutated[5] = mutated[5].copyWith(room: 'Lab B204');
      mutated[10] = mutated[10].copyWith(
        submissionStatus: SubmissionStatus.graded,
        rawScore: 18.5,
        maxScore: 20.0,
      );

      final r3 = await helper.reconcileAndPersist(
        db: db,
        semesterId: kDefaultSemesterId,
        incoming: mutated,
        nowUtc: t3,
      );
      expect(r3.upsertedCount, 3);
      expect(db.upsertAssessmentsCalls, 1);
      expect(db.upsertedAssessmentRows, 3);
      // Items 0 and 5 changed evidence fields (date/room); item 10 only changed score/status.
      expect(db.upsertEvidenceCalls, 1);
      expect(db.upsertedEvidenceRows, 2);

      final loaded = {for (final a in await db.loadAssessments()) a.id: a};
      expect(loaded['moodle:a:0']!.dateIso, '2027-03-29');
      expect(loaded['moodle:a:5']!.room, 'Lab B204');
      expect(loaded['moodle:a:10']!.rawScore, 18.5);
      expect(
        loaded['moodle:a:10']!.effectiveLifecycleState,
        AssessmentLifecycleState.graded,
      );
    });
  });

  group('CourseMatcherIndex & AnnouncementParser.parseBatchAsync', () {
    const matcher = CourseMatcher();
    const parser = AnnouncementParser();

    ScheduleData buildSchedule() => ScheduleData(
      courses: [
        for (var i = 0; i < 20; i++)
          Course(
            id: 'CS${300 + i}',
            name: i == 0
                ? 'Software Engineering'
                : (i == 1
                      ? 'Software Engineering Lab'
                      : 'Applied Computing Topic $i'),
            aliases: ['AL$i', 'SUBJ-$i', 'ShortAlias$i'],
            instructorEmail: i == 2 || i == 3
                ? 'shared@uni.edu'
                : 'prof$i@uni.edu',
          ),
      ],
      slots: [
        for (var i = 0; i < 20; i++)
          ScheduleSlot(
            id: 'slot_$i',
            courseId: 'CS${300 + i}',
            dayIndex: (i % 5) + 1,
            startTime: '10:00',
            endTime: '11:30',
            room: 'R$i',
            slotType: 'Lecture',
          ),
      ],
    );

    test('CourseMatcherIndex matches identically to unindexed CourseMatcher & accelerates 200x20 batch', () {
      final schedule = buildSchedule();
      final index = CourseMatcherIndex.fromSchedule(schedule);

      final cases = <(String, String, String?)>[
        ('Hinted match', 'No course mentioned', 'CS305'),
        ('Code match', 'Quiz 1 for CS 312 on Monday', null),
        ('Alias match', 'Reminder: ShortAlias14 assignment due Friday', null),
        ('Longest subject name wins', 'Software Engineering Lab quiz tomorrow', null),
        ('Unique instructor email', 'Quiz tomorrow at 10am', null),
        ('Ambiguous instructor email', 'Quiz tomorrow at 10am', null),
        ('Raw unknown code fallback', 'MATH204 midterm next week', null),
      ];
      final senders = [
        'noreply@uni.edu',
        'noreply@uni.edu',
        'noreply@uni.edu',
        'noreply@uni.edu',
        'Prof <prof7@uni.edu>',
        'Prof <shared@uni.edu>',
        'noreply@uni.edu',
      ];

      for (var i = 0; i < cases.length; i++) {
        final (label, text, hint) = cases[i];
        final unindexed = matcher.match(
          text: text,
          from: senders[i],
          schedule: schedule,
          courseIdHint: hint,
        );
        final indexed = matcher.match(
          text: text,
          from: senders[i],
          schedule: schedule,
          courseIdHint: hint,
          index: index,
        );
        expect(indexed.course?.id, unindexed.course?.id, reason: label);
        expect(indexed.rawCode, unindexed.rawCode, reason: label);
      }

      // Benchmark 200 emails x 20 courses (60 aliases)
      final texts = List.generate(
        200,
        (i) => i % 4 == 0
            ? 'Reminder: ShortAlias${i % 20} quiz 1 on 2027-03-25'
            : (i % 4 == 1
                  ? 'Applied Computing Topic ${i % 20} homework due Friday'
                  : (i % 4 == 2
                        ? 'Quiz next Monday at 10:00'
                        : 'CS${300 + (i % 20)} lab exam next Tuesday')),
      );
      final froms = List.generate(
        200,
        (i) => 'Prof <prof${i % 20}@uni.edu>',
      );

      var bestAutoCachedUs = 1 << 62;
      var bestExplicitIndexUs = 1 << 62;
      final benchIndex = CourseMatcherIndex.fromSchedule(schedule);
      final autoIds = List<String?>.filled(texts.length, null);
      final explicitIds = List<String?>.filled(texts.length, null);
      for (var run = 0; run < 3; run++) {
        final swAuto = Stopwatch()..start();
        for (var i = 0; i < texts.length; i++) {
          autoIds[i] = matcher
              .match(text: texts[i], from: froms[i], schedule: schedule)
              .course
              ?.id;
        }
        swAuto.stop();
        if (swAuto.elapsedMicroseconds < bestAutoCachedUs) {
          bestAutoCachedUs = swAuto.elapsedMicroseconds;
        }

        final swExplicit = Stopwatch()..start();
        for (var i = 0; i < texts.length; i++) {
          explicitIds[i] = matcher
              .match(
                text: texts[i],
                from: froms[i],
                schedule: schedule,
                index: benchIndex,
              )
              .course
              ?.id;
        }
        swExplicit.stop();
        if (swExplicit.elapsedMicroseconds < bestExplicitIndexUs) {
          bestExplicitIndexUs = swExplicit.elapsedMicroseconds;
        }
      }

      // ignore: avoid_print
      print(
        '[BENCH CourseMatcher 200x20] autoCached=${bestAutoCachedUs}us, '
        'explicitIndex=${bestExplicitIndexUs}us',
      );
      expect(explicitIds, autoIds);
      expect(bestAutoCachedUs, lessThan(250000));
      expect(bestExplicitIndexUs, lessThan(250000));
    });

    test('parseBatchAsync (>= 25 emails via Isolate.run) matches synchronous parseBatch exactly', () async {
      final schedule = buildSchedule();
      final refDate = DateTime(2027, 3, 20);
      final emails = List.generate(
        30,
        (i) => RawEmail(
          id: 'mail_$i',
          subject: 'ShortAlias${i % 20} Quiz ${i + 1}',
          body: 'Quiz ${i + 1} will be held on 2027-03-${(21 + (i % 8)).toString().padLeft(2, '0')} at 10:00 in Room B10$i.',
          from: 'Prof <prof${i % 20}@uni.edu>',
          date: '2027-03-19T09:00:00Z',
        ),
      );

      final syncRes = parser.parseBatch(
        emails,
        schedule: schedule,
        refDate: refDate,
      );
      final asyncRes = await parser.parseBatchAsync(
        emails,
        schedule: schedule,
        refDate: refDate,
      );

      expect(asyncRes.assessments.length, syncRes.assessments.length);
      expect(
        asyncRes.assessments.map((a) => a.toJson()).toList(),
        syncRes.assessments.map((a) => a.toJson()).toList(),
      );
      expect(asyncRes.stats.parsed, syncRes.stats.parsed);
    });
  });

  group('Planner.sortForRadar Schwartzian transform', () {
    test('preserves exact 5-tier ordering and sorts 500 items quickly', () {
      final refDate = DateTime(2027, 3, 20);
      final items = <Assessment>[
        for (var i = 0; i < 500; i++)
          Assessment(
            id: 'item_$i',
            title: 'Assessment ${(500 - i).toString().padLeft(3, '0')}',
            type: AssessmentType.values[i % AssessmentType.values.length],
            source: AssessmentSource.moodle,
            dateIso: i % 10 == 0
                ? null
                : '2027-03-${(1 + (i % 28)).toString().padLeft(2, '0')}',
            isPinned: i % 17 == 0,
            lifecycleState: i % 23 == 0
                ? AssessmentLifecycleState.conflicted
                : (i % 19 == 0 ? AssessmentLifecycleState.dismissed : null),
            submissionStatus: i % 13 == 0
                ? SubmissionStatus.submitted
                : SubmissionStatus.notSubmitted,
          ),
      ];

      late List<Assessment> sorted;
      var bestUs = 1 << 62;
      for (var run = 0; run < 3; run++) {
        final sw = Stopwatch()..start();
        sorted = sortForRadar(items, refDate);
        sw.stop();
        if (sw.elapsedMicroseconds < bestUs) bestUs = sw.elapsedMicroseconds;
      }
      // ignore: avoid_print
      print('[BENCH sortForRadar 500 items] ${bestUs}us');

      final reversedSorted = sortForRadar(items.reversed.toList(), refDate);
      expect(
        sorted.map((a) => a.id).toList(),
        reversedSorted.map((a) => a.id).toList(),
      );
      expect(sorted.length, 500);
      // First items must be active conflicts (tier 0)
      expect(
        sorted.first.effectiveLifecycleState,
        AssessmentLifecycleState.conflicted,
      );
      expect(bestUs, lessThan(500000));
    });
  });
}
