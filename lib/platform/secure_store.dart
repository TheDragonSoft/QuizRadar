import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/perf/perf_monitor.dart';

/// Stores all credentials strictly in OS-native secure storage
/// (Windows Credential Manager, Android Keystore, iOS Keychain, Linux libsecret)
/// with a volatile, process-local write-through cache to eliminate redundant
/// OS keychain IPCs. Never writes, logs, or serializes tokens or API keys.
class SecureSecretStore {
  SecureSecretStore([FlutterSecureStorage? storage])
    : _storage = storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  final FlutterSecureStorage _storage;
  final Map<String, String?> _cache = <String, String?>{};
  final Map<String, Future<String?>> _inFlightReads = <String, Future<String?>>{};
  int _generation = 0;

  static const _kMoodleToken = 'moodle_wstoken';
  static const _kGmailAccessToken = 'gmail_access_token';
  static const _kGmailRefreshToken = 'gmail_refresh_token';
  static const _kGmailExpiresAt = 'gmail_token_expires_at';
  static const _kGeminiApiKey = 'gemini_api_key';

  Future<String?> _readCached(String key) => PerfMonitor.instance.measureAsync(
    'platform.secure_store_read',
    PerfCategory.platform,
    () async {
      if (_cache.containsKey(key)) {
        PerfMonitor.instance.increment('platform.secure_store_cache_hits');
        return _cache[key];
      }
      final existing = _inFlightReads[key];
      if (existing != null) {
        PerfMonitor.instance.increment('platform.secure_store_cache_hits');
        return existing;
      }
      PerfMonitor.instance.increment('platform.secure_store_cache_misses');
      final gen = _generation;
      final future = _storage.read(key: key);
      _inFlightReads[key] = future;
      try {
        final val = await future;
        if (_generation == gen) {
          _cache[key] = val;
        }
        return val;
      } finally {
        if (identical(_inFlightReads[key], future)) {
          unawaited(_inFlightReads.remove(key));
        }
      }
    },
  );

  Future<void> _writeCached(String key, String value) async {
    _generation++;
    unawaited(_inFlightReads.remove(key));
    await _storage.write(key: key, value: value);
    _cache[key] = value;
  }

  Future<void> _deleteCached(String key) async {
    _generation++;
    unawaited(_inFlightReads.remove(key));
    await _storage.delete(key: key);
    _cache[key] = null;
  }

  Future<String?> readMoodleToken() => _readCached(_kMoodleToken);
  Future<void> writeMoodleToken(String token) =>
      _writeCached(_kMoodleToken, token);
  Future<void> clearMoodleToken() => _deleteCached(_kMoodleToken);

  Future<String?> readGmailAccessToken() => _readCached(_kGmailAccessToken);
  Future<void> writeGmailAccessToken(String token) =>
      _writeCached(_kGmailAccessToken, token);
  Future<String?> readGmailRefreshToken() => _readCached(_kGmailRefreshToken);
  Future<void> writeGmailRefreshToken(String token) =>
      _writeCached(_kGmailRefreshToken, token);
  Future<int?> readGmailExpiresAtEpoch() async {
    final raw = await _readCached(_kGmailExpiresAt);
    return raw == null ? null : int.tryParse(raw);
  }

  Future<void> writeGmailExpiresAtEpoch(int epochSeconds) =>
      _writeCached(_kGmailExpiresAt, epochSeconds.toString());

  Future<void> clearGmailTokens() async {
    await Future.wait([
      _deleteCached(_kGmailAccessToken),
      _deleteCached(_kGmailRefreshToken),
      _deleteCached(_kGmailExpiresAt),
    ]);
  }

  Future<String?> readGeminiApiKey() => _readCached(_kGeminiApiKey);
  Future<void> writeGeminiApiKey(String key) =>
      _writeCached(_kGeminiApiKey, key);
  Future<void> clearGeminiApiKey() => _deleteCached(_kGeminiApiKey);

  Future<void> clearAll() async {
    _generation++;
    _inFlightReads.clear();
    await _storage.deleteAll();
    _cache.clear();
  }
}
