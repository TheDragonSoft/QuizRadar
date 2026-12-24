import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';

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
      throw FormatException(
        'Unsupported or missing QuizRadar backup schemaVersion: $rawVer',
      );
    }
    final rawSchedule = json['schedule'];
    if (rawSchedule is! Map<String, dynamic>) {
      throw const FormatException('Backup JSON is missing a valid "schedule" object.');
    }
    return PersonalBackupPayload(
      schemaVersion: rawVer.toInt(),
      updatedAtIso:
          json['updatedAtIso'] as String? ?? DateTime.now().toUtc().toIso8601String(),
      schedule: ScheduleData.fromJson(rawSchedule),
      completedTopicKeys:
          (json['completedTopicKeys'] as List<dynamic>? ?? const [])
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

/// Optional zero-server personal backup using Google Drive's private
/// `appDataFolder` scope (`https://www.googleapis.com/auth/drive.appdata`).
class DriveAppDataSync {
  DriveAppDataSync({Dio? dio})
    : _dio = dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
            ),
          );

  static const String backupFileName = 'quizradar_v6_personal.json';
  static const String v2BackupFileName = 'quizradar_backup_v2.json';
  final Dio _dio;

  static String encodePrettyJson(Map<String, dynamic> map) =>
      const JsonEncoder.withIndent('  ').convert(map);

  Future<String?> _findFileId(String accessToken, {String fileName = backupFileName}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$fileName' and trashed = false",
        'fields': 'files(id, modifiedTime)',
        'pageSize': 1,
      },
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final files = (res.data?['files'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    return files.isEmpty ? null : files.first['id']?.toString();
  }

  Future<void> pushV2({
    required String accessToken,
    required BackupPayloadV2 payload,
  }) => _uploadJson(
    accessToken: accessToken,
    fileName: v2BackupFileName,
    jsonMap: payload.toJson(),
  );

  Future<BackupPayloadV2?> pullV2({required String accessToken}) async {
    final fileId = await _findFileId(accessToken, fileName: v2BackupFileName) ??
        await _findFileId(accessToken, fileName: backupFileName);
    if (fileId == null) return null;
    final res = await _dio.get<dynamic>(
      'https://www.googleapis.com/drive/v3/files/$fileId',
      queryParameters: {'alt': 'media'},
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final data = res.data is String
        ? jsonDecode(res.data as String) as Map<String, dynamic>
        : res.data as Map<String, dynamic>;
    return BackupPayloadV2.fromJson(data);
  }

  Future<void> push({
    required String accessToken,
    required PersonalBackupPayload payload,
  }) => _uploadJson(
    accessToken: accessToken,
    fileName: backupFileName,
    jsonMap: payload.toJson(),
  );

  Future<void> _uploadJson({
    required String accessToken,
    required String fileName,
    required Map<String, dynamic> jsonMap,
  }) async {
    final existingId = await _findFileId(accessToken, fileName: fileName);
    final encoded = jsonEncode(jsonMap);
    final jsonBytes = utf8.encode(encoded);

    if (existingId != null) {
      await _dio.patch<void>(
        'https://www.googleapis.com/upload/drive/v3/files/$existingId',
        queryParameters: {'uploadType': 'media'},
        data: Stream.fromIterable([jsonBytes]),
        options: Options(
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json; charset=UTF-8',
            'Content-Length': jsonBytes.length,
          },
        ),
      );
      return;
    }

    final rand = Random.secure();
    final nonce = List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join();
    final boundary = 'quizradar_v7_$nonce';
    final meta = jsonEncode({
      'name': fileName,
      'parents': ['appDataFolder'],
    });
    final body = '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$meta\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$encoded\r\n'
        '--$boundary--';

    await _dio.post<void>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: {'uploadType': 'multipart'},
      data: body,
      options: Options(
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
      ),
    );
  }

  Future<PersonalBackupPayload?> pull({required String accessToken}) async {
    final fileId = await _findFileId(accessToken);
    if (fileId == null) return null;
    final res = await _dio.get<dynamic>(
      'https://www.googleapis.com/drive/v3/files/$fileId',
      queryParameters: {'alt': 'media'},
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final data = res.data is String
        ? jsonDecode(res.data as String) as Map<String, dynamic>
        : res.data as Map<String, dynamic>;
    return PersonalBackupPayload.fromJson(data);
  }
}
