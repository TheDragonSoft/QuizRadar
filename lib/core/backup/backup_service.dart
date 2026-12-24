import 'dart:convert';
import 'dart:typed_data';

import '../db/app_store.dart';
import '../models/models.dart';
import '../../platform/notification_planner.dart';
import '../../platform/secure_store.dart';
import 'encrypted_archive.dart';

export 'encrypted_archive.dart';

enum RestoreMode { merge, replace }

/// Exact pre-commit counts displayed to the user before restoring (`UC-11.4`).
class RestorePreview {
  const RestorePreview({
    required this.semesterCount,
    required this.courseCount,
    required this.slotCount,
    required this.exceptionCount,
    required this.assessmentCount,
    required this.checklistCount,
    required this.customEventCount,
    required this.updatedAtIso,
    required this.sourceFormatVersion,
    required this.wasEncrypted,
  });

  final int semesterCount;
  final int courseCount;
  final int slotCount;
  final int exceptionCount;
  final int assessmentCount;
  final int checklistCount;
  final int customEventCount;
  final String updatedAtIso;
  final int sourceFormatVersion;
  final bool wasEncrypted;

  String summaryLine() {
    String p(int n, String s, String pl) => '$n ${n == 1 ? s : pl}';
    return [
      p(semesterCount, 'semester', 'semesters'),
      p(courseCount, 'course', 'courses'),
      p(slotCount, 'slot', 'slots'),
      p(assessmentCount, 'assessment', 'assessments'),
      p(checklistCount, 'checklist item', 'checklist items'),
    ].join(', ');
  }
}

/// Orchestrates privacy-scrubbed backup creation, pre-commit inspection,
/// encrypted `.qradar` export/import, and atomic restore (`UC-11.1`–`11.4`).
class BackupService {
  const BackupService();

  Future<BackupPayloadV2> buildPayload(
    AppStore db, {
    SecureSecretStore? secrets,
  }) async {
    final semesters = await db.loadSemesters();
    final courses = await db.loadCourses();
    final slots = await db.loadSlots();
    final exceptions = await db.loadScheduleExceptions();
    final allAssessments = await db.loadAssessments();
    final overridesMap = await db.loadOverrides();
    final personalAssessments = allAssessments
        .where((a) => a.source == AssessmentSource.manual || overridesMap.containsKey(a.id))
        .toList();
    final checklist = await db.loadChecklistItems();
    final customEvents = await db.loadCustomEvents();
    final completed = (await db.loadCompletedTopics()).toList()..sort();
    final theme = AppThemeMode.fromString(await db.getConfig('theme_mode'));
    final quiet = QuietHoursConfig.decodeOrDefault(await db.getConfig('quiet_hours_json'));

    final payload = BackupPayloadV2(
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      semesters: semesters,
      courses: courses,
      slots: slots,
      exceptions: exceptions,
      assessments: personalAssessments,
      overrides: overridesMap.values.toList(),
      checklistItems: checklist,
      customEvents: customEvents,
      completedTopicKeys: completed,
      themeMode: theme,
      quietHours: quiet,
    );

    final forbidden = <String>[];
    if (secrets != null) {
      for (final v in [
        await secrets.readMoodleToken(),
        await secrets.readGmailAccessToken(),
        await secrets.readGmailRefreshToken(),
        await secrets.readGeminiApiKey(),
      ]) {
        if (v != null && v.trim().isNotEmpty) forbidden.add(v.trim());
      }
    }
    PrivacyScrub.assertNoSecrets(
      jsonEncode(payload.toJson()),
      forbiddenSecrets: forbidden,
    );
    return payload;
  }

  Future<Uint8List> exportEncrypted(
    AppStore db,
    String passphrase, {
    SecureSecretStore? secrets,
    int iterations = EncryptedArchive.defaultIterations,
  }) async {
    final payload = await buildPayload(db, secrets: secrets);
    final jsonText = const JsonEncoder.withIndent('  ').convert(payload.toJson());
    return EncryptedArchive.encrypt(jsonText, passphrase, iterations: iterations);
  }

  Future<String> exportPlainJson(
    AppStore db, {
    SecureSecretStore? secrets,
  }) async {
    final payload = await buildPayload(db, secrets: secrets);
    return const JsonEncoder.withIndent('  ').convert(payload.toJson());
  }

  /// Pure pre-commit inspector — decrypts (if `.qradar`) and parses without
  /// touching SQLite (`UC-11.4`).
  Future<({BackupPayloadV2 payload, RestorePreview preview})> inspectBytes(
    Uint8List bytes, {
    String? passphrase,
  }) async {
    final encrypted = EncryptedArchive.isEncryptedArchive(bytes);
    final String rawJson;
    if (encrypted) {
      if (passphrase == null || passphrase.isEmpty) {
        throw const BackupException(
          BackupErrorCode.authOrCorrupt,
          'Enter the passphrase for this encrypted backup.',
        );
      }
      rawJson = await EncryptedArchive.decrypt(bytes, passphrase);
    } else {
      try {
        rawJson = utf8.decode(bytes);
      } catch (_) {
        throw const BackupException(
          BackupErrorCode.invalidFormat,
          'Could not read this backup file.',
        );
      }
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const BackupException(
        BackupErrorCode.invalidFormat,
        'Backup file is not valid JSON.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const BackupException(
        BackupErrorCode.invalidFormat,
        'Backup file has an unexpected root structure.',
      );
    }

    final payload = BackupPayloadV2.fromJson(decoded);
    final preview = RestorePreview(
      semesterCount: payload.semesters.length,
      courseCount: payload.courses.length,
      slotCount: payload.slots.length,
      exceptionCount: payload.exceptions.length,
      assessmentCount: payload.assessments.length,
      checklistCount: payload.checklistItems.length + payload.completedTopicKeys.length,
      customEventCount: payload.customEvents.length,
      updatedAtIso: payload.updatedAtIso,
      sourceFormatVersion: payload.sourceFormatVersion,
      wasEncrypted: encrypted,
    );
    return (payload: payload, preview: preview);
  }

  /// Atomically applies a verified [BackupPayloadV2] in Merge or Replace mode.
  Future<void> applyRestore(
    AppStore db,
    BackupPayloadV2 payload, {
    RestoreMode mode = RestoreMode.merge,
  }) => db.applyBackupRestoreAtomic(
    payload,
    replace: mode == RestoreMode.replace,
  );
}
