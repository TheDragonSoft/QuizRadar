import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores all credentials strictly in OS-native secure storage
/// (Windows Credential Manager, Android Keystore, iOS Keychain, Linux libsecret).
/// Never writes tokens or API keys to SQLite or Google Drive backups.
class SecureSecretStore {
  SecureSecretStore([FlutterSecureStorage? storage])
    : _storage = storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  final FlutterSecureStorage _storage;

  static const _kMoodleToken = 'moodle_wstoken';
  static const _kGmailAccessToken = 'gmail_access_token';
  static const _kGmailRefreshToken = 'gmail_refresh_token';
  static const _kGmailExpiresAt = 'gmail_token_expires_at';
  static const _kGeminiApiKey = 'gemini_api_key';

  Future<String?> readMoodleToken() => _storage.read(key: _kMoodleToken);
  Future<void> writeMoodleToken(String token) =>
      _storage.write(key: _kMoodleToken, value: token);
  Future<void> clearMoodleToken() => _storage.delete(key: _kMoodleToken);

  Future<String?> readGmailAccessToken() => _storage.read(key: _kGmailAccessToken);
  Future<void> writeGmailAccessToken(String token) =>
      _storage.write(key: _kGmailAccessToken, value: token);
  Future<String?> readGmailRefreshToken() =>
      _storage.read(key: _kGmailRefreshToken);
  Future<void> writeGmailRefreshToken(String token) =>
      _storage.write(key: _kGmailRefreshToken, value: token);
  Future<int?> readGmailExpiresAtEpoch() async {
    final raw = await _storage.read(key: _kGmailExpiresAt);
    return raw == null ? null : int.tryParse(raw);
  }

  Future<void> writeGmailExpiresAtEpoch(int epochSeconds) =>
      _storage.write(key: _kGmailExpiresAt, value: epochSeconds.toString());

  Future<void> clearGmailTokens() async {
    await _storage.delete(key: _kGmailAccessToken);
    await _storage.delete(key: _kGmailRefreshToken);
    await _storage.delete(key: _kGmailExpiresAt);
  }

  Future<String?> readGeminiApiKey() => _storage.read(key: _kGeminiApiKey);
  Future<void> writeGeminiApiKey(String key) =>
      _storage.write(key: _kGeminiApiKey, value: key);
  Future<void> clearGeminiApiKey() => _storage.delete(key: _kGeminiApiKey);

  Future<void> clearAll() => _storage.deleteAll();
}
