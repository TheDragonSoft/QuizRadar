import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/backup/backup_payload.dart';
import 'drive_error_mapper.dart';
import 'drive_sync_cache.dart';

export 'drive_error_mapper.dart';
export 'drive_sync_cache.dart';

typedef _DriveFileMeta = ({String id, String? modifiedTime, String? md5Checksum});

/// Optional zero-server personal backup using Google Drive's private
/// `appDataFolder` scope (`https://www.googleapis.com/auth/drive.appdata`).
class DriveAppDataSync {
  DriveAppDataSync({Dio? dio})
    : _dio = dio ??
          Dio(BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 25),
          ));

  static const String backupFileName = 'quizradar_v6_personal.json';
  static const String v2BackupFileName = 'quizradar_backup_v2.json';
  static const String _metaFields = 'id,modifiedTime,md5Checksum';
  final Dio _dio;

  static String encodePrettyJson(Map<String, dynamic> map) =>
      const JsonEncoder.withIndent('  ').convert(map);

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (e) {
      throw translateDriveDioError(e);
    }
  }

  _DriveFileMeta? _parseMeta(dynamic raw, {String? fallbackId}) {
    if (raw is! Map) return fallbackId == null ? null : (id: fallbackId, modifiedTime: null, md5Checksum: null);
    final id = raw['id']?.toString() ?? fallbackId;
    if (id == null || id.isEmpty) return null;
    return (
      id: id,
      modifiedTime: raw['modifiedTime']?.toString(),
      md5Checksum: raw['md5Checksum']?.toString(),
    );
  }

  Future<_DriveFileMeta?> _findFileMeta(
    String accessToken, {
    String fileName = backupFileName,
  }) => _guard(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      'https://www.googleapis.com/drive/v3/files',
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$fileName' and trashed = false",
        'fields': 'files($_metaFields)',
        'pageSize': 1,
      },
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final files = (res.data?['files'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    return files.isEmpty ? null : _parseMeta(files.first);
  });

  Future<_DriveFileMeta?> _getFileMeta(String accessToken, String fileId) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://www.googleapis.com/drive/v3/files/$fileId',
        queryParameters: {'fields': _metaFields},
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      return _parseMeta(res.data, fallbackId: fileId);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      throw translateDriveDioError(e);
    }
  }

  Future<DrivePushResult> pushV2({
    required String accessToken,
    required BackupPayloadV2 payload,
    DriveSyncCache? cache,
    bool force = false,
    bool compress = true,
  }) => _guard(() async {
    final jsonMap = payload.toJson();
    final canonicalSha = computeCanonicalBackupSha256(jsonMap);
    final prev = cache ?? const DriveSyncCache();
    if (!force &&
        prev.lastUploadedSha256 == canonicalSha &&
        (prev.v2FileId?.isNotEmpty ?? false)) {
      return DrivePushResult(skipped: true, cache: prev, bytesUploaded: 0);
    }

    final Uint8List bytes = compress
        ? encodeBackupGzip(jsonMap)
        : Uint8List.fromList(utf8.encode(jsonEncode(jsonMap)));
    final contentType = compress ? 'application/gzip' : 'application/json; charset=UTF-8';

    _DriveFileMeta? uploadedMeta;
    final cachedId = prev.v2FileId;
    if (cachedId != null && cachedId.isNotEmpty) {
      try {
        uploadedMeta = await _patchMedia(
          accessToken: accessToken,
          fileId: cachedId,
          bytes: bytes,
          contentType: contentType,
        );
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) rethrow;
      }
    }

    if (uploadedMeta == null) {
      final existing = await _findFileMeta(accessToken, fileName: v2BackupFileName);
      if (existing != null) {
        uploadedMeta = await _patchMedia(
          accessToken: accessToken,
          fileId: existing.id,
          bytes: bytes,
          contentType: contentType,
        );
      } else {
        uploadedMeta = await _createMultipart(
          accessToken: accessToken,
          fileName: v2BackupFileName,
          bytes: bytes,
          contentType: contentType,
        );
      }
    }

    final nextCache = DriveSyncCache(
      v2FileId: uploadedMeta?.id ?? cachedId,
      lastUploadedSha256: canonicalSha,
      lastRemoteMd5: uploadedMeta?.md5Checksum ?? prev.lastRemoteMd5,
      lastRemoteModifiedTime: uploadedMeta?.modifiedTime ?? prev.lastRemoteModifiedTime,
    );
    return DrivePushResult(skipped: false, cache: nextCache, bytesUploaded: bytes.length);
  });

  Future<DrivePullResult> pullV2Cached({
    required String accessToken,
    DriveSyncCache? cache,
    bool force = false,
  }) => _guard(() async {
    final prev = cache ?? const DriveSyncCache();
    _DriveFileMeta? meta;
    var isV2File = true;
    if (prev.v2FileId != null && prev.v2FileId!.isNotEmpty) {
      meta = await _getFileMeta(accessToken, prev.v2FileId!);
    }
    if (meta == null) {
      meta = await _findFileMeta(accessToken, fileName: v2BackupFileName);
      if (meta == null) {
        meta = await _findFileMeta(accessToken, fileName: backupFileName);
        isV2File = false;
      }
    }
    if (meta == null) {
      return const DrivePullResult(payload: null, unchanged: false, cache: DriveSyncCache());
    }

    final nextCache = DriveSyncCache(
      v2FileId: isV2File ? meta.id : null,
      lastUploadedSha256: prev.lastUploadedSha256,
      lastRemoteMd5: meta.md5Checksum ?? prev.lastRemoteMd5,
      lastRemoteModifiedTime: meta.modifiedTime ?? prev.lastRemoteModifiedTime,
    );

    if (!force &&
        meta.md5Checksum != null &&
        meta.md5Checksum!.isNotEmpty &&
        meta.md5Checksum == prev.lastRemoteMd5) {
      return DrivePullResult(payload: null, unchanged: true, cache: nextCache);
    }

    final res = await _dio.get<List<int>>(
      'https://www.googleapis.com/drive/v3/files/${meta.id}',
      queryParameters: {'alt': 'media'},
      options: Options(responseType: ResponseType.bytes, headers: {'Authorization': 'Bearer $accessToken'}),
    );
    return DrivePullResult(
      payload: BackupPayloadV2.fromJson(decodeBackupResponse(res.data)),
      unchanged: false,
      cache: nextCache,
    );
  });

  Future<BackupPayloadV2?> pullV2({
    required String accessToken,
    DriveSyncCache? cache,
    bool force = false,
  }) async => (await pullV2Cached(accessToken: accessToken, cache: cache, force: force)).payload;

  Future<_DriveFileMeta?> _patchMedia({
    required String accessToken,
    required String fileId,
    required List<int> bytes,
    required String contentType,
  }) async {
    final res = await _dio.patch<dynamic>(
      'https://www.googleapis.com/upload/drive/v3/files/$fileId',
      queryParameters: {'uploadType': 'media', 'fields': _metaFields},
      data: Stream.fromIterable([bytes]),
      options: Options(
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': contentType,
          'Content-Length': bytes.length,
        },
      ),
    );
    return _parseMeta(res.data, fallbackId: fileId);
  }

  Future<_DriveFileMeta?> _createMultipart({
    required String accessToken,
    required String fileName,
    required List<int> bytes,
    required String contentType,
  }) async {
    final rand = Random.secure();
    final nonce = List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join();
    final boundary = 'quizradar_v7_$nonce';
    final meta = jsonEncode({'name': fileName, 'parents': ['appDataFolder']});
    final prefix = utf8.encode(
      '--$boundary\r\n'
      'Content-Type: application/json; charset=UTF-8\r\n\r\n'
      '$meta\r\n'
      '--$boundary\r\n'
      'Content-Type: $contentType\r\n\r\n',
    );
    final suffix = utf8.encode('\r\n--$boundary--');
    final bodyBytes = Uint8List(prefix.length + bytes.length + suffix.length)
      ..setRange(0, prefix.length, prefix)
      ..setRange(prefix.length, prefix.length + bytes.length, bytes)
      ..setRange(prefix.length + bytes.length, prefix.length + bytes.length + suffix.length, suffix);

    final res = await _dio.post<dynamic>(
      'https://www.googleapis.com/upload/drive/v3/files',
      queryParameters: {'uploadType': 'multipart', 'fields': _metaFields},
      data: Stream.fromIterable([bodyBytes]),
      options: Options(
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'multipart/related; boundary=$boundary',
          'Content-Length': bodyBytes.length,
        },
      ),
    );
    return _parseMeta(res.data);
  }

  Future<void> push({
    required String accessToken,
    required PersonalBackupPayload payload,
  }) => _guard(() async {
    final existing = await _findFileMeta(accessToken, fileName: backupFileName);
    final jsonBytes = utf8.encode(jsonEncode(payload.toJson()));
    if (existing != null) {
      await _patchMedia(
        accessToken: accessToken,
        fileId: existing.id,
        bytes: jsonBytes,
        contentType: 'application/json; charset=UTF-8',
      );
      return;
    }
    await _createMultipart(
      accessToken: accessToken,
      fileName: backupFileName,
      bytes: jsonBytes,
      contentType: 'application/json; charset=UTF-8',
    );
  });

  Future<PersonalBackupPayload?> pull({required String accessToken}) => _guard(() async {
    final meta = await _findFileMeta(accessToken);
    if (meta == null) return null;
    final res = await _dio.get<List<int>>(
      'https://www.googleapis.com/drive/v3/files/${meta.id}',
      queryParameters: {'alt': 'media'},
      options: Options(responseType: ResponseType.bytes, headers: {'Authorization': 'Bearer $accessToken'}),
    );
    return PersonalBackupPayload.fromJson(decodeBackupResponse(res.data));
  });
}
