import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum UpdateErrorCode { notFound, network, integrity }

class UpdateException implements Exception {
  const UpdateException(this.code, this.message);

  final UpdateErrorCode code;
  final String message;

  @override
  String toString() => message;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.notes,
    required this.downloadUrl,
    required this.sha256Hex,
  });

  final String version;
  final String notes;
  final String downloadUrl;
  final String sha256Hex;
}

/// Lightweight SHA-256 verified OTA updater backed by GitHub Releases
/// `latest.json`. Strictly enforces HTTPS URLs, mandatory 64-char hex SHA-256
/// digests, allowlisted package extensions, and sanitized filenames.
class AppUpdater {
  AppUpdater({
    Dio? dio,
    this.manifestUrl =
        'https://github.com/TheDragonSoft/QuizRadar/releases/latest/download/latest.json',
    this.downloadDirectory,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(minutes: 3),
              ),
            );

  static final _sha256Re = RegExp(r'^[0-9a-f]{64}$');
  static final _safeVersionRe = RegExp(r'[^0-9A-Za-z._-]');
  static const int maxDownloadBytes = 500 * 1024 * 1024;
  static const Set<String> allowedExtensions = {
    'zip',
    'exe',
    'msix',
    'apk',
    'appimage',
    'dmg',
  };

  final Dio _dio;
  final String manifestUrl;
  final Directory? downloadDirectory;

  Future<ReleaseInfo?> checkForUpdate(String currentVersion) async {
    _requireHttps(manifestUrl);
    final Response<String> res;
    try {
      res = await _dio.get<String>(
        manifestUrl,
        options: Options(responseType: ResponseType.plain),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        throw const UpdateException(
          UpdateErrorCode.notFound,
          'No published release found yet.',
        );
      }
      throw const UpdateException(
        UpdateErrorCode.network,
        'Could not check for updates. Check your internet connection and try again.',
      );
    }
    final raw = res.data?.trim();
    if (raw == null || raw.isEmpty) return null;

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const FormatException('Release manifest is not valid JSON.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Release manifest root must be a JSON object.');
    }
    final data = decoded;

    final latestVersion = (data['version'] as String? ?? '').trim();
    if (!_isNewer(latestVersion, currentVersion)) return null;

    final platforms = data['platforms'] as Map<String, dynamic>? ?? const {};
    final key = Platform.isWindows
        ? 'windows-x86_64'
        : Platform.isAndroid
            ? 'android-arm64'
            : Platform.isLinux
                ? 'linux-x86_64'
                : 'macos-arm64';

    final entry = platforms[key] as Map<String, dynamic>?;
    if (entry == null) return null;

    final downloadUrl = (entry['url'] as String? ?? '').trim();
    final sha256Hex = (entry['sha256'] as String? ?? '').trim().toLowerCase();
    _requireHttps(downloadUrl);
    if (!_sha256Re.hasMatch(sha256Hex)) {
      throw const FormatException(
        'Release manifest is missing a valid 64-character SHA-256 checksum.',
      );
    }

    return ReleaseInfo(
      version: latestVersion,
      notes: (data['notes'] as String? ?? '').trim(),
      downloadUrl: downloadUrl,
      sha256Hex: sha256Hex,
    );
  }

  /// Derives and strictly validates the download file extension from [rawUrl].
  static String resolveDownloadExtension(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.pathSegments.isEmpty) {
      throw ArgumentError('Release download URL has no filename: $rawUrl');
    }
    final base = uri.pathSegments.last;
    final dot = base.lastIndexOf('.');
    if (dot <= 0 || dot == base.length - 1) {
      throw ArgumentError('Release download URL is missing a file extension: $rawUrl');
    }
    final ext = base.substring(dot + 1).toLowerCase();
    if (!allowedExtensions.contains(ext)) {
      throw ArgumentError('Unsupported release package extension ".$ext".');
    }
    return ext;
  }

  /// Downloads package to temp dir and verifies streaming SHA-256 before returning path.
  Future<File> downloadVerified(
    ReleaseInfo release, {
    void Function(double progress)? onProgress,
    Directory? targetDir,
  }) async {
    _requireHttps(release.downloadUrl);
    if (!_sha256Re.hasMatch(release.sha256Hex)) {
      throw const FormatException('Refusing download without valid SHA-256.');
    }
    final ext = resolveDownloadExtension(release.downloadUrl);

    final dir = targetDir ?? downloadDirectory ?? await getTemporaryDirectory();
    final safeVer = release.version.replaceAll(_safeVersionRe, '_');
    final file = File(p.join(dir.path, 'quizradar_$safeVer.$ext'));

    final cancelToken = CancelToken();
    try {
      await _dio.download(
        release.downloadUrl,
        file.path,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (received > maxDownloadBytes || total > maxDownloadBytes) {
            cancelToken.cancel('Download exceeded 500 MB safety limit.');
            return;
          }
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        },
      );
    } on DioException catch (_) {
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      throw const UpdateException(
        UpdateErrorCode.network,
        'Could not download the update. Check your internet connection and try again.',
      );
    }

    if (await file.length() > maxDownloadBytes) {
      await file.delete();
      throw const UpdateException(
        UpdateErrorCode.integrity,
        'Download failed security check and was removed. Try again later.',
      );
    }

    final digest = await sha256.bind(file.openRead()).first;
    final actualHash = digest.toString().toLowerCase();
    if (actualHash != release.sha256Hex) {
      await file.delete();
      throw const UpdateException(
        UpdateErrorCode.integrity,
        'Download failed security check and was removed. Try again later.',
      );
    }
    return file;
  }

  static void _requireHttps(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      throw ArgumentError('Update URL must use HTTPS: $rawUrl');
    }
  }

  static bool _isNewer(String latest, String current) {
    final a = _parseSemver(latest);
    final b = _parseSemver(current);
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }

  static List<int> _parseSemver(String v) {
    final clean = v.replaceFirst(RegExp(r'^v'), '').split('+').first.split('-').first;
    final parts = clean.split('.');
    return List.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }
}
