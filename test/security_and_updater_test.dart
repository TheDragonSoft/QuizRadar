import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/connectors/moodle/moodle_client.dart';
import 'package:quizradar/platform/updater.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.payload);
  final Map<String, dynamic> payload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(payload),
    200,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  group('Security invariants', () {
    test('MoodleClient rejects plaintext http:// URLs', () {
      expect(
        () => MoodleClient.normalizeBaseUrl('http://e-learning.msa.edu.eg'),
        throwsA(isA<MoodleException>()),
      );
      expect(
        MoodleClient.normalizeBaseUrl('e-learning.msa.edu.eg/'),
        'https://e-learning.msa.edu.eg',
      );
    });

    test('AppUpdater rejects missing/empty SHA-256 and plaintext HTTP downloads', () async {
      final dioNoSha = Dio()
        ..httpClientAdapter = _StubAdapter({
          'version': '6.1.0',
          'notes': 'Update',
          'platforms': {
            'linux-x86_64': {'url': 'https://example.com/qr.bin', 'sha256': ''},
            'windows-x86_64': {'url': 'https://example.com/qr.exe', 'sha256': ''},
            'android-arm64': {'url': 'https://example.com/qr.apk', 'sha256': ''},
            'macos-arm64': {'url': 'https://example.com/qr.dmg', 'sha256': ''},
          },
        });
      await expectLater(
        AppUpdater(dio: dioNoSha).checkForUpdate('6.0.0'),
        throwsFormatException,
      );

      final dioHttp = Dio()
        ..httpClientAdapter = _StubAdapter({
          'version': '6.1.0',
          'notes': 'Update',
          'platforms': {
            'linux-x86_64': {'url': 'http://example.com/qr.bin', 'sha256': 'a' * 64},
            'windows-x86_64': {'url': 'http://example.com/qr.exe', 'sha256': 'a' * 64},
            'android-arm64': {'url': 'http://example.com/qr.apk', 'sha256': 'a' * 64},
            'macos-arm64': {'url': 'http://example.com/qr.dmg', 'sha256': 'a' * 64},
          },
        });
      await expectLater(
        AppUpdater(dio: dioHttp).checkForUpdate('6.0.0'),
        throwsArgumentError,
      );
    });
  });
}
