import '../models/models.dart';
import '../../platform/quiet_hours_config.dart';

enum BackupErrorCode {
  authOrCorrupt,
  unsupportedVersion,
  invalidFormat,
  privacyViolation,
}

class BackupException implements Exception {
  const BackupException(this.code, this.message);
  final BackupErrorCode code;
  final String message;

  @override
  String toString() => message;
}

/// Mandatory privacy gate verifying ZERO secrets/tokens leak into Drive or
/// local backup payloads (`UC-11.1`, `UC-11.3`).
class PrivacyScrub {
  static final _googleApiKeyRe = RegExp(r'AIza[0-9A-Za-z\-_]{35}');
  static final _googleAccessRe = RegExp(r'ya29\.[0-9A-Za-z\-_]{20,}');
  static final _googleRefreshRe = RegExp(r'1//[0-9A-Za-z\-_]{20,}');
  static final _ciSecretRe = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]{16,}|"(?:wstoken|access_token|refresh_token|moodleToken|geminiApiKey|clientSecret)"\s*:\s*"[^"]+"|[?&](?:token|wstoken|private_token|secret|key)=[^&\s"]+',
    caseSensitive: false,
  );

  static void assertNoSecrets(
    String rawJson, {
    Iterable<String> forbiddenSecrets = const [],
  }) {
    for (final secret in forbiddenSecrets) {
      final clean = secret.trim();
      if (clean.length >= 6 && rawJson.contains(clean)) {
        throw const BackupException(
          BackupErrorCode.privacyViolation,
          'Backup aborted: a private token or key was detected in the payload.',
        );
      }
    }
    if ((rawJson.contains('AIza') && _googleApiKeyRe.hasMatch(rawJson)) ||
        (rawJson.contains('ya29.') && _googleAccessRe.hasMatch(rawJson)) ||
        (rawJson.contains('1//') && _googleRefreshRe.hasMatch(rawJson)) ||
        _ciSecretRe.hasMatch(rawJson)) {
      throw const BackupException(
        BackupErrorCode.privacyViolation,
        'Backup aborted: a secret pattern was detected in the payload.',
      );
    }
  }
}

/// Schema-versioned v7 personal backup payload (`formatVersion: 2`) with
/// lossless in-memory upgrader for legacy v4/v6 JSON backups (`UC-11.4`).
class BackupPayloadV2 {
  const BackupPayloadV2({
    required this.updatedAtIso,
    required this.semesters,
    required this.courses,
    required this.slots,
    this.exceptions = const [],
    this.assessments = const [],
    this.overrides = const [],
    this.checklistItems = const [],
    this.customEvents = const [],
    this.completedTopicKeys = const [],
    this.themeMode = AppThemeMode.obsidianNight,
    this.quietHours = const QuietHoursConfig(),
    this.sourceFormatVersion = currentFormatVersion,
  });

  static const int currentFormatVersion = 2;

  final String updatedAtIso;
  final List<Semester> semesters;
  final List<Course> courses;
  final List<ScheduleSlot> slots;
  final List<ScheduleException> exceptions;
  final List<Assessment> assessments;
  final List<AssessmentOverride> overrides;
  final List<ChecklistItem> checklistItems;
  final List<CustomCalendarEvent> customEvents;
  final List<String> completedTopicKeys;
  final AppThemeMode themeMode;
  final QuietHoursConfig quietHours;
  final int sourceFormatVersion;

  Map<String, dynamic> toJson() => {
    'formatVersion': currentFormatVersion,
    'schemaVersion': 6,
    'updatedAtIso': updatedAtIso,
    'semesters': semesters.map((s) => s.toJson()).toList(),
    'schedule': ScheduleData(courses: courses, slots: slots).toJson(),
    'scheduleExceptions': exceptions.map((e) => e.toJson()).toList(),
    'assessments': assessments.map((a) => a.toJson()).toList(),
    'overrides': overrides.map((o) => o.toJson()).toList(),
    'checklistItems': checklistItems.map((c) => c.toJson()).toList(),
    'customEvents': customEvents.map((e) => e.toJson()).toList(),
    'completedTopicKeys': completedTopicKeys,
    'themeMode': themeMode.name,
    'quietHours': quietHours.toJson(),
  };

  factory BackupPayloadV2.fromJson(Map<String, dynamic> json) {
    final fmtVer = (json['formatVersion'] as num?)?.toInt();
    if (fmtVer != null && fmtVer > currentFormatVersion) {
      throw const BackupException(
        BackupErrorCode.unsupportedVersion,
        'This backup was created by a newer version of QuizRadar. Update the app to restore it.',
      );
    }
    final schemaVer = (json['schemaVersion'] as num?)?.toInt();
    final isLegacyV4 = fmtVer == null &&
        schemaVer == null &&
        (json['courses'] is List || json['assessments'] is List || json['schedule'] is Map);

    if (fmtVer == null && !isLegacyV4 && (schemaVer == null || schemaVer < 1 || schemaVer > 6)) {
      throw const BackupException(
        BackupErrorCode.invalidFormat,
        'This file is not a valid QuizRadar backup.',
      );
    }

    final scheduleMap = json['schedule'] as Map<String, dynamic>?;
    final schedule = scheduleMap != null
        ? ScheduleData.fromJson(scheduleMap)
        : ScheduleData(
            courses: (json['courses'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(Course.fromJson)
                .toList(),
            slots: (json['slots'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(ScheduleSlot.fromJson)
                .toList(),
          );

    final semestersRaw = (json['semesters'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Semester.fromJson)
        .toList();

    final semesters = semestersRaw.isNotEmpty
        ? semestersRaw
        : [
            Semester(
              id: kDefaultSemesterId,
              name: schedule.semester?.trim().isNotEmpty == true
                  ? schedule.semester!.trim()
                  : kDefaultSemesterName,
              isActive: true,
              createdAtIso: json['updatedAtIso'] as String? ?? DateTime.now().toUtc().toIso8601String(),
            ),
          ];

    return BackupPayloadV2(
      updatedAtIso: json['updatedAtIso'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      semesters: semesters,
      courses: schedule.courses,
      slots: schedule.slots,
      exceptions: (json['scheduleExceptions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ScheduleException.fromJson)
          .toList(),
      assessments: (json['assessments'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Assessment.fromJson)
          .toList(),
      overrides: (json['overrides'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AssessmentOverride.fromJson)
          .toList(),
      checklistItems: (json['checklistItems'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ChecklistItem.fromJson)
          .toList(),
      customEvents: (json['customEvents'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CustomCalendarEvent.fromJson)
          .toList(),
      completedTopicKeys: (json['completedTopicKeys'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      themeMode: AppThemeMode.fromString(json['themeMode'] as String?),
      quietHours: json['quietHours'] is Map<String, dynamic>
          ? QuietHoursConfig.fromJson(json['quietHours'] as Map<String, dynamic>)
          : const QuietHoursConfig(),
      sourceFormatVersion: fmtVer ?? (isLegacyV4 ? 4 : (schemaVer ?? 1)),
    );
  }
}
