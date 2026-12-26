import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../connector.dart';
import 'moodle_errors.dart';

export 'moodle_errors.dart' show MoodleException;

/// Hardened HTTP transport for Moodle Mobile Web Services (`UC-05.1`, `UC-05.5`, `UC-05.6`).
/// - Rejects plaintext `http://` on public hosts (allows `localhost`/private LAN only).
/// - Sends `wstoken` strictly in POST form body (never query strings or logs).
/// - Detects HTML login/captive-portal responses, `invalidtoken` / 401 `AuthExpired`,
///   `accessexception` partial module blocks, Moodle 5.0 PHP server bugs, and network failures.
class MoodleApiTransport {
  MoodleApiTransport({Dio? dio})
    : _dio = dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 20),
              contentType: Headers.formUrlEncodedContentType,
            ),
          );

  final Dio _dio;

  static String normalizeBaseUrl(String raw) =>
      MoodleUrlAndErrorUtils.normalizeBaseUrl(raw);

  Future<String> loginWithPassword({
    required String baseUrl,
    required String username,
    required String password,
    String service = 'moodle_mobile_app',
  }) async {
    final url = '${normalizeBaseUrl(baseUrl)}/login/token.php';
    final res = await _postSafe(url, {
      'username': username.trim(),
      'password': password,
      'service': service,
    });
    final data = MoodleUrlAndErrorUtils.decodeJsonIfString(res.data);
    if (MoodleUrlAndErrorUtils.looksLikeHtml(data, res.headers)) {
      throw const MoodleException(
        'Moodle returned a web page instead of course data. Check your Moodle web address, or sign into university Wi-Fi or VPN.',
        kind: ConnectorErrorKind.htmlOrCaptivePortal,
      );
    }
    if (data is! Map<String, dynamic>) {
      throw const MoodleException('Unexpected response from Moodle login.');
    }
    if (data['error'] != null) {
      final code = data['errorcode']?.toString().toLowerCase();
      final isAuth = code == 'invalidlogin' || code == 'invalidtoken';
      throw MoodleException(
        isAuth
            ? 'Incorrect username or password. Check your Moodle login and try again.'
            : (SyncRun.sanitizeErrorMessage(data['error'].toString()) ??
                'Moodle login failed.'),
        kind: isAuth
            ? ConnectorErrorKind.invalidToken
            : ConnectorErrorKind.transient,
        errorCode: code,
      );
    }
    final token = (data['token'] as String?)?.trim() ?? '';
    if (token.isEmpty) {
      throw const MoodleException(
        'Moodle did not return an access token.',
        kind: ConnectorErrorKind.invalidToken,
      );
    }
    return token;
  }

  Future<dynamic> callWs({
    required String baseUrl,
    required String token,
    required String function,
    Map<String, dynamic> params = const {},
    CancelToken? cancelToken,
  }) async {
    final url = '${normalizeBaseUrl(baseUrl)}/webservice/rest/server.php';
    final body = <String, dynamic>{
      'wstoken': token,
      'wsfunction': function,
      'moodlewsrestformat': 'json',
      ...params,
    };
    final res = await _postSafe(url, body, cancelToken: cancelToken);
    final data = MoodleUrlAndErrorUtils.decodeJsonIfString(res.data);
    if (MoodleUrlAndErrorUtils.looksLikeHtml(data, res.headers)) {
      throw const MoodleException(
        'Moodle returned a web page instead of course data. Check your Moodle web address, or sign into university Wi-Fi or VPN.',
        kind: ConnectorErrorKind.htmlOrCaptivePortal,
      );
    }
    if (data is Map<String, dynamic> && data['exception'] != null) {
      throw MoodleUrlAndErrorUtils.classifyWsException(data, function);
    }
    return data;
  }

  Future<Response<dynamic>> _postSafe(
    String url,
    Map<String, dynamic> body, {
    CancelToken? cancelToken,
  }) async {
    try {
      return await _dio.post<dynamic>(url, data: body, cancelToken: cancelToken);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      final status = e.response?.statusCode;
      if (status == 401) {
        throw const MoodleException(
          'Moodle session expired — reconnect to resume syncing.',
          kind: ConnectorErrorKind.authExpired,
          errorCode: 'http_auth',
        );
      }
      if (status == 403) {
        throw const MoodleException(
          'Moodle blocked this request (HTTP 403). Try again or check university Wi-Fi or VPN.',
          kind: ConnectorErrorKind.transient,
          errorCode: '403',
        );
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw const MoodleException(
          'Moodle did not respond in time. Your saved courses and grades are unchanged — try again shortly.',
          kind: ConnectorErrorKind.tlsOrNetwork,
          errorCode: 'timeout',
        );
      }
      if (e.error is HandshakeException ||
          e.type == DioExceptionType.badCertificate) {
        throw const MoodleException(
          "Could not verify Moodle's security certificate. Check the URL or university network.",
          kind: ConnectorErrorKind.tlsOrNetwork,
          errorCode: 'tls',
        );
      }
      if (e.error is SocketException ||
          e.type == DioExceptionType.connectionError) {
        throw const MoodleException(
          'Could not reach Moodle — check your internet connection.',
          kind: ConnectorErrorKind.offline,
          errorCode: 'offline',
        );
      }
      if (status == 429) {
        throw const MoodleException(
          'Moodle asked us to slow down. Try syncing again in a few minutes.',
          kind: ConnectorErrorKind.rateLimited,
          errorCode: '429',
        );
      }
      if (status != null && status >= 500) {
        throw MoodleException(
          'Moodle is temporarily unavailable (HTTP $status). Your saved data is unchanged — try again later.',
          kind: ConnectorErrorKind.transient,
          errorCode: '$status',
        );
      }
      throw MoodleException(
        'Could not sync with Moodle right now. Your saved data is unchanged — try again shortly.',
        kind: ConnectorErrorKind.transient,
        errorCode: status?.toString(),
      );
    }
  }
}
