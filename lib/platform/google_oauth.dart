import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';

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

/// Pure-Dart OAuth 2.0 PKCE (RFC 7636, S256) client for Google Gmail
/// (`gmail.readonly`) + Google Drive AppData (`drive.appdata`).
///
/// Desktop uses an ephemeral loopback HTTP listener on `127.0.0.1:<random>`
/// with a single-use 128-bit `state` and strict 3-minute timeout.
class GoogleOAuthClient {
  GoogleOAuthClient({Dio? dio})
    : _dio = dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
              contentType: Headers.formUrlEncodedContentType,
            ),
          );

  static const String authEndpoint =
      'https://accounts.google.com/o/oauth2/v2/auth';
  static const String tokenEndpoint = 'https://oauth2.googleapis.com/token';

  /// Public Installed/Desktop OAuth client ID registered for QuizRadar.
  /// Can be overridden via `--dart-define=GOOGLE_CLIENT_ID=...` or in Settings.
  static const String defaultClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue:
        '620389124802-240hg7bfb77n9p9ssdp33164q7q22siq.apps.googleusercontent.com',
  );

  /// Optional build-time secret injected only by CI (`--dart-define=GOOGLE_CLIENT_SECRET=...`)
  /// for Google's Installed-app token exchange. Never committed to source.
  static const String defaultClientSecret = String.fromEnvironment(
    'GOOGLE_CLIENT_SECRET',
  );

  static const List<String> scopes = [
    'https://www.googleapis.com/auth/gmail.readonly',
    'https://www.googleapis.com/auth/drive.appdata',
    'https://www.googleapis.com/auth/userinfo.email',
  ];

  final Dio _dio;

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

  /// Runs interactive loopback OAuth on Desktop (Windows/Linux/macOS).
  Future<GoogleTokenPair> signInLoopback({
    required String clientId,
    String? clientSecret,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      throw UnsupportedError(
        'Desktop loopback OAuth is not available on mobile yet. Use Windows/Desktop sign-in or offline JSON backup.',
      );
    }
    final trimmedId = clientId.trim();
    if (trimmedId.isEmpty) {
      throw ArgumentError('Enter your Google OAuth Client ID first.');
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth/callback';
    final pkce = generatePkce();
    final authUri = buildAuthorizeUri(
      clientId: trimmedId,
      redirectUri: redirectUri,
      pkce: pkce,
    );

    final codeCompleter = Completer<String>();
    final sub = server.listen((HttpRequest req) async {
      try {
        if (req.uri.path != '/oauth/callback') {
          req.response
            ..statusCode = HttpStatus.notFound
            ..write('Not found');
          await req.response.close();
          return;
        }

        final error = req.uri.queryParameters['error'];
        final returnedState = req.uri.queryParameters['state'];
        final code = req.uri.queryParameters['code'];

        // Reject invalid/missing state without aborting the legitimate in-flight flow.
        if (returnedState != pkce.state) {
          _writeHtml(
            req.response,
            'Invalid OAuth state. Please retry from QuizRadar.',
            statusCode: HttpStatus.badRequest,
          );
          await req.response.close();
          return;
        }

        if (error != null) {
          _writeHtml(
            req.response,
            'Sign-in cancelled ($error). You can close this tab.',
          );
          await req.response.close();
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              StateError('Google sign-in denied: $error'),
            );
          }
          return;
        }

        if (code == null || code.isEmpty) {
          _writeHtml(
            req.response,
            'Missing authorization code.',
            statusCode: HttpStatus.badRequest,
          );
          await req.response.close();
          return;
        }

        _writeHtml(
          req.response,
          'QuizRadar connected. You can close this tab.',
        );
        await req.response.close();
        if (!codeCompleter.isCompleted) {
          codeCompleter.complete(code);
        }
      } catch (_) {
        // Ignore broken client sockets on loopback callback.
      }
    });

    try {
      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw StateError('Could not open browser for Google sign-in.');
      }

      final code = await codeCompleter.future.timeout(
        timeout,
        onTimeout: () => throw TimeoutException('Google sign-in timed out.'),
      );

      return await exchangeCode(
        clientId: trimmedId,
        clientSecret: clientSecret,
        code: code,
        codeVerifier: pkce.verifier,
        redirectUri: redirectUri,
      );
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }

  Future<GoogleTokenPair> exchangeCode({
    required String clientId,
    String? clientSecret,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      tokenEndpoint,
      data: {
        'client_id': clientId.trim(),
        if (clientSecret != null && clientSecret.trim().isNotEmpty)
          'client_secret': clientSecret.trim(),
        'code': code,
        'code_verifier': codeVerifier,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
      },
    );
    return _parseTokenResponse(res.data);
  }

  Future<GoogleTokenPair> refreshAccessToken({
    required String clientId,
    String? clientSecret,
    required String refreshToken,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      tokenEndpoint,
      data: {
        'client_id': clientId.trim(),
        if (clientSecret != null && clientSecret.trim().isNotEmpty)
          'client_secret': clientSecret.trim(),
        'refresh_token': refreshToken,
        'grant_type': 'refresh_token',
      },
    );
    return _parseTokenResponse(res.data, fallbackRefresh: refreshToken);
  }

  static GoogleTokenPair _parseTokenResponse(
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

  static void _writeHtml(
    HttpResponse res,
    String message, {
    int statusCode = HttpStatus.ok,
  }) {
    res
      ..statusCode = statusCode
      ..headers.contentType = ContentType.html
      ..headers.set('X-Content-Type-Options', 'nosniff')
      ..headers.set('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'")
      ..write(renderCallbackHtml(message));
  }

  static String _b64UrlNoPad(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}
