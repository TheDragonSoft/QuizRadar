import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

class GoogleTokenPair {
  const GoogleTokenPair({
    required this.accessToken,
    this.refreshToken,
    this.expiresInSeconds,
    this.email,
  });

  final String accessToken;
  final String? refreshToken;
  final int? expiresInSeconds;
  final String? email;
}

class PkcePair {
  const PkcePair({
    required this.verifier,
    required this.challenge,
    required this.state,
  });

  final String verifier;
  final String challenge;
  final String state;
}

/// Pure-Dart PKCE, authorize URI, callback validation, and XSS-safe HTML
/// helpers for [GoogleOAuthClient].
class GoogleOAuthHelpers {
  static const String authEndpoint =
      'https://accounts.google.com/o/oauth2/v2/auth';
  static const String tokenEndpoint = 'https://oauth2.googleapis.com/token';

  static const List<String> scopes = [
    'https://www.googleapis.com/auth/gmail.readonly',
    'https://www.googleapis.com/auth/drive.appdata',
    'https://www.googleapis.com/auth/userinfo.email',
  ];

  static PkcePair generatePkce() {
    final rand = Random.secure();
    final verifierBytes = List<int>.generate(32, (_) => rand.nextInt(256));
    final stateBytes = List<int>.generate(16, (_) => rand.nextInt(256));
    final verifier = _b64UrlNoPad(verifierBytes);
    final challenge = _b64UrlNoPad(sha256.convert(utf8.encode(verifier)).bytes);
    final state = _b64UrlNoPad(stateBytes);
    return PkcePair(verifier: verifier, challenge: challenge, state: state);
  }

  static Uri buildAuthorizeUri({
    required String clientId,
    required String redirectUri,
    required PkcePair pkce,
  }) => Uri.parse(authEndpoint).replace(
    queryParameters: {
      'client_id': clientId.trim(),
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': scopes.join(' '),
      'code_challenge': pkce.challenge,
      'code_challenge_method': 'S256',
      'state': pkce.state,
      'access_type': 'offline',
      'prompt': 'consent',
    },
  );

  static String extractAuthCodeFromCallback(
    Uri callbackUri, {
    required String expectedState,
  }) {
    final returnedState = callbackUri.queryParameters['state'];
    if (returnedState != expectedState) {
      throw StateError('Invalid OAuth state. Please retry Google sign-in.');
    }
    final error = callbackUri.queryParameters['error'];
    if (error != null && error.isNotEmpty) {
      throw StateError('Google sign-in denied: $error');
    }
    final code = callbackUri.queryParameters['code'];
    if (code == null || code.isEmpty) {
      throw StateError('Missing authorization code in OAuth callback.');
    }
    return code;
  }

  static GoogleTokenPair parseTokenResponse(
    Map<String, dynamic>? data, {
    String? fallbackRefresh,
  }) {
    final access = (data?['access_token'] as String?)?.trim() ?? '';
    if (access.isEmpty) {
      throw StateError('Google token response missing access_token.');
    }
    return GoogleTokenPair(
      accessToken: access,
      refreshToken: (data?['refresh_token'] as String?)?.trim() ?? fallbackRefresh,
      expiresInSeconds: (data?['expires_in'] as num?)?.toInt(),
    );
  }

  static String renderCallbackHtml(String message) {
    final safe = const HtmlEscape().convert(message);
    return '<!doctype html><html><body style="font-family:system-ui;background:#070B14;color:#F1F5F9;display:grid;place-items:center;height:100vh;margin:0"><p>$safe</p></body></html>';
  }

  static void writeHtml(
    HttpResponse res,
    String message, {
    int statusCode = HttpStatus.ok,
  }) {
    res
      ..statusCode = statusCode
      ..headers.contentType = ContentType.html
      ..headers.set('X-Content-Type-Options', 'nosniff')
      ..headers.set(
        'Content-Security-Policy',
        "default-src 'none'; style-src 'unsafe-inline'",
      )
      ..write(renderCallbackHtml(message));
  }

  static String _b64UrlNoPad(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}
