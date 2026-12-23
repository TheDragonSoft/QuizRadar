import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/drive_sync/drive_backup.dart';
import 'package:quizradar/core/ai/vision_extractor.dart';
import 'package:quizradar/platform/google_oauth.dart';

class _TokenAdapter implements HttpClientAdapter {
  _TokenAdapter(this.handler);
  final Map<String, dynamic> Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(handler(options)),
    200,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  group('GoogleOAuthClient PKCE, XSS & tokens', () {
    test('generatePkce computes exact RFC 7636 S256 challenge and unique state', () {
      final a = GoogleOAuthClient.generatePkce();
      final b = GoogleOAuthClient.generatePkce();
      final expectedChallenge = base64Url
          .encode(sha256.convert(utf8.encode(a.verifier)).bytes)
          .replaceAll('=', '');
      expect(a.verifier.length, greaterThanOrEqualTo(43));
      expect(a.challenge, expectedChallenge);
      expect(a.state, isNot(equals(b.state)));
    });

    test('renderCallbackHtml escapes HTML/JS injection in error messages', () {
      final html = GoogleOAuthClient.renderCallbackHtml(
        'Sign-in cancelled (<script>alert(1)</script>).',
      );
      expect(html, isNot(contains('<script>')));
      expect(html, contains('&lt;script&gt;alert(1)&lt;&#47;script&gt;'));
    });

    test('buildAuthorizeUri includes S256 PKCE, state, offline consent, and exact scopes', () {
      final pkce = GoogleOAuthClient.generatePkce();
      final uri = GoogleOAuthClient.buildAuthorizeUri(
        clientId: 'demo-client.apps.googleusercontent.com',
        redirectUri: 'http://127.0.0.1:41234/oauth/callback',
        pkce: pkce,
      );
      expect(uri.scheme, 'https');
      expect(uri.queryParameters['client_id'], 'demo-client.apps.googleusercontent.com');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['access_type'], 'offline');
      expect(uri.queryParameters['prompt'], 'consent');
      expect(uri.queryParameters['code_challenge'], pkce.challenge);
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters['state'], pkce.state);
      expect(
        uri.queryParameters['scope'],
        contains('https://www.googleapis.com/auth/gmail.readonly'),
      );
      expect(
        uri.queryParameters['scope'],
        contains('https://www.googleapis.com/auth/drive.appdata'),
      );
    });

    test('exchangeCode and refreshAccessToken parse tokens cleanly', () async {
      final dio = Dio()
        ..httpClientAdapter = _TokenAdapter((opts) {
          final body = opts.data as Map<String, dynamic>;
          if (body['grant_type'] == 'authorization_code') {
            return {
              'access_token': 'acc_1',
              'refresh_token': 'ref_1',
              'expires_in': 3600,
            };
          }
          return {'access_token': 'acc_2', 'expires_in': 3600};
        });

      final oauth = GoogleOAuthClient(dio: dio);
      final pair = await oauth.exchangeCode(
        clientId: 'cid',
        code: 'code123',
        codeVerifier: 'ver123',
        redirectUri: 'http://127.0.0.1:1234/oauth/callback',
      );
      expect(pair.accessToken, 'acc_1');
      expect(pair.refreshToken, 'ref_1');
      expect(pair.expiresInSeconds, 3600);

      final refreshed = await oauth.refreshAccessToken(
        clientId: 'cid',
        refreshToken: 'ref_1',
      );
      expect(refreshed.accessToken, 'acc_2');
      expect(refreshed.refreshToken, 'ref_1');
    });
  });

  group('Round 2 validation hardening', () {
    test('PersonalBackupPayload rejects empty or unsupported schema JSON', () {
      expect(() => PersonalBackupPayload.fromJson({}), throwsFormatException);
      expect(
        () => PersonalBackupPayload.fromJson({'schemaVersion': 99, 'schedule': {}}),
        throwsFormatException,
      );
      expect(
        () => PersonalBackupPayload.fromJson({'schemaVersion': 6}),
        throwsFormatException,
      );
    });

    test('VisionExtractor.validateLocalEndpoint enforces loopback HTTP or HTTPS', () {
      expect(
        VisionExtractor.validateLocalEndpoint('http://localhost:11434/v1/'),
        'http://localhost:11434/v1',
      );
      expect(
        VisionExtractor.validateLocalEndpoint('http://[::1]:11434/v1'),
        'http://[::1]:11434/v1',
      );
      expect(
        () => VisionExtractor.validateLocalEndpoint('http://192.168.1.50:11434/v1'),
        throwsArgumentError,
      );
      expect(
        () => VisionExtractor.validateLocalEndpoint('https:///foo'),
        throwsArgumentError,
      );
      expect(
        () => VisionExtractor.validateLocalEndpoint('http://localhost:11434/v1?x=1'),
        throwsArgumentError,
      );
    });
  });
}
