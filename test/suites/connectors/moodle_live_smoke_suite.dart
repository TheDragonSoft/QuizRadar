import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/connector.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/diff/diff_engine.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/state/sync_reconcile_helper.dart';

/// Opt-in live Moodle integration smoke suite (`UC-05.1`–`05.6`).
///
/// Strictly skipped in CI and normal `flutter test` runs so zero credentials
/// ever live in the repository. Run manually against a real Moodle server via:
/// ```bash
/// RUN_LIVE_MOODLE_TEST=1 \
///   MOODLE_TEST_URL=https://e-learning.youruni.edu \
///   MOODLE_TEST_USERNAME=... \
///   MOODLE_TEST_PASSWORD=... \
///   flutter test --no-pub test/suites/connectors/moodle_live_smoke_suite.dart
/// ```
/// (Or pass `MOODLE_TEST_TOKEN` instead of username/password, or `*_FILE` env
/// vars pointing to temporary secret files.)
String _readEnvOrFile(String key) {
  final filePath = Platform.environment['${key}_FILE']?.trim() ?? '';
  if (filePath.isNotEmpty) {
    final f = File(filePath);
    if (f.existsSync()) return f.readAsStringSync().trim();
  }
  return Platform.environment[key]?.trim() ?? '';
}

void main() {
  final enabled = Platform.environment['RUN_LIVE_MOODLE_TEST'] == '1';

  test(
    'Live Moodle smoke: auth, fast sync, SQLite persistence, zero raw PHP errors & Run 2 idempotency',
    skip: !enabled,
    () async {
      // Restore real HTTP inside `flutter_test` when explicitly running live smoke.
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final rawUrl = _readEnvOrFile('MOODLE_TEST_URL');
      final envToken = _readEnvOrFile('MOODLE_TEST_TOKEN');
      final username = _readEnvOrFile('MOODLE_TEST_USERNAME');
      final password = _readEnvOrFile('MOODLE_TEST_PASSWORD');

      expect(rawUrl, isNotEmpty, reason: 'Set MOODLE_TEST_URL (or MOODLE_TEST_URL_FILE).');
      expect(
        envToken.isNotEmpty || (username.isNotEmpty && password.isNotEmpty),
        isTrue,
        reason: 'Set MOODLE_TEST_TOKEN or MOODLE_TEST_USERNAME + MOODLE_TEST_PASSWORD.',
      );

      final client = MoodleClient();
      final cleanUrl = MoodleClient.normalizeBaseUrl(rawUrl);
      final token = envToken.isNotEmpty
          ? envToken
          : await client.loginWithPassword(
              baseUrl: cleanUrl,
              username: username,
              password: password,
            );
      expect(token, isNotEmpty);

      final info = await client.fetchSiteInfo(baseUrl: cleanUrl, token: token);
      expect(info.userId, greaterThan(0));
      expect(info.siteName, isNotEmpty);

      final nowUtc = DateTime.now().toUtc();
      final sw1 = Stopwatch()..start();
      final p1 = await client.syncAll(
        baseUrl: cleanUrl,
        token: token,
        existingSchedule: const ScheduleData(),
        nowUtc: nowUtc,
        cachedUserId: info.userId,
        parseForumAnnouncements: true,
      );
      sw1.stop();

      expect(p1.isAuthExpired, isFalse);
      expect(p1.errorKind, ConnectorErrorKind.none);
      expect(p1.errors, isEmpty, reason: 'Live sync reported errors: ${p1.errors}');
      expect(sw1.elapsed, lessThan(const Duration(seconds: 45)));
      expect(p1.courses, isNotEmpty);

      for (final note in p1.notes) {
        expect(note, isNot(contains('Attempt to modify property')));
        expect(note, isNot(contains('Call to a member function')));
      }
      for (final c in p1.courses) {
        expect(c.displayName.trim(), isNotEmpty);
      }
      for (final a in p1.assessments) {
        if (a.dateIso != null) {
          expect(a.dateIso, isNot(startsWith('1970-')), reason: 'INV-01 epoch-0 date on ${a.id}');
        }
      }

      // Persist through real SQLite and verify immediate Run 2 strict idempotency
      final sqlite = await LocalStore.open(inMemory: true);
      addTearDown(sqlite.close);
      const reconciler = SyncReconcileHelper();
      const diff = DiffEngine();

      await sqlite.saveCourses(p1.courses);
      final rec1 = await reconciler.reconcileAndPersist(
        db: sqlite,
        semesterId: kDefaultSemesterId,
        incoming: p1.assessments,
        nowUtc: nowUtc,
      );
      await sqlite.upsertGradeItems(p1.grades);
      await sqlite.upsertForumPosts(p1.forumPosts);
      expect(rec1.conflictChanges, isEmpty);

      final prevCourses = await sqlite.loadCourses();
      final prevAssess = await sqlite.loadAssessments();
      final prevGrades = await sqlite.loadGradeItems();
      final prevPosts = await sqlite.loadForumPosts();

      final p2 = await client.syncAll(
        baseUrl: cleanUrl,
        token: token,
        existingSchedule: ScheduleData(courses: prevCourses),
        nowUtc: nowUtc.add(const Duration(minutes: 1)),
        cachedUserId: info.userId,
        previousSubmissionStatuses: {for (final a in prevAssess) a.id: a.submissionStatus},
        parseForumAnnouncements: true,
      );
      expect(p2.errors, isEmpty);

      final diffs = diff.diffMoodle(
        isBaseline: false,
        nowUtc: nowUtc.add(const Duration(minutes: 1)),
        previousAssessments: prevAssess,
        nextAssessments: p2.assessments,
        previousGrades: prevGrades,
        nextGrades: p2.grades,
        previousPosts: prevPosts,
        nextPosts: p2.forumPosts,
      );
      final rec2 = await reconciler.reconcileAndPersist(
        db: sqlite,
        semesterId: kDefaultSemesterId,
        incoming: p2.assessments,
        nowUtc: nowUtc.add(const Duration(minutes: 1)),
      );

      expect(diffs, isEmpty, reason: 'Unexpected diffs on immediate re-sync: ${diffs.map((d) => "${d.kind.name}:${d.title}").toList()}');
      expect(rec2.conflictChanges, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
