import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/drive_sync/drive_sync_cache.dart';
import '../connectors/gmail/gmail_client.dart';
import '../connectors/moodle/moodle_client.dart';
import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../platform/google_oauth.dart';
import '../platform/secure_store.dart';
import 'providers.dart';
import 'radar_notifier.dart';
import 'sync_health_policy.dart';
import 'sync_notifier.dart';
import 'sync_reconcile_helper.dart';

class AuthState {
  const AuthState({
    this.moodleUrl,
    this.moodleSiteName,
    this.moodleConnected = false,
    this.googleClientId,
    this.gmailEmail,
    this.gmailConnected = false,
  });

  final String? moodleUrl;
  final String? moodleSiteName;
  final bool moodleConnected;
  final String? googleClientId;
  final String? gmailEmail;
  final bool gmailConnected;

  AuthState copyWith({
    String? moodleUrl, String? moodleSiteName, bool clearMoodleMeta = false,
    bool? moodleConnected, String? googleClientId, String? gmailEmail,
    bool clearGoogleMeta = false, bool? gmailConnected,
  }) => AuthState(
    moodleUrl: clearMoodleMeta ? null : (moodleUrl ?? this.moodleUrl),
    moodleSiteName: clearMoodleMeta ? null : (moodleSiteName ?? this.moodleSiteName),
    moodleConnected: moodleConnected ?? this.moodleConnected,
    googleClientId: googleClientId ?? this.googleClientId,
    gmailEmail: clearGoogleMeta ? null : (gmailEmail ?? this.gmailEmail),
    gmailConnected: gmailConnected ?? this.gmailConnected,
  );
}

final authNotifierProvider = AsyncNotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

class AuthNotifier extends AsyncNotifier<AuthState> {
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  MoodleClient get _moodle => ref.read(moodleClientProvider);
  GmailClient get _gmail => ref.read(gmailClientProvider);
  GoogleOAuthClient get _googleAuth => ref.read(googleOAuthProvider);

  @override
  Future<AuthState> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    final moodleUrl = await _db.getConfig('moodle_url');
    final moodleSiteName = await _db.getConfig('moodle_site_name');
    final googleClientId = await _db.getConfig('google_client_id');
    final gmailEmail = await _db.getConfig('gmail_email');
    final hasMoodleToken =
        (await _secrets.readMoodleToken())?.isNotEmpty ?? false;
    final hasGmailToken =
        ((await _secrets.readGmailAccessToken())?.isNotEmpty ?? false) ||
        ((await _secrets.readGmailRefreshToken())?.isNotEmpty ?? false);

    return AuthState(
      moodleUrl: moodleUrl,
      moodleSiteName: moodleSiteName,
      moodleConnected: hasMoodleToken && (moodleUrl?.isNotEmpty ?? false),
      googleClientId: googleClientId,
      gmailEmail: gmailEmail,
      gmailConnected: hasGmailToken,
    );
  }

  Future<void> connectMoodle({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final cleanUrl = MoodleClient.normalizeBaseUrl(baseUrl);
    final token = await _moodle.loginWithPassword(
      baseUrl: cleanUrl,
      username: username,
      password: password,
    );
    await connectMoodleWithToken(baseUrl: cleanUrl, token: token);
  }

  /// Connects Moodle directly via a Security Key / mobile token (`UC-05.1`).
  Future<void> connectMoodleWithToken({
    required String baseUrl,
    required String token,
  }) async {
    final cleanUrl = MoodleClient.normalizeBaseUrl(baseUrl);
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) {
      throw ArgumentError('Paste your Moodle security key first.');
    }
    final info = await _moodle.fetchSiteInfo(
      baseUrl: cleanUrl,
      token: cleanToken,
    );
    final prevUrl = await _db.getConfig('moodle_url');
    final prevUserId = await _db.getConfig('moodle_user_id');
    if (prevUrl != cleanUrl || prevUserId != info.userId.toString()) {
      await _db.deleteConfig('moodle_baseline_done');
    }
    await _db.deleteConfig(MoodleSyncCache.configKey);
    await _secrets.writeMoodleToken(cleanToken);
    await _db.setConfig('moodle_url', cleanUrl);
    await _db.setConfig('moodle_site_name', info.siteName);
    await _db.setConfig('moodle_user_id', info.userId.toString());
    if (!_disposed) {
      await ref.read(syncNotifierProvider.notifier).clearAuthExpired('moodle');
    }
    if (!_disposed) {
      state = AsyncData(
        (state.valueOrNull ?? const AuthState()).copyWith(
          moodleUrl: cleanUrl,
          moodleSiteName: info.siteName,
          moodleConnected: true,
        ),
      );
    }
  }

  /// Disconnects Moodle; optionally removes single-source Moodle assessments
  /// while preserving manual items, overrides, corroborated items, and slots (`UC-05.2`).
  Future<int> disconnectMoodle({bool removeMoodleOnlyItems = false}) async {
    ref.read(syncMutexProvider).bumpMutationEpoch();
    if (!_disposed) ref.read(syncNotifierProvider.notifier).cancelActiveSource('moodle');
    await _secrets.clearMoodleToken();
    await _db.deleteConfig('moodle_url');
    await _db.deleteConfig('moodle_site_name');
    await _db.deleteConfig('moodle_user_id');
    await _db.deleteConfig('moodle_baseline_done');
    await _db.deleteConfig(MoodleSyncCache.configKey);
    await _clearSourceAuthExpired('moodle');
    var removed = 0;
    if (removeMoodleOnlyItems) {
      removed = await const SyncReconcileHelper().removeSourceOnlyAssessments(db: _db, source: AssessmentSource.moodle);
      if (!_disposed) await ref.read(radarNotifierProvider.notifier).reload();
    }
    if (!_disposed) {
      state = AsyncData((state.valueOrNull ?? const AuthState()).copyWith(moodleConnected: false, clearMoodleMeta: true));
    }
    return removed;
  }

  Future<void> _clearSourceAuthExpired(String source) async {
    if (!_disposed) {
      await ref.read(syncNotifierProvider.notifier).clearAuthExpired(source);
    } else {
      await SyncHealthPolicy(_db).clearAuthExpired(source);
    }
  }

  Future<void> connectGoogle({
    String? clientId,
    String? clientSecret,
  }) async {
    final trimmed = (clientId ?? '').trim();
    final defaultId = GoogleOAuthClient.platformDefaultClientId;
    final cleanId = trimmed.isNotEmpty ? trimmed : defaultId;
    final useDefaultDesktopSecret =
        !Platform.isAndroid &&
        clientSecret == null &&
        cleanId == GoogleOAuthClient.defaultClientId &&
        GoogleOAuthClient.defaultClientSecret.isNotEmpty;
    final effectiveSecret = Platform.isAndroid
        ? null
        : (useDefaultDesktopSecret
              ? GoogleOAuthClient.defaultClientSecret
              : clientSecret);

    final pair = await _googleAuth.signIn(
      clientId: cleanId,
      clientSecret: effectiveSecret,
    );
    await _db.setConfig('google_client_id', cleanId);
    await _persistGoogleTokenPair(pair);
    if (!_disposed) {
      await ref.read(syncNotifierProvider.notifier).clearAuthExpired('gmail');
    }
    String? email;
    try {
      final prevEmail = await _db.getConfig('gmail_email');
      email = await _gmail.fetchProfileEmail(pair.accessToken);
      if (email != null && email.isNotEmpty) {
        if (prevEmail != null && prevEmail.isNotEmpty && prevEmail != email) {
          await _db.deleteConfig('gmail_history_id');
          await _db.deleteConfig(DriveSyncCache.configKey);
        }
        await _db.setConfig('gmail_email', email);
      }
    } catch (_) {
      // Transient profile fetch error should not drop the newly authorized session.
    }
    if (!_disposed) {
      state = AsyncData(
        (state.valueOrNull ?? const AuthState()).copyWith(
          googleClientId: cleanId,
          gmailEmail: email,
          gmailConnected: true,
        ),
      );
    }
  }

  /// Disconnects Google; optionally removes single-source Gmail assessments
  /// while preserving manual items, overrides, corroborated items, and slots (`UC-06.2`).
  Future<int> disconnectGoogle({bool removeGmailOnlyItems = false}) async {
    ref.read(syncMutexProvider).bumpMutationEpoch();
    if (!_disposed) ref.read(syncNotifierProvider.notifier).cancelActiveSource('gmail');
    await _secrets.clearGmailTokens();
    await _db.deleteConfig('gmail_email');
    await _db.deleteConfig('gmail_last_epoch');
    await _db.deleteConfig('gmail_history_id');
    await _db.deleteConfig('gmail_seen_ids');
    await _db.deleteConfig('gmail_baseline_done');
    await _db.deleteConfig(DriveSyncCache.configKey);
    await _clearSourceAuthExpired('gmail');
    var removed = 0;
    if (removeGmailOnlyItems) {
      removed = await const SyncReconcileHelper().removeSourceOnlyAssessments(db: _db, source: AssessmentSource.gmail);
      if (!_disposed) await ref.read(radarNotifierProvider.notifier).reload();
    }
    if (!_disposed) {
      state = AsyncData((state.valueOrNull ?? const AuthState()).copyWith(gmailConnected: false, clearGoogleMeta: true));
    }
    return removed;
  }

  Future<String> requireGoogleAccessToken({bool forceRefresh = false}) async {
    final nowEpoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresAt = await _secrets.readGmailExpiresAtEpoch();
    final isExpired = expiresAt != null && nowEpoch >= (expiresAt - 120);
    final existing = await _secrets.readGmailAccessToken();
    if (!forceRefresh &&
        !isExpired &&
        existing != null &&
        existing.isNotEmpty) {
      return existing;
    }
    final refresh = await _secrets.readGmailRefreshToken();
    final storedId = (state.valueOrNull?.googleClientId ?? '').trim();
    final clientId = storedId.isNotEmpty
        ? storedId
        : GoogleOAuthClient.platformDefaultClientId;
    final effectiveSecret =
        !Platform.isAndroid &&
            clientId == GoogleOAuthClient.defaultClientId &&
            GoogleOAuthClient.defaultClientSecret.isNotEmpty
        ? GoogleOAuthClient.defaultClientSecret
        : null;
    if (refresh != null && refresh.isNotEmpty && clientId.isNotEmpty) {
      final pair = await _googleAuth.refreshAccessToken(
        clientId: clientId,
        refreshToken: refresh,
        clientSecret: effectiveSecret,
      );
      await _persistGoogleTokenPair(pair);
      return pair.accessToken;
    }
    if (!forceRefresh && existing != null && existing.isNotEmpty) {
      return existing;
    }
    throw StateError('Google session expired. Reconnect in Settings.');
  }

  Future<void> _persistGoogleTokenPair(GoogleTokenPair pair) async {
    await _secrets.writeGmailAccessToken(pair.accessToken);
    if (pair.refreshToken != null && pair.refreshToken!.isNotEmpty) {
      await _secrets.writeGmailRefreshToken(pair.refreshToken!);
    }
    if (pair.expiresInSeconds != null && pair.expiresInSeconds! > 0) {
      final exp =
          (DateTime.now().millisecondsSinceEpoch ~/ 1000) +
          pair.expiresInSeconds!;
      await _secrets.writeGmailExpiresAtEpoch(exp);
    }
  }
}
