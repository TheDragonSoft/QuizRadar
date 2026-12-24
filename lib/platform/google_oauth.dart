import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'google_oauth_helpers.dart';

export 'google_oauth_helpers.dart';

/// Pure-Dart OAuth 2.0 PKCE (RFC 7636, S256) client for Google Gmail
/// (`gmail.readonly`) + Google Drive AppData (`drive.appdata`).
class GoogleOAuthClient {
  GoogleOAuthClient({
    Dio? dio,
    MethodChannel? androidChannel,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 25),
                contentType: Headers.formUrlEncodedContentType,
              ),
            ),
       _androidChannel = androidChannel ?? const MethodChannel(androidChannelName);

  static const String androidChannelName = 'com.quizradar.app/oauth';
  static const String androidRedirectScheme = 'com.quizradar.app';
  static const String androidRedirectUri = 'com.quizradar.app:/oauth/google';
  static const String authEndpoint = GoogleOAuthHelpers.authEndpoint;
  static const String tokenEndpoint = GoogleOAuthHelpers.tokenEndpoint;
  static const List<String> scopes = GoogleOAuthHelpers.scopes;

  static const String defaultClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue:
        '620389124802-240hg7bfb77n9p9ssdp33164q7q22siq.apps.googleusercontent.com',
  );

  static const String defaultAndroidClientId = String.fromEnvironment(
    'GOOGLE_ANDROID_CLIENT_ID',
    defaultValue:
        '620389124802-0t528qfv61n0q0l87088flfmabvh842j.apps.googleusercontent.com',
  );

  static const String defaultClientSecret = String.fromEnvironment(
    'GOOGLE_CLIENT_SECRET',
  );

  static String get platformDefaultClientId =>
      Platform.isAndroid ? defaultAndroidClientId : defaultClientId;

  static bool get isSupportedPlatform =>
      Platform.isAndroid || Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  final Dio _dio;
  final MethodChannel _androidChannel;

  static PkcePair generatePkce() => GoogleOAuthHelpers.generatePkce();
  static Uri buildAuthorizeUri({
    required String clientId,
    required String redirectUri,
    required PkcePair pkce,
  }) => GoogleOAuthHelpers.buildAuthorizeUri(
    clientId: clientId,
    redirectUri: redirectUri,
    pkce: pkce,
  );
  static String extractAuthCodeFromCallback(
    Uri callbackUri, {
    required String expectedState,
  }) => GoogleOAuthHelpers.extractAuthCodeFromCallback(
    callbackUri,
    expectedState: expectedState,
  );
  static String renderCallbackHtml(String message) =>
      GoogleOAuthHelpers.renderCallbackHtml(message);

  Future<GoogleTokenPair> signIn({
    required String clientId,
    String? clientSecret,
    Duration timeout = const Duration(minutes: 3),
  }) => Platform.isAndroid
      ? signInAndroidCustomScheme(clientId: clientId, timeout: timeout)
      : signInLoopback(clientId: clientId, clientSecret: clientSecret, timeout: timeout);

  Future<GoogleTokenPair> signInAndroidCustomScheme({
    required String clientId,
    Duration timeout = const Duration(minutes: 3),
    PkcePair? pkceOverride,
  }) async {
    final trimmedId = clientId.trim();
    if (trimmedId.isEmpty) {
      throw ArgumentError('Missing Google Android OAuth Client ID.');
    }
    final pkce = pkceOverride ?? generatePkce();
    final authUri = buildAuthorizeUri(
      clientId: trimmedId,
      redirectUri: androidRedirectUri,
      pkce: pkce,
    );

    final String? rawCallback;
    try {
      rawCallback = await _androidChannel
          .invokeMethod<String>('launchAndAwaitRedirect', {
            'authUrl': authUri.toString(),
            'scheme': androidRedirectScheme,
          })
          .timeout(timeout, onTimeout: () => throw TimeoutException('Google sign-in timed out.'));
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') {
        throw StateError(e.message ?? 'Google sign-in was cancelled.');
      }
      throw StateError(e.message ?? 'Android Google sign-in failed.');
    }

    if (rawCallback == null || rawCallback.isEmpty) {
      throw StateError('Google sign-in returned no callback URI.');
    }
    final code = extractAuthCodeFromCallback(Uri.parse(rawCallback), expectedState: pkce.state);
    return exchangeCode(
      clientId: trimmedId,
      code: code,
      codeVerifier: pkce.verifier,
      redirectUri: androidRedirectUri,
    );
  }

  Future<GoogleTokenPair> signInLoopback({
    required String clientId,
    String? clientSecret,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      throw UnsupportedError(
        'Desktop loopback OAuth is not available on mobile. Use signInAndroidCustomScheme() on Android.',
      );
    }
    final trimmedId = clientId.trim();
    if (trimmedId.isEmpty) {
      throw ArgumentError('Enter your Google OAuth Client ID first.');
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth/callback';
    final pkce = generatePkce();
    final authUri = buildAuthorizeUri(clientId: trimmedId, redirectUri: redirectUri, pkce: pkce);

    final codeCompleter = Completer<String>();
    final sub = server.listen((HttpRequest req) async {
      try {
        if (req.uri.path != '/oauth/callback') {
          req.response..statusCode = HttpStatus.notFound..write('Not found');
          await req.response.close();
          return;
        }
        final error = req.uri.queryParameters['error'];
        final returnedState = req.uri.queryParameters['state'];
        final code = req.uri.queryParameters['code'];

        if (returnedState != pkce.state) {
          GoogleOAuthHelpers.writeHtml(
            req.response,
            'Invalid OAuth state. Please retry from QuizRadar.',
            statusCode: HttpStatus.badRequest,
          );
          await req.response.close();
          return;
        }
        if (error != null) {
          GoogleOAuthHelpers.writeHtml(req.response, 'Sign-in cancelled ($error). You can close this tab.');
          await req.response.close();
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(StateError('Google sign-in denied: $error'));
          }
          return;
        }
        if (code == null || code.isEmpty) {
          GoogleOAuthHelpers.writeHtml(req.response, 'Missing authorization code.', statusCode: HttpStatus.badRequest);
          await req.response.close();
          return;
        }
        GoogleOAuthHelpers.writeHtml(req.response, 'QuizRadar connected. You can close this tab.');
        await req.response.close();
        if (!codeCompleter.isCompleted) codeCompleter.complete(code);
      } catch (_) {}
    });

    try {
      final launched = await launchUrl(authUri, mode: LaunchMode.externalApplication);
      if (!launched) throw StateError('Could not open browser for Google sign-in.');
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
    return GoogleOAuthHelpers.parseTokenResponse(res.data);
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
    return GoogleOAuthHelpers.parseTokenResponse(res.data, fallbackRefresh: refreshToken);
  }
}
