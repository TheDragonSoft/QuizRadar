import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/gmail/gmail_client.dart';
import '../connectors/moodle/moodle_client.dart';
import '../core/db/app_store.dart';
import '../platform/google_oauth.dart';
import '../platform/secure_store.dart';
import 'providers.dart';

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
    String? moodleUrl,
    String? moodleSiteName,
    bool clearMoodleMeta = false,
    bool? moodleConnected,
    String? googleClientId,
    String? gmailEmail,
    bool clearGoogleMeta = false,
    bool? gmailConnected,
  }) => AuthState(
    moodleUrl: clearMoodleMeta ? null : (moodleUrl ?? this.moodleUrl),
    moodleSiteName: clearMoodleMeta
        ? null
        : (moodleSiteName ?? this.moodleSiteName),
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
  final _moodle = MoodleClient();
  final _gmail = GmailClient();
  final _googleAuth = GoogleOAuthClient();
  bool _disposed = false;

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);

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
    final info = await _moodle.fetchSiteInfo(baseUrl: cleanUrl, token: token);
    await _secrets.writeMoodleToken(token);
    await _db.setConfig('moodle_url', cleanUrl);
    await _db.setConfig('moodle_site_name', info.siteName);
    await _db.setConfig('moodle_user_id', info.userId.toString());
    await _db.setConfig('onboarding_done', '1');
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

  Future<void> disconnectMoodle() async {
    ref.read(syncMutexProvider).bumpMutationEpoch();
    await _secrets.clearMoodleToken();
    await _db.deleteConfig('moodle_url');
    await _db.deleteConfig('moodle_site_name');
    await _db.deleteConfig('moodle_user_id');
    await _db.deleteConfig('moodle_baseline_done');
    if (!_disposed) {
      state = AsyncData(
        (state.valueOrNull ?? const AuthState()).copyWith(
          moodleConnected: false,
          clearMoodleMeta: true,
        ),
      );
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
    String? email;
    try {
      email = await _gmail.fetchProfileEmail(pair.accessToken);
      if (email != null && email.isNotEmpty) {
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

  Future<void> disconnectGoogle() async {
    ref.read(syncMutexProvider).bumpMutationEpoch();
    await _secrets.clearGmailTokens();
    await _db.deleteConfig('gmail_email');
    await _db.deleteConfig('gmail_last_epoch');
    await _db.deleteConfig('gmail_seen_ids');
    await _db.deleteConfig('gmail_baseline_done');
    if (!_disposed) {
      state = AsyncData(
        (state.valueOrNull ?? const AuthState()).copyWith(
          gmailConnected: false,
          clearGoogleMeta: true,
        ),
      );
    }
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
