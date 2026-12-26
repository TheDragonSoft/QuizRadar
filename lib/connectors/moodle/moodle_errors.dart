import 'dart:convert';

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

  bool get isServerError => kind == ConnectorErrorKind.serverError;

  bool get isRetryableTransient =>
      kind == ConnectorErrorKind.transient ||
      (kind == ConnectorErrorKind.tlsOrNetwork && errorCode == 'timeout');

  @override
  String toString() => 'MoodleException: $message';
}

/// Pure URL normalization, response inspection, and Moodle exception
/// classification helpers shared by `MoodleApiTransport` (`UC-05.1`, `05.5`, `05.6`).
class MoodleUrlAndErrorUtils {
  static final _pastedSubpageRe = RegExp(
    r'/(?:my|login|course|mod|grade|user|calendar|webservice)(?:/.*)?$|/index\.php$',
    caseSensitive: false,
  );

  static const _authErrorCodes = {
    'invalidtoken',
    'expiredtoken',
    'tokennotfound',
    'invalidlogin',
    'requireloginerror',
  };

  static const _serverErrorCodes = {
    'codingerror',
    'dmlreadexception',
    'dmlwriteexception',
    'invalidrecord',
    'invalidresponse',
  };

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
      if (parsed == null || !isPrivateOrLoopbackHost(parsed.host)) {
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

  static bool isPrivateOrLoopbackHost(String host) {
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

  static dynamic decodeJsonIfString(dynamic data) {
    if (data is! String) return data;
    final trimmed = data.trimLeft();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return data;
    try {
      return jsonDecode(trimmed);
    } catch (_) {
      return data;
    }
  }

  static bool looksLikeHtml(dynamic data, Headers headers) {
    if (data is Map || data is List) return false;
    final ct = (headers.value(Headers.contentTypeHeader) ?? '').toLowerCase();
    if (ct.contains('text/html')) return true;
    if (data is String) {
      final t = data.trimLeft().toLowerCase();
      return t.startsWith('<!doctype html') ||
          t.startsWith('<html') ||
          t.contains('<body');
    }
    return false;
  }

  static MoodleException classifyWsException(
    Map<String, dynamic> data,
    String function,
  ) {
    final code = (data['errorcode']?.toString() ?? '').toLowerCase();
    final exc = (data['exception']?.toString() ?? '').toLowerCase();
    final rawMsg = (data['message']?.toString() ?? '').toLowerCase();

    final isAuthCode = _authErrorCodes.contains(code) ||
        (code == 'accessexception' &&
            function == 'core_webservice_get_site_info');
    if (isAuthCode) {
      return MoodleException(
        'Moodle rejected this security key. Generate a fresh key under Moodle Preferences → Security keys.',
        kind: ConnectorErrorKind.invalidToken,
        errorCode: code,
      );
    }
    if (code == 'accessexception' ||
        code == 'nopermissions' ||
        code == 'servicenotavailable') {
      return MoodleException(
        friendlyModuleDisabled(function),
        kind: ConnectorErrorKind.moduleDisabled,
        errorCode: code,
      );
    }
    if (isServerSideException(exc: exc, code: code, message: rawMsg)) {
      return MoodleException(
        friendlyServerError(function),
        kind: ConnectorErrorKind.serverError,
        errorCode: code.isNotEmpty ? code : exc,
      );
    }
    final rawError = data['message'] ?? data['errorcode'] ?? data['exception'];
    final msg = SyncRun.sanitizeErrorMessage(rawError?.toString()) ??
        'Moodle could not complete this request. Try syncing again.';
    return MoodleException(
      msg,
      kind: ConnectorErrorKind.transient,
      errorCode: code.isNotEmpty ? code : null,
    );
  }

  static bool isServerSideException({
    required String exc,
    required String code,
    required String message,
  }) {
    if (_serverErrorCodes.contains(code)) return true;
    final normExc = exc.split(r'\').last;
    if (normExc == 'error' ||
        normExc == 'typeerror' ||
        normExc.contains('coding_exception') ||
        normExc.contains('dml_exception') ||
        normExc.contains('dml_read_exception') ||
        normExc.contains('dml_missing_record_exception') ||
        normExc.contains('invalid_response_exception')) {
      return true;
    }
    return message.contains('attempt to modify property') ||
        message.contains('call to a member function') ||
        message.contains('attempt to read property');
  }

  static String friendlyModuleDisabled(String fn) {
    if (fn.startsWith('mod_quiz')) return 'Moodle quizzes are disabled on this server.';
    if (fn.startsWith('mod_assign')) return 'Moodle assignments are disabled on this server.';
    if (fn.startsWith('mod_forum')) return 'Moodle forums are disabled on this server.';
    if (fn.startsWith('gradereport')) return 'Moodle gradebook is disabled on this server.';
    return 'This Moodle feature is disabled on this server.';
  }

  static String friendlyServerError(String fn) {
    if (fn.startsWith('gradereport') || fn == 'mod_assign_get_submission_status') {
      return 'Moodle returned a server gradebook error for this course.';
    }
    if (fn.startsWith('mod_quiz')) return 'Moodle returned a server error while reading quizzes.';
    if (fn.startsWith('mod_assign')) return 'Moodle returned a server error while reading assignments.';
    if (fn.startsWith('mod_forum')) return 'Moodle returned a server error while reading forums.';
    return 'Moodle returned an internal server error for this request.';
  }
}
