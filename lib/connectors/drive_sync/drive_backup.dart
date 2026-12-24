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

/// Human-readable error thrown by [DriveAppDataSync] instead of raw Dio dumps.
class DriveSyncException implements Exception {
  const DriveSyncException(this.message, {this.statusCode, this.reason});
  final String message;
  final int? statusCode;
  final String? reason;

  @override
  String toString() => message;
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

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (e) {
      throw _translateDioError(e);
    }
  }

  static DriveSyncException _translateDioError(DioException e) {
    final status = e.response?.statusCode;
    String? apiMsg;
    String? reason;
    final raw = e.response?.data;
    Map<String, dynamic>? body;
    if (raw is Map<String, dynamic>) {
      body = raw;
    } else if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) body = decoded;
      } catch (_) {}
    }
    final err = body?['error'];
    if (err is Map<String, dynamic>) {
      apiMsg = err['message']?.toString().trim();
      final errs = err['errors'];
      if (errs is List && errs.isNotEmpty && errs.first is Map) {
        reason = (errs.first as Map)['reason']?.toString().trim();
      }
      reason ??= err['status']?.toString().trim();
    }

    final lowerMsg = (apiMsg ?? '').toLowerCase();
    final lowerReason = (reason ?? '').toLowerCase();
    if (status == 401) {
      return const DriveSyncException(
        'Your Google session expired. Sign out and reconnect Google, then try again.',
        statusCode: 401,
        reason: 'unauthorized',
      );
    }
    if (status == 403) {
      if (lowerReason == 'accessnotconfigured' ||
          lowerMsg.contains('has not been used in project') ||
          lowerMsg.contains('is disabled')) {
        return const DriveSyncException(
          'Google Drive API is disabled on this Google Cloud project. Enable Google Drive API in Google Cloud Console, or use Local backup (.qradar) below.',
          statusCode: 403,
          reason: 'accessNotConfigured',
        );
      }
      if (lowerReason == 'insufficientpermissions' ||
          lowerReason == 'permission_denied' ||
          lowerMsg.contains('insufficient authentication scopes') ||
          lowerMsg.contains('insufficient permission')) {
        return const DriveSyncException(
          'Drive backup permission was not granted. Sign out of Google and sign back in with Google Drive access checked.',
          statusCode: 403,
          reason: 'insufficientPermissions',
        );
      }
      return DriveSyncException(
        apiMsg != null && apiMsg.isNotEmpty
            ? 'Access denied by Google Drive ($apiMsg).'
            : 'Access denied by Google Drive (403). Sign out and reconnect Google, or verify Google Drive API is enabled.',
        statusCode: 403,
        reason: reason,
      );
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.connectionError) {
      return const DriveSyncException(
        'Could not reach Google Drive. Check your internet connection and try again.',
      );
    }
    return DriveSyncException(
      apiMsg != null && apiMsg.isNotEmpty
          ? apiMsg
          : 'Google Drive request failed${status != null ? ' (HTTP $status)' : ''}. Try again later.',
      statusCode: status,
      reason: reason,
    );
  }

  Future<String?> _findFileId(String accessToken, {String fileName = backupFileName}) => _guard(() async {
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
  });

  Future<void> pushV2({
    required String accessToken,
    required BackupPayloadV2 payload,
  }) => _uploadJson(
    accessToken: accessToken,
    fileName: v2BackupFileName,
    jsonMap: payload.toJson(),
  );

  Future<BackupPayloadV2?> pullV2({required String accessToken}) => _guard(() async {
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
  });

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
  }) => _guard(() async {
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
  });

  Future<PersonalBackupPayload?> pull({required String accessToken}) => _guard(() async {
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
  });
}
