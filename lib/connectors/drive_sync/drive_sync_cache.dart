import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/backup/backup_payload.dart';
import '../../core/models/models.dart';

/// Data-only personal backup payload synced via Google Drive `appDataFolder`
/// or local JSON export/import.
///
/// Security invariant: NEVER contains OAuth tokens, Moodle tokens, passwords,
/// Gemini API keys, or potentially token-bearing `.ics` feed URLs.
class PersonalBackupPayload {
  const PersonalBackupPayload({
    required this.schemaVersion,
    required this.updatedAtIso,
    required this.schedule,
    required this.completedTopicKeys,
    required this.customEvents,
    required this.themeMode,
  });

  static const int currentSchema = 6;

  final int schemaVersion;
  final String updatedAtIso;
  final ScheduleData schedule;
  final List<String> completedTopicKeys;
  final List<CustomCalendarEvent> customEvents;
  final AppThemeMode themeMode;

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'updatedAtIso': updatedAtIso,
    'schedule': schedule.toJson(),
    'completedTopicKeys': completedTopicKeys,
    'customEvents': customEvents.map((e) => e.toJson()).toList(),
    'themeMode': themeMode.name,
  };

  factory PersonalBackupPayload.fromJson(Map<String, dynamic> json) {
    final rawVer = json['schemaVersion'];
    if (rawVer is! num || rawVer.toInt() < 1 || rawVer.toInt() > currentSchema) {
      throw FormatException('Unsupported or missing QuizRadar backup schemaVersion: $rawVer');
    }
    final rawSchedule = json['schedule'];
    if (rawSchedule is! Map<String, dynamic>) {
      throw const FormatException('Backup JSON is missing a valid "schedule" object.');
    }
    return PersonalBackupPayload(
      schemaVersion: rawVer.toInt(),
      updatedAtIso: json['updatedAtIso'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      schedule: ScheduleData.fromJson(rawSchedule),
      completedTopicKeys: (json['completedTopicKeys'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      customEvents: (json['customEvents'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CustomCalendarEvent.fromJson)
          .toList(),
      themeMode: AppThemeMode.fromString(json['themeMode'] as String?),
    );
  }
}

/// Non-secret metadata cached in `kv['drive_sync_cache']` to avoid redundant
/// Drive `files.list` lookups, unchanged re-uploads, and unchanged downloads.
class DriveSyncCache {
  const DriveSyncCache({
    this.v2FileId,
    this.lastUploadedSha256,
    this.lastRemoteMd5,
    this.lastRemoteModifiedTime,
  });

  static const String configKey = 'drive_sync_cache';

  final String? v2FileId;
  final String? lastUploadedSha256;
  final String? lastRemoteMd5;
  final String? lastRemoteModifiedTime;

  bool get isEmpty =>
      (v2FileId == null || v2FileId!.isEmpty) &&
      (lastUploadedSha256 == null || lastUploadedSha256!.isEmpty) &&
      (lastRemoteMd5 == null || lastRemoteMd5!.isEmpty) &&
      (lastRemoteModifiedTime == null || lastRemoteModifiedTime!.isEmpty);

  DriveSyncCache copyWith({
    String? v2FileId,
    String? lastUploadedSha256,
    String? lastRemoteMd5,
    String? lastRemoteModifiedTime,
  }) => DriveSyncCache(
    v2FileId: v2FileId ?? this.v2FileId,
    lastUploadedSha256: lastUploadedSha256 ?? this.lastUploadedSha256,
    lastRemoteMd5: lastRemoteMd5 ?? this.lastRemoteMd5,
    lastRemoteModifiedTime: lastRemoteModifiedTime ?? this.lastRemoteModifiedTime,
  );

  Map<String, dynamic> toJson() => {
    if (v2FileId != null) 'v2FileId': v2FileId,
    if (lastUploadedSha256 != null) 'lastUploadedSha256': lastUploadedSha256,
    if (lastRemoteMd5 != null) 'lastRemoteMd5': lastRemoteMd5,
    if (lastRemoteModifiedTime != null)
      'lastRemoteModifiedTime': lastRemoteModifiedTime,
  };

  factory DriveSyncCache.fromJson(Map<String, dynamic> json) => DriveSyncCache(
    v2FileId: json['v2FileId'] as String?,
    lastUploadedSha256: json['lastUploadedSha256'] as String?,
    lastRemoteMd5: json['lastRemoteMd5'] as String?,
    lastRemoteModifiedTime: json['lastRemoteModifiedTime'] as String?,
  );

  String encodeJson() => jsonEncode(toJson());

  static DriveSyncCache decodeJson(String? raw) {
    if (raw == null || raw.isEmpty) return const DriveSyncCache();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return DriveSyncCache.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const DriveSyncCache();
  }
}

class DrivePushResult {
  const DrivePushResult({
    required this.skipped,
    required this.cache,
    this.bytesUploaded = 0,
  });

  final bool skipped;
  final DriveSyncCache cache;
  final int bytesUploaded;
}

class DrivePullResult {
  const DrivePullResult({
    required this.payload,
    required this.unchanged,
    required this.cache,
  });

  final BackupPayloadV2? payload;
  final bool unchanged;
  final DriveSyncCache cache;
}

/// Computes a deterministic SHA-256 of backup content excluding volatile
/// `updatedAtIso`, so identical local state hashes identically across syncs.
String computeCanonicalBackupSha256(Map<String, dynamic> jsonMap) {
  final canonical = Map<String, dynamic>.from(jsonMap)..remove('updatedAtIso');
  return sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
}

/// Compresses a JSON backup payload with gzip for compact Drive uploads.
Uint8List encodeBackupGzip(Map<String, dynamic> jsonMap) =>
    Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(jsonMap))));

/// Decodes a Drive backup response, auto-detecting gzip magic bytes
/// (`0x1f 0x8b`) vs plain UTF-8 JSON for full backward/forward compatibility.
Map<String, dynamic> decodeBackupResponse(dynamic data) {
  if (data is Map<String, dynamic>) return data;
  if (data is Map) return Map<String, dynamic>.from(data);
  if (data is String) {
    return Map<String, dynamic>.from(jsonDecode(data) as Map);
  }
  if (data is List<int>) {
    final isGzip = data.length >= 2 && data[0] == 0x1f && data[1] == 0x8b;
    final decodedBytes = isGzip ? gzip.decode(data) : data;
    final text = utf8.decode(decodedBytes);
    return Map<String, dynamic>.from(jsonDecode(text) as Map);
  }
  throw const FormatException('Unexpected Drive backup response format.');
}
