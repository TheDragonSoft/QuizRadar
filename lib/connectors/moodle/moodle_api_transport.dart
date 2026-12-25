import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../connector.dart';

class MoodleException implements Exception {
  const MoodleException(
    this.message, {
    this.kind = ConnectorErrorKind.transient,
    this.errorCode,
  });

  final String message;
  final ConnectorErrorKind kind;
  final String? errorCode;

  bool get isAuthExpired =>
      kind == ConnectorErrorKind.authExpired ||
      kind == ConnectorErrorKind.invalidToken;

  bool get isModuleDisabled => kind == ConnectorErrorKind.moduleDisabled;

  @override
  String toString() => 'MoodleException: $message';
}

/// Hardened HTTP transport for Moodle Mobile Web Services (`UC-05.1`, `UC-05.5`, `UC-05.6`).
/// - Rejects plaintext `http://` on public hosts (allows `localhost`/private LAN only).
/// - Sends `wstoken` strictly in POST form body (never query strings or logs).
/// - Detects HTML login/captive-portal responses, `invalidtoken` / 401 / 403 `AuthExpired`,
///   `accessexception` partial module blocks, and TLS/network/offline failures.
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

  static final _pastedSubpageRe = RegExp(
    r'/(?:my|login/index\.php|course/view\.php|index\.php)(?:/.*)?$',
    caseSensitive: false,
  );

  static String normalizeBaseUrl(String raw) {
    var u = raw.trim();
    if (u.isEmpty) {
      throw const MoodleException(
        'Enter a valid HTTPS Moodle URL.',
        kind: ConnectorErrorKind.invalidFormat,
      );
    }
    final lower = u.toLowerCase();
    if (lower.startsWith('http://')) {
      final parsed = Uri.tryParse(u);
      if (parsed == null || !_isPrivateOrLoopbackHost(parsed.host)) {
        throw const MoodleException(
          'Use an https:// address for Moodle (http:// is only allowed on localhost or a private network).',
          kind: ConnectorErrorKind.invalidFormat,
        );
      }
      return _cleanNormalizedUri(parsed);
    }
    if (!lower.startsWith('https://')) {
      u = 'https://$u';
    }
    final uri = Uri.tryParse(u);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const MoodleException(
        'Enter a valid HTTPS Moodle URL.',
        kind: ConnectorErrorKind.invalidFormat,
      );
    }
    return _cleanNormalizedUri(uri);
  }

  static String _cleanNormalizedUri(Uri uri) {
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    path = path.replaceFirst(_pastedSubpageRe, '').replaceAll(RegExp(r'/+$'), '');
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    ).toString().replaceAll(RegExp(r'/+$'), '');
  }

  static bool _isPrivateOrLoopbackHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '127.0.0.1' || h == '::1') return true;
    final parts = h.split('.');
    if (parts.length == 4) {
      final a = int.tryParse(parts[0]);
      final b = int.tryParse(parts[1]);
      if (a == 10) return true;
      if (a == 192 && b == 168) return true;
      if (a == 172 && b != null && b >= 16 && b <= 31) return true;
    }
    return false;
  }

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
    final data = _decodeJsonIfString(res.data);
    if (_looksLikeHtml(data, res.headers)) {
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
            : (SyncRun.sanitizeErrorMessage(data['error'].toString()) ?? 'Moodle login failed.'),
        kind: isAuth ? ConnectorErrorKind.invalidToken : ConnectorErrorKind.transient,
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
    final data = _decodeJsonIfString(res.data);
    if (_looksLikeHtml(data, res.headers)) {
      throw const MoodleException(
        'Moodle returned a web page instead of course data. Check your Moodle web address, or sign into university Wi-Fi or VPN.',
        kind: ConnectorErrorKind.htmlOrCaptivePortal,
      );
    }
    if (data is Map<String, dynamic> && data['exception'] != null) {
      final code = (data['errorcode']?.toString() ?? '').toLowerCase();
      final isAuthCode = _authErrorCodes.contains(code) ||
          (code == 'accessexception' && function == 'core_webservice_get_site_info');
      if (isAuthCode) {
        throw MoodleException(
          'Moodle rejected this security key. Generate a fresh key under Moodle Preferences → Security keys.',
          kind: ConnectorErrorKind.invalidToken,
          errorCode: code,
        );
      }
      if (code == 'accessexception' ||
          code == 'nopermissions' ||
          code == 'servicenotavailable') {
        throw MoodleException(
          _friendlyModuleDisabled(function),
          kind: ConnectorErrorKind.moduleDisabled,
          errorCode: code,
        );
      }
      final msg = SyncRun.sanitizeErrorMessage(
            (data['message'] ?? data['errorcode'] ?? data['exception']).toString(),
          ) ??
          'Request failed.';
      throw MoodleException(msg, kind: ConnectorErrorKind.transient, errorCode: code);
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
      if (e.error is HandshakeException || e.type == DioExceptionType.badCertificate) {
        throw const MoodleException(
          "Could not verify Moodle's security certificate. Check the URL or university network.",
          kind: ConnectorErrorKind.tlsOrNetwork,
          errorCode: 'tls',
        );
      }
      if (e.error is SocketException || e.type == DioExceptionType.connectionError) {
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

  static const _authErrorCodes = {'invalidtoken', 'expiredtoken', 'tokennotfound', 'invalidlogin', 'requireloginerror'};

  static dynamic _decodeJsonIfString(dynamic data) {
    if (data is! String) return data;
    final trimmed = data.trimLeft();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return data;
    try { return jsonDecode(trimmed); } catch (_) { return data; }
  }

  static bool _looksLikeHtml(dynamic data, Headers headers) {
    if (data is Map || data is List) return false;
    final ct = (headers.value(Headers.contentTypeHeader) ?? '').toLowerCase();
    if (ct.contains('text/html')) return true;
    if (data is String) {
      final t = data.trimLeft().toLowerCase();
      return t.startsWith('<!doctype html') || t.startsWith('<html') || t.contains('<body');
    }
    return false;
  }

  static String _friendlyModuleDisabled(String fn) {
    if (fn.startsWith('mod_quiz')) return 'Moodle quizzes are disabled on this server.';
    if (fn.startsWith('mod_assign')) return 'Moodle assignments are disabled on this server.';
    if (fn.startsWith('mod_forum')) return 'Moodle forums are disabled on this server.';
    if (fn.startsWith('gradereport')) return 'Moodle gradebook is disabled on this server.';
    return 'This Moodle feature is disabled on this server.';
  }
}
