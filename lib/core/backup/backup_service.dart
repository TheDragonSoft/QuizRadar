import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import '../db/app_store.dart';
import '../models/models.dart';
import '../perf/perf_monitor.dart';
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

  Future<({BackupPayloadV2 payload, List<String> forbidden})>
  _loadPayloadAndSecrets(AppStore db, {SecureSecretStore? secrets}) async {
    final semestersF = db.loadSemesters();
    final coursesF = db.loadCourses();
    final slotsF = db.loadSlots();
    final exceptionsF = db.loadScheduleExceptions();
    final assessmentsF = db.loadAssessments();
    final overridesF = db.loadOverrides();
    final checklistF = db.loadChecklistItems();
    final customEventsF = db.loadCustomEvents();
    final completedF = db.loadCompletedTopics();
    final themeF = db.getConfig('theme_mode');
    final quietF = db.getConfig('quiet_hours_json');
    final secretF = secrets == null
        ? Future<List<String?>>.value(const [])
        : Future.wait<String?>([
            secrets.readMoodleToken(),
            secrets.readGmailAccessToken(),
            secrets.readGmailRefreshToken(),
            secrets.readGeminiApiKey(),
          ]);

    final (
      (
        semesters,
        courses,
        slots,
        exceptions,
        allAssessments,
        overridesMap,
      ),
      (
        checklist,
        customEvents,
        completedSet,
        themeRaw,
        quietRaw,
        rawSecrets,
      ),
    ) = await (
      (
        semestersF,
        coursesF,
        slotsF,
        exceptionsF,
        assessmentsF,
        overridesF,
      ).wait,
      (
        checklistF,
        customEventsF,
        completedF,
        themeF,
        quietF,
        secretF,
      ).wait,
    ).wait;

    final personalAssessments = allAssessments
        .where(
          (a) =>
              a.source == AssessmentSource.manual ||
              overridesMap.containsKey(a.id),
        )
        .toList();
    final completed = completedSet.toList()..sort();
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
      themeMode: AppThemeMode.fromString(themeRaw),
      quietHours: QuietHoursConfig.decodeOrDefault(quietRaw),
    );
    final forbidden = <String>[
      for (final v in rawSecrets)
        if (v != null && v.trim().isNotEmpty) v.trim(),
    ];
    return (payload: payload, forbidden: forbidden);
  }

  Future<BackupPayloadV2> buildPayload(
    AppStore db, {
    SecureSecretStore? secrets,
  }) async {
    final loaded = await _loadPayloadAndSecrets(db, secrets: secrets);
    final payload = loaded.payload;
    final forbidden = loaded.forbidden;
    await Isolate.run(() {
      PrivacyScrub.assertNoSecrets(
        jsonEncode(payload.toJson()),
        forbiddenSecrets: forbidden,
      );
    });
    return payload;
  }

  Future<Uint8List> exportEncrypted(
    AppStore db,
    String passphrase, {
    SecureSecretStore? secrets,
    int iterations = EncryptedArchive.defaultIterations,
  }) async {
    final loaded = await _loadPayloadAndSecrets(db, secrets: secrets);
    final payload = loaded.payload;
    final forbidden = loaded.forbidden;
    return Isolate.run(() async {
      final jsonText = const JsonEncoder.withIndent('  ').convert(payload.toJson());
      PrivacyScrub.assertNoSecrets(jsonText, forbiddenSecrets: forbidden);
      return EncryptedArchive.encryptDirect(
        jsonText,
        passphrase,
        iterations: iterations,
      );
    });
  }

  Future<String> exportPlainJson(
    AppStore db, {
    SecureSecretStore? secrets,
  }) => PerfMonitor.instance.measureAsync(
    'backup.export_plain_json',
    PerfCategory.backup,
    () async {
      final loaded = await _loadPayloadAndSecrets(db, secrets: secrets);
      final payload = loaded.payload;
      final forbidden = loaded.forbidden;
      return Isolate.run(() {
        final jsonText =
            const JsonEncoder.withIndent('  ').convert(payload.toJson());
        PrivacyScrub.assertNoSecrets(jsonText, forbiddenSecrets: forbidden);
        return jsonText;
      });
    },
  );

  /// Pure pre-commit inspector — decrypts (if `.qradar`) and parses off the UI
  /// thread in a single `Isolate.run` without touching SQLite (`UC-11.4`).
  Future<({BackupPayloadV2 payload, RestorePreview preview})> inspectBytes(
    Uint8List bytes, {
    String? passphrase,
  }) => PerfMonitor.instance.measureAsync(
    'backup.inspect_bytes',
    PerfCategory.backup,
    () async {
      final encrypted = EncryptedArchive.isEncryptedArchive(bytes);
      if (encrypted && (passphrase == null || passphrase.isEmpty)) {
        throw const BackupException(
          BackupErrorCode.authOrCorrupt,
          'Enter the passphrase for this encrypted backup.',
        );
      }
      return Isolate.run(() async {
        final String rawJson;
        if (encrypted) {
          rawJson = await EncryptedArchive.decryptDirect(bytes, passphrase!);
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
          checklistCount:
              payload.checklistItems.length + payload.completedTopicKeys.length,
          customEventCount: payload.customEvents.length,
          updatedAtIso: payload.updatedAtIso,
          sourceFormatVersion: payload.sourceFormatVersion,
          wasEncrypted: encrypted,
        );
        return (payload: payload, preview: preview);
      });
    },
  );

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
