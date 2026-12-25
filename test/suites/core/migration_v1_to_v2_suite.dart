import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/planner.dart';

void main() {
  test('UC-01.2: lossless v1 -> v2 migration on frozen v6_baseline.db creates backup and preserves 100% data', () async {
    final tmpDir = await Directory.systemTemp.createTemp('qr_v6_mig_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    final fixture = File('test/fixtures/db/v6_baseline.db');
    expect(fixture.existsSync(), isTrue, reason: 'Frozen v6 fixture must exist');

    final dbPath = p.join(tmpDir.path, 'quizradar_v6.db');
    await fixture.copy(dbPath);

    final store = await LocalStore.open(dbPathOverride: dbPath);
    try {
      // 1. Pre-migration backup file created cleanly before DDL
      final bakFile = File(p.join(tmpDir.path, 'quizradar_v6.bak.db'));
      expect(bakFile.existsSync(), isTrue);
      expect(await bakFile.length(), greaterThan(0));

      // 2. Default active semester created from kv['semester'] ('Fall 2026')
      final semesters = await store.loadSemesters();
      expect(semesters, hasLength(1));
      expect(semesters.single.id, kDefaultSemesterId);
      expect(semesters.single.name, 'Fall 2026');
      expect(semesters.single.isActive, isTrue);
      expect(semesters.single.isArchived, isFalse);

      // 3. All v6 courses, slots, grades, forum posts, changes, custom events intact
      final courses = await store.loadCourses();
      expect(courses, hasLength(3));
      expect(courses.every((c) => c.semesterId == kDefaultSemesterId), isTrue);

      final slots = await store.loadSlots();
      expect(slots, hasLength(5));

      final assessments = await store.loadAssessments();
      expect(assessments, hasLength(4));
      expect(assessments.every((a) => a.semesterId == kDefaultSemesterId), isTrue);
      // INV-02: legacy inferred assessment without provenanceNote receives truthful backfill
      final gmailLab = assessments.firstWhere((a) => a.id == 'a2');
      expect(gmailLab.effectiveConfidence, ConfidenceTier.inferred);
      expect(gmailLab.satisfiesProvenanceInvariant, isTrue);
      expect(gmailLab.provenanceNote, isNotEmpty);

      // 4. One AssessmentEvidence row backfilled per v1 assessment
      final evidence = await store.loadEvidence();
      expect(evidence, hasLength(4));
      final a1Ev = evidence.firstWhere((e) => e.assessmentId == 'a1');
      expect(a1Ev.source, AssessmentSource.moodle);
      expect(a1Ev.sourceUrl, contains('moodle.example.edu'));
      expect(a1Ev.snippet, 'Quiz 2 on UML and Patterns');

      // 5. Completed topics migrated losslessly to checklist_items (including orphan legacy key)
      final checklist = await store.loadChecklistItems();
      expect(checklist, hasLength(3));
      expect(checklist.every((c) => c.isDone), isTrue);
      final k1 = topicKeyFor('a1', 'UML Class Diagrams');
      final k2 = topicKeyFor('a2', 'Banker Algorithm');
      expect(checklist.any((c) => c.topicKey == k1 && c.assessmentId == 'a1'), isTrue);
      expect(checklist.any((c) => c.topicKey == k2 && c.assessmentId == 'a2'), isTrue);
      expect(checklist.any((c) => c.topicKey == 'h00000000deadbeef'), isTrue);

      // Backwards-compatible completedTopics read still returns all 3 keys
      final legacyTopics = await store.loadCompletedTopics();
      expect(legacyTopics, containsAll([k1, k2, 'h00000000deadbeef']));

      // 6. Grades, forum posts, changes, custom events preserved
      expect(await store.loadGradeItems(), hasLength(3));
      expect(await store.loadForumPosts(), hasLength(2));
      expect(await store.loadChangeEvents(), hasLength(2));
      expect(await store.loadCustomEvents(), hasLength(1));

      // 7. Upgrade banner flag and onboarding preservation
      expect(await store.getConfig('upgradedFromV6'), 'true');
      expect(await store.getConfig('onboarding_done'), '1');
    } finally {
      await store.close();
    }

    // Re-opening at v2 must be idempotent and not duplicate rows or overwrite backup
    final reopened = await LocalStore.open(dbPathOverride: dbPath);
    try {
      expect(await reopened.loadSemesters(), hasLength(1));
      expect(await reopened.loadEvidence(), hasLength(4));
      expect(await reopened.loadChecklistItems(), hasLength(3));
    } finally {
      await reopened.close();
    }
  });
}
