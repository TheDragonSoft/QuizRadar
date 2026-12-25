import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/drive_sync/drive_merge.dart';
import 'package:quizradar/core/backup/backup_service.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/db/local_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/quiet_hours_config.dart';
import 'package:quizradar/platform/secure_store.dart';

class _LiveSecrets extends SecureSecretStore {
  static const moodle = 'moodle_super_secret_token_987654';
  static const gmailAccess = 'ya29.a0AfH6SM_secret_access_token_1234567890';
  static const gmailRefresh = '1//0g_secret_refresh_token_abcdef';
  static const gemini = 'AIzaSyD1234567890abcdefghijklmnopqrstuvwx';

  @override Future<String?> readMoodleToken() async => moodle;
  @override Future<void> writeMoodleToken(String t) async {}
  @override Future<void> clearMoodleToken() async {}
  @override Future<String?> readGmailAccessToken() async => gmailAccess;
  @override Future<void> writeGmailAccessToken(String t) async {}
  @override Future<String?> readGmailRefreshToken() async => gmailRefresh;
  @override Future<void> writeGmailRefreshToken(String t) async {}
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => gemini;
  @override Future<void> writeGeminiApiKey(String k) async {}
  @override Future<void> clearGeminiApiKey() async {}
  @override Future<void> clearAll() async {}
}

void main() {
  const service = BackupService();

  group('EncryptedArchive AES-256-GCM .qradar codec (UC-11.3 & UC-11.4)', () {
    test('encrypts and decrypts UTF-8 payload accurately with QRDR magic header', () async {
      const sample = '{"formatVersion":2,"note":"Electronic Design Automation — الامتحان"}';
      final bytes = await EncryptedArchive.encrypt(
        sample,
        'observatory-pass-42',
        iterations: 2000, // Fast test iterations; prod default is 100,000
      );
      expect(EncryptedArchive.isEncryptedArchive(bytes), isTrue);
      expect(utf8.decode(bytes.sublist(0, 4)), 'QRDR');

      final restored = await EncryptedArchive.decrypt(bytes, 'observatory-pass-42');
      expect(restored, sample);
    });

    test('wrong passphrase and tampered ciphertext both throw authOrCorrupt', () async {
      final bytes = await EncryptedArchive.encrypt(
        '{"formatVersion":2}',
        'correct-passphrase',
        iterations: 2000,
      );

      await expectLater(
        () => EncryptedArchive.decrypt(bytes, 'wrong-passphrase'),
        throwsA(isA<BackupException>().having((e) => e.code, 'code', BackupErrorCode.authOrCorrupt)),
      );

      final tampered = Uint8List.fromList(bytes);
      tampered[tampered.length - 3] ^= 0xFF;
      await expectLater(
        () => EncryptedArchive.decrypt(tampered, 'correct-passphrase'),
        throwsA(isA<BackupException>().having((e) => e.code, 'code', BackupErrorCode.authOrCorrupt)),
      );
    });
  });

  group('PrivacyScrub & BackupService round-trip (UC-11.1, UC-11.3, UC-11.4)', () {
    test('PrivacyScrub blocks Google API keys, OAuth tokens, and query secrets', () {
      expect(
        () => PrivacyScrub.assertNoSecrets('{"note":"AIzaSyD1234567890abcdefghijklmnopqrstuvwx"}'),
        throwsA(isA<BackupException>().having((e) => e.code, 'code', BackupErrorCode.privacyViolation)),
      );
      expect(
        () => PrivacyScrub.assertNoSecrets('{"url":"https://lms.edu?wstoken=secret123"}'),
        throwsA(isA<BackupException>().having((e) => e.code, 'code', BackupErrorCode.privacyViolation)),
      );
      expect(
        () => PrivacyScrub.assertNoSecrets('{"note":"contains_my_live_secret"}', forbiddenSecrets: const ['my_live_secret']),
        throwsA(isA<BackupException>().having((e) => e.code, 'code', BackupErrorCode.privacyViolation)),
      );
    });

    test('export contains ZERO live secrets from SecureSecretStore and restores cleanly in Merge & Replace modes', () async {
      final db = InMemoryStore();
      final secrets = _LiveSecrets();
      await db.saveSemester(const Semester(
        id: 'sem_spring',
        name: 'Spring 2027',
        isActive: true,
        createdAtIso: '2027-01-10T00:00:00Z',
      ));
      await db.switchActiveSemester('sem_spring');
      await db.saveCourses(const [
        Course(id: 'CSE241', name: 'Electronic Design Automation', semesterId: 'sem_spring'),
      ]);
      await db.saveSlot(const ScheduleSlot(
        id: 'sl1',
        courseId: 'CSE241',
        dayIndex: 1,
        startTime: '09:00',
        endTime: '10:30',
        room: 'Hall A',
      ));
      await db.upsertAssessments(const [
        Assessment(id: 'man1', courseId: 'CSE241', title: 'Manual Quiz', type: AssessmentType.classQuiz, source: AssessmentSource.manual, semesterId: 'sem_spring'),
      ]);
      await db.saveCustomEvent(const CustomCalendarEvent(
        id: 'ev1',
        title: 'Study Group',
        dateIso: '2027-04-12',
      ));

      final plainJson = await service.exportPlainJson(db, secrets: secrets);
      expect(plainJson, isNot(contains(_LiveSecrets.moodle)));
      expect(plainJson, isNot(contains(_LiveSecrets.gmailAccess)));
      expect(plainJson, isNot(contains(_LiveSecrets.gmailRefresh)));
      expect(plainJson, isNot(contains(_LiveSecrets.gemini)));

      final encrypted = await service.exportEncrypted(
        db,
        'strong-backup-pass',
        secrets: secrets,
        iterations: 2000,
      );
      final inspected = await service.inspectBytes(encrypted, passphrase: 'strong-backup-pass');
      expect(inspected.preview.wasEncrypted, isTrue);
      expect(inspected.preview.courseCount, 1);
      expect(inspected.preview.slotCount, 1);
      expect(inspected.preview.assessmentCount, 1);

      final freshDb = InMemoryStore();
      await freshDb.saveSemester(const Semester(
        id: 'sem_stale',
        name: 'Stale Term',
        isActive: true,
        createdAtIso: '2025-01-01T00:00:00Z',
      ));
      await freshDb.saveCourses(const [
        Course(id: 'STALE101', name: 'Old Course', semesterId: 'sem_spring'),
      ]);
      await service.applyRestore(freshDb, inspected.payload, mode: RestoreMode.replace);
      final restoredSems = await freshDb.loadSemesters();
      expect(restoredSems.map((s) => s.id), isNot(contains('sem_stale')));
      expect(restoredSems.map((s) => s.id), containsAll(['sem_spring', kDefaultSemesterId]));
      expect((await freshDb.loadCourses(semesterId: 'sem_spring')).map((c) => c.id), ['CSE241']);
      expect((await freshDb.loadSlots(semesterId: 'sem_spring')).length, 1);
      expect((await freshDb.loadCustomEvents()).length, 1);

      // Verify real SQLite LocalStore atomic Replace wipes surviving sem_default stale data + UTF-8 Arabic
      final sqliteDb = await LocalStore.open(inMemory: true);
      addTearDown(sqliteDb.close);
      await sqliteDb.saveCourses(const [
        Course(id: 'STALE_SQL', name: 'Stale SQLite Course', semesterId: kDefaultSemesterId),
      ]);
      const utf8Payload = BackupPayloadV2(
        updatedAtIso: '2027-04-02T00:00:00Z',
        semesters: [
          Semester(id: kDefaultSemesterId, name: 'الربيع 2027', isActive: true, createdAtIso: '2027-01-01T00:00:00Z'),
        ],
        courses: [Course(id: 'CSE241', name: 'تصميم الدوائر — EDA', semesterId: kDefaultSemesterId)],
        slots: [],
      );
      final encodedBytes = Uint8List.fromList(utf8.encode(jsonEncode(utf8Payload.toJson())));
      final parsedUtf8 = await service.inspectBytes(encodedBytes);
      await service.applyRestore(sqliteDb, parsedUtf8.payload, mode: RestoreMode.replace);
      expect((await sqliteDb.loadSemesters()).map((s) => s.name), ['الربيع 2027']);
      expect((await sqliteDb.loadCourses()).map((c) => c.id), ['CSE241']);
    });

    test('upgrades legacy v6 JSON backup and rejects future formatVersion 99', () async {
      final legacy = jsonEncode({
        'schemaVersion': 6,
        'updatedAtIso': '2026-10-01T00:00:00Z',
        'schedule': {
          'semester': 'Fall 2026',
          'courses': [{'id': 'MATH101', 'name': 'Linear Algebra'}],
          'slots': [{'id': 's1', 'courseId': 'MATH101', 'dayIndex': 0, 'startTime': '08:30', 'endTime': '10:00'}],
        },
      });
      final inspected = await service.inspectBytes(Uint8List.fromList(utf8.encode(legacy)));
      expect(inspected.payload.semesters.first.name, 'Fall 2026');
      expect(inspected.preview.courseCount, 1);

      final future = Uint8List.fromList(utf8.encode('{"formatVersion":99,"updatedAtIso":"2030-01-01T00:00:00Z"}'));
      await expectLater(
        () => service.inspectBytes(future),
        throwsA(isA<BackupException>().having((e) => e.code, 'code', BackupErrorCode.unsupportedVersion)),
      );
    });
  });

  group('DriveBackupMerger (UC-11.2)', () {
    test('auto-merges non-conflicting additions and flags divergent same-entity edits', () {
      const local = BackupPayloadV2(
        updatedAtIso: '2027-04-02T12:00:00Z',
        semesters: [Semester(id: 'sem1', name: 'Spring 2027', isActive: true, createdAtIso: '2027-01-01T00:00:00Z')],
        courses: [
          Course(id: 'CSE241', name: 'EDA Local Name', studentSection: 'Sec 1'),
          Course(id: 'CSE252', name: 'Embedded Systems'),
        ],
        slots: [],
        quietHours: QuietHoursConfig(),
      );
      const remote = BackupPayloadV2(
        updatedAtIso: '2027-04-02T10:00:00Z',
        semesters: [Semester(id: 'sem1', name: 'Spring 2027', isActive: true, createdAtIso: '2027-01-01T00:00:00Z')],
        courses: [
          Course(id: 'CSE241', name: 'EDA Remote Name', studentSection: 'Sec 2'),
          Course(id: 'CSE263', name: 'Machine Learning'),
        ],
        slots: [],
        quietHours: QuietHoursConfig(),
      );

      final plan = DriveBackupMerger.analyze(local: local, remote: remote);
      expect(plan.hasConflicts, isTrue);
      expect(plan.conflicts.length, 1);
      expect(plan.conflicts.first.entityId, 'CSE241');
      // Union preserves both non-conflicting device additions
      expect(plan.mergedPayload.courses.map((c) => c.id), containsAll(['CSE241', 'CSE252', 'CSE263']));
      // Remote payload preserved intact for "Restore remote" choice
      expect(plan.remotePayload.courses.firstWhere((c) => c.id == 'CSE241').name, 'EDA Remote Name');
    });
  });
}
