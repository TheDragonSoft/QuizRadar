import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/backup/backup_payload.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/assessment_classifier.dart';
import 'package:quizradar/core/parse/course_matcher.dart';
import 'package:quizradar/core/parse/date_time_extractor.dart';
import 'package:quizradar/core/parse/ics_parser.dart';
import 'package:quizradar/core/parse/ics_timezone_rrule.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/state/radar_actions.dart';
import 'package:quizradar/state/sync_reconcile_helper.dart';
import 'package:quizradar/ui/radar/radar_filter_bar.dart';
import 'package:quizradar/ui/radar/radar_filters_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Reconciliation & false-conflict prevention (UC-08.3–08.6)', () {
    const engine = ReconciliationEngine();

    test('distinct items from the SAME source never falsely merge or conflict', () {
      const existing = Assessment(
        id: 'moodle:quiz:1',
        courseId: 'CS312',
        title: 'Quiz',
        type: AssessmentType.onlineQuiz,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-16',
        startTime: '10:00',
      );
      const existingEv = AssessmentEvidence(
        id: 'ev:moodle:moodle:quiz:1',
        assessmentId: 'moodle:quiz:1',
        source: AssessmentSource.moodle,
        externalId: 'moodle:quiz:1',
        extractedDateIso: '2027-03-16',
        extractedTime: '10:00',
        observedAtIso: '2027-03-10T00:00:00Z',
      );
      const incoming = Assessment(
        id: 'moodle:quiz:2',
        courseId: 'CS312',
        title: 'Online Quiz Chapter 3',
        type: AssessmentType.onlineQuiz,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-19',
        startTime: '14:00',
      );
      const incomingEv = AssessmentEvidence(
        id: 'ev:moodle:moodle:quiz:2',
        assessmentId: 'moodle:quiz:2',
        source: AssessmentSource.moodle,
        externalId: 'moodle:quiz:2',
        extractedDateIso: '2027-03-19',
        extractedTime: '14:00',
        observedAtIso: '2027-03-10T00:00:00Z',
      );

      final res = engine.reconcile(
        candidate: incoming,
        incomingEvidence: incomingEv,
        existingAssessments: const [existing],
        existingEvidence: const [existingEv],
        overrides: const {},
        splitExclusions: const {},
        nowUtc: DateTime.utc(2027, 3, 10, 12),
      );
      expect(res.isNew, isTrue);
      expect(res.conflictDetected, isFalse);
      expect(res.assessment.id, 'moodle:quiz:2');
    });

    test('normalized time/room/empty-string differences do NOT trigger false conflicts', () {
      const existing = Assessment(
        id: 'm1',
        courseId: 'CS312',
        title: 'Quiz 2',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-16',
        startTime: '09:00',
        room: 'B204',
      );
      const ev1 = AssessmentEvidence(
        id: 'ev1',
        assessmentId: 'm1',
        source: AssessmentSource.moodle,
        extractedDateIso: '2027-03-16',
        extractedTime: '09:00',
        extractedRoom: 'B204',
        observedAtIso: '2027-03-01T10:00:00Z',
      );
      const incoming = Assessment(
        id: 'g1',
        courseId: 'CS312',
        title: 'Quiz 2',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.gmail,
        dateIso: ' 2027-03-16 ',
        startTime: '9:00',
        room: 'Room B204',
      );
      const ev2 = AssessmentEvidence(
        id: 'ev2',
        assessmentId: 'g1',
        source: AssessmentSource.gmail,
        extractedDateIso: ' 2027-03-16 ',
        extractedTime: '9:00',
        extractedRoom: 'Room B204',
        observedAtIso: '2027-03-02T10:00:00Z',
      );
      final res = engine.reconcile(
        candidate: incoming,
        incomingEvidence: ev2,
        existingAssessments: const [existing],
        existingEvidence: const [ev1],
        overrides: const {},
        splitExclusions: const {},
        nowUtc: DateTime.utc(2027, 3, 10),
      );
      expect(res.conflictDetected, isFalse);
      expect(res.assessment.effectiveConfidence, ConfidenceTier.corroborated);
    });

    test('splitEvidence exclusions are honored by SyncReconcileHelper on next sync', () async {
      final db = InMemoryStore();
      const a = Assessment(
        id: 'a1',
        courseId: 'CS312',
        title: 'Lab Quiz',
        type: AssessmentType.labAssessment,
        source: AssessmentSource.moodle,
        dateIso: '2027-03-16',
        lifecycleState: AssessmentLifecycleState.conflicted,
        confidence: ConfidenceTier.conflicted,
      );
      const evM = AssessmentEvidence(
        id: 'ev:moodle:a1',
        assessmentId: 'a1',
        source: AssessmentSource.moodle,
        externalId: 'a1',
        extractedDateIso: '2027-03-16',
        observedAtIso: '2027-03-01T00:00:00Z',
        isConflicting: true,
      );
      const evG = AssessmentEvidence(
        id: 'ev:gmail:g1',
        assessmentId: 'a1',
        source: AssessmentSource.gmail,
        externalId: 'g1',
        extractedDateIso: '2027-03-18',
        observedAtIso: '2027-03-02T00:00:00Z',
        isConflicting: true,
      );
      await db.upsertAssessments([a]);
      await db.upsertEvidence([evM, evG]);

      await RadarActions(db).splitEvidence(
        assessment: a,
        evidence: [evM, evG],
        targetEvidenceId: evG.id,
      );

      // Next Gmail sync brings g1 again -> MUST NOT re-merge into a1!
      final rec = await const SyncReconcileHelper().reconcileAndPersist(
        db: db,
        semesterId: kDefaultSemesterId,
        incoming: const [
          Assessment(
            id: 'g1',
            courseId: 'CS312',
            title: 'Lab Quiz',
            type: AssessmentType.labAssessment,
            source: AssessmentSource.gmail,
            dateIso: '2027-03-18',
          ),
        ],
        nowUtc: DateTime.utc(2027, 3, 5),
      );
      expect(rec.conflictChanges, isEmpty);
      final all = await db.loadAssessments();
      expect(all.where((x) => x.effectiveLifecycleState == AssessmentLifecycleState.conflicted), isEmpty);
    });

    test('ConflictDetector skips online assignments, flexible online quiz windows, and aliased own-course slots', () {
      const detector = ConflictDetector();
      final refDate = DateTime(2027, 3, 10);
      const schedule = ScheduleData(
        courses: [
          Course(id: 'CS312', name: 'Software Engineering', aliases: ['CSE312'], moodleId: 42),
          Course(id: 'CS320', name: 'Databases'),
        ],
        slots: [
          ScheduleSlot(id: 's_own', courseId: 'CS312', dayIndex: 2, startTime: '10:00', endTime: '11:30', slotType: 'Lecture'),
          ScheduleSlot(id: 's_other', courseId: 'CS320', dayIndex: 2, startTime: '13:00', endTime: '14:30', slotType: 'Lab'),
        ],
      );
      const assessments = [
        // Own-course quiz referencing alias CSE312 -> must NOT self-collide with CS312 slot!
        Assessment(id: 'q_own', courseId: 'CSE312', title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-16', startTime: '10:15'),
        // Online assignment due at 14:00 -> must NOT collide with Databases Lab (13:00-14:30)!
        Assessment(id: 'hw_due', courseId: 'CS312', title: 'Homework 1', type: AssessmentType.assignment, source: AssessmentSource.moodle, dateIso: '2027-03-16', startTime: '14:00'),
        // Flexible all-day/multi-hour online quiz open 09:00-23:59 -> must NOT collide with class!
        Assessment(id: 'oq_flex', courseId: 'CS312', title: 'Online Quiz 1', type: AssessmentType.onlineQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-16', startTime: '09:00', endTime: '23:59'),
      ];
      final collisions = detector.detectClassCollisions(
        assessments: assessments,
        schedule: schedule,
        refDate: refDate,
      );
      expect(collisions, isEmpty);
    });

    test('active conflict counts exclude past/dismissed/submitted and Review filter surfaces active conflicts', () {
      final now = DateTime(2027, 3, 20);
      const pastConflict = Assessment(
        id: 'past_c', title: 'Old Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
        dateIso: '2027-03-10', lifecycleState: AssessmentLifecycleState.conflicted, confidence: ConfidenceTier.conflicted,
      );
      const dismissedConflict = Assessment(
        id: 'dism_c', title: 'Dismissed', type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
        dateIso: '2027-03-25', lifecycleState: AssessmentLifecycleState.dismissed, confidence: ConfidenceTier.conflicted,
      );
      const submittedConflict = Assessment(
        id: 'sub_c', title: 'Done', type: AssessmentType.assignment, source: AssessmentSource.moodle,
        dateIso: '2027-03-25', submissionStatus: SubmissionStatus.submitted, confidence: ConfidenceTier.conflicted,
      );
      const undatedActive = Assessment(
        id: 'undated_c', title: 'Active Conflict', type: AssessmentType.classQuiz, source: AssessmentSource.moodle,
        lifecycleState: AssessmentLifecycleState.conflicted, confidence: ConfidenceTier.conflicted,
      );

      final all = [pastConflict, dismissedConflict, submittedConflict, undatedActive];
      expect(ConflictDetector.countActiveConflicts(all, now), 1);

      final appState = AppState(assessments: all);
      final filtered = filterRadarAssessments(
        appState: appState,
        now: now,
        bucket: RadarTimeBucket.next48h,
        typeFilter: RadarTypeFilter.conflicts,
        courseFilter: null,
        query: '',
      );
      expect(filtered.map((a) => a.id).toList(), ['undated_c']);

      // Legacy detectConflicts skips dismissed/submitted
      expect(
        detectConflicts([
          const Assessment(id: 'd1', title: 'D1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-22', lifecycleState: AssessmentLifecycleState.dismissed),
          const Assessment(id: 'd2', title: 'D2', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-03-22', submissionStatus: SubmissionStatus.submitted),
        ], now),
        isEmpty,
      );
    });
  });

  group('Backend DB, state isolation & parser fixes', () {
    test('replaceAllSlots cleans orphaned schedule_exceptions and replace backup clears stale tables (SQLite + InMemory)', () async {
      final sqlite = await LocalStore.open(inMemory: true);
      addTearDown(sqlite.close);
      final mem = InMemoryStore();

      for (final store in [sqlite, mem]) {
        await store.saveCourse(const Course(id: 'CS312', name: 'SE'));
        await store.saveSlot(const ScheduleSlot(id: 's1', courseId: 'CS312', dayIndex: 1, startTime: '09:00', endTime: '10:30'));
        await store.saveScheduleException(const ScheduleException(id: 'ex1', slotId: 's1', dateIso: '2027-03-15', kind: ScheduleExceptionKind.cancelled));
        await store.replaceAllSlots(const [], semesterId: kDefaultSemesterId);
        expect(await store.loadScheduleExceptions(), isEmpty);

        // Stale tables before replace restore
        await store.upsertGradeItems([const GradeItem(id: 'g1', courseId: 'CS312', name: 'Old Grade', rawScore: 9, maxScore: 10)]);
        await store.upsertForumPosts([const ForumPost(id: 'p1', courseId: 'CS312', forumName: 'News', subject: 'Old Post', modifiedEpoch: 100)]);
        await store.addChangeEvents([const ChangeEvent(id: 'c1', kind: ChangeKind.gradeAdded, courseId: 'CS312', title: 'Old', summary: '9/10', detectedAtIso: '2027-03-01T00:00:00Z')]);

        // Backup with only an archived semester -> must still have 1 active semester after restore!
        const backup = BackupPayloadV2(
          updatedAtIso: '2027-03-10T00:00:00Z',
          semesters: [Semester(id: 'sem_old', name: 'Old Term', isActive: false, isArchived: true)],
          courses: [Course(id: 'MATH101', semesterId: 'sem_old', name: 'Calculus')],
          slots: [],
          exceptions: [],
          assessments: [],
          overrides: [],
          checklistItems: [],
          completedTopicKeys: [],
          customEvents: [],
        );
        await store.applyBackupRestoreAtomic(backup, replace: true);
        expect(await store.loadGradeItems(), isEmpty);
        expect(await store.loadForumPosts(), isEmpty);
        expect(await store.loadChangeEvents(), isEmpty);
        final sems = await store.loadSemesters();
        expect(sems.where((s) => s.isActive), hasLength(1));

        // Merge restore with a new active semester leaves strictly 1 active semester in both SQLite & InMemory
        const mergeBackup = BackupPayloadV2(
          updatedAtIso: '2027-03-11T00:00:00Z',
          semesters: [Semester(id: 'sem_new', name: 'New Term', isActive: true)],
          courses: [], slots: [], exceptions: [], assessments: [],
          overrides: [], checklistItems: [], completedTopicKeys: [], customEvents: [],
        );
        await store.applyBackupRestoreAtomic(mergeBackup, replace: false);
        final mergedSems = await store.loadSemesters();
        expect(mergedSems.where((s) => s.isActive).map((s) => s.id).toList(), ['sem_new']);
      }
    });

    test('mergeCourses preserves syllabusWeights and reparents schedule_exceptions (SQLite + InMemory)', () async {
      final sqlite = await LocalStore.open(inMemory: true);
      addTearDown(sqlite.close);
      final mem = InMemoryStore();

      for (final store in [sqlite, mem]) {
        await store.saveCourse(const Course(id: 'P1', name: 'Databases'));
        await store.saveCourse(const Course(
          id: 'D1',
          name: 'Databases (Moodle)',
          syllabusWeights: [SyllabusWeight(id: 'w1', label: 'Midterm', weightPercent: 30)],
        ));
        await store.saveSlot(const ScheduleSlot(id: 'sp', courseId: 'P1', dayIndex: 1, startTime: '10:00', endTime: '11:30', room: 'A1'));
        await store.saveSlot(const ScheduleSlot(id: 'sd', courseId: 'D1', dayIndex: 1, startTime: '10:00', endTime: '11:30', room: 'A1'));
        await store.saveScheduleException(const ScheduleException(id: 'ex_d', slotId: 'sd', dateIso: '2027-03-22', kind: ScheduleExceptionKind.cancelled));

        final merged = await store.mergeCourses(primaryCourseId: 'P1', duplicateCourseId: 'D1');
        expect(merged.syllabusWeights, hasLength(1));
        expect(merged.syllabusWeights.single.label, 'Midterm');
        final exs = await store.loadScheduleExceptions();
        expect(exs, hasLength(1));
        expect(exs.single.slotId, 'sp');
      }
    });

    test('RadarNotifier isolates change_events to the currently viewed semester', () async {
      final db = InMemoryStore();
      await db.saveSemester(const Semester(id: 'sem_b', name: 'Spring', isActive: false));
      await db.saveCourse(const Course(id: 'C_A', semesterId: kDefaultSemesterId, name: 'Fall Course'));
      await db.saveCourse(const Course(id: 'C_B', semesterId: 'sem_b', name: 'Spring Course'));
      await db.addChangeEvents([
        const ChangeEvent(id: 'ch_a', kind: ChangeKind.gradeAdded, courseId: 'C_A', title: 'Fall Grade', summary: '9/10', detectedAtIso: '2027-03-01T00:00:00Z'),
        const ChangeEvent(id: 'ch_b', kind: ChangeKind.gradeAdded, courseId: 'C_B', title: 'Spring Grade', summary: '10/10', detectedAtIso: '2027-03-02T00:00:00Z'),
      ]);

      final container = ProviderContainer(overrides: [localStoreProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      final rA = await container.read(radarNotifierProvider.future);
      expect(rA.changes.map((c) => c.id).toList(), ['ch_a']);

      await container.read(semesterNotifierProvider.notifier).switchActiveSemester('sem_b');
      final rB = await container.read(radarNotifierProvider.future);
      expect(rB.changes.map((c) => c.id).toList(), ['ch_b']);
    });

    test('parsers handle Moodle unsubscribe footers, multi-token explicit dates, code stopwords, and ICS UNTIL date-only', () {
      const clf = AssessmentClassifier();
      expect(
        clf.classifyIntent(
          subject: 'CS312 Quiz 2 Announcement',
          body: 'Quiz 2 will be next Tuesday in room B204.\n\nUnsubscribe from this forum.',
          from: 'moodle@uni.edu',
        ),
        AnnouncementIntent.assessment,
      );

      const dte = DateTimeExtractor();
      final res1 = dte.resolve(
        subject: 'Quiz 2 on Oct 15',
        cleanBody: 'Please bring calculators.',
        sentDate: DateTime.utc(2027, 10, 1),
        course: null,
        courseSlots: const [],
      );
      expect(res1.dateIso, '2027-10-15');

      final res2 = dte.resolve(
        subject: 'Reminder',
        cleanBody: 'Bring 2 pens on 15 Oct for the lab exam.',
        sentDate: DateTime.utc(2027, 10, 1),
        course: null,
        courseSlots: const [],
      );
      expect(res2.dateIso, '2027-10-15');

      const cm = CourseMatcher();
      expect(cm.extractRawCode('Midterm Exam in Hall 101 during Fall 2026'), isNull);
      expect(cm.extractRawCode('Midterm Exam in Hall 101 for CS312'), 'CS312');

      final occs = IcsTimezoneRrule.expandRrule(
        start: DateTime(2027, 3, 1, 10, 0),
        rrule: 'FREQ=WEEKLY;UNTIL=20270315',
        windowEnd: DateTime(2027, 4, 1),
      );
      expect(occs.map((d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}').toList(), [
        '2027-03-01',
        '2027-03-08',
        '2027-03-15',
      ]);

      const ics1 = '''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:Midterm Exam in Hall 101
DTSTART:20270320T100000
END:VEVENT
END:VCALENDAR
''';
      const ics2 = '''
BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:Extra Quiz
DTSTART:20270318T100000
END:VEVENT
BEGIN:VEVENT
SUMMARY:Midterm Exam in Hall 101
DTSTART:20270320T100000
END:VEVENT
END:VCALENDAR
''';
      final p1 = const IcsParser().parse(ics1, schedule: const ScheduleData());
      final p2 = const IcsParser().parse(ics2, schedule: const ScheduleData());
      expect(p1.single.courseId, isNull); // Hall 101 NOT fabricated as course code!
      expect(p2.last.id, p1.single.id); // Stable fallback ID even when another event is inserted before it!
    });
  });
}
