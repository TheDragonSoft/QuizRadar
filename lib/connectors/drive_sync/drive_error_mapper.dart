import 'dart:convert';

import 'package:dio/dio.dart';

/// Human-readable error thrown by `DriveAppDataSync` instead of raw Dio dumps.
class DriveSyncException implements Exception {
  const DriveSyncException(this.message, {this.statusCode, this.reason});
  final String message;
  final int? statusCode;
  final String? reason;

  @override
  String toString() => message;
}

DriveSyncException translateDriveDioError(DioException e) {
  final status = e.response?.statusCode;
  String? apiMsg;
  String? reason;
  final raw = e.response?.data;
  Map<String, dynamic>? body;
  if (raw is Map<String, dynamic>) {
    body = raw;
  } else if (raw is String && raw.trim().startsWith('{')) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
  } else if (raw is List<int> && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(utf8.decode(raw, allowMalformed: true));
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
  }
  final err = body?['error'];
  if (err is Map<String, dynamic>) {
    apiMsg = err['message']?.toString().trim();
    final errs = err['errors'];
    if (errs is List && errs.isNotEmpty && errs.first is Map) {
      reason = (errs.first as Map)['reason']?.toString().trim();
    }
    reason ??= err['status']?.toString().trim();
  }

  final lowerMsg = (apiMsg ?? '').toLowerCase();
  final lowerReason = (reason ?? '').toLowerCase();
  if (status == 401) {
    return const DriveSyncException(
      'Your Google session expired. Sign out and reconnect Google, then try again.',
      statusCode: 401,
      reason: 'unauthorized',
    );
  }
  if (status == 403) {
    if (lowerReason == 'accessnotconfigured' ||
        lowerMsg.contains('has not been used in project') ||
        lowerMsg.contains('is disabled')) {
      return const DriveSyncException(
        'Google Drive API is disabled on this Google Cloud project. Enable Google Drive API in Google Cloud Console, or use Local backup (.qradar) below.',
        statusCode: 403,
        reason: 'accessNotConfigured',
      );
    }
    if (lowerReason == 'insufficientpermissions' ||
        lowerReason == 'permission_denied' ||
        lowerMsg.contains('insufficient authentication scopes') ||
        lowerMsg.contains('insufficient permission')) {
      return const DriveSyncException(
        'Drive backup permission was not granted. Sign out of Google and sign back in with Google Drive access checked.',
        statusCode: 403,
        reason: 'insufficientPermissions',
      );
    }
    return DriveSyncException(
      apiMsg != null && apiMsg.isNotEmpty
          ? 'Access denied by Google Drive ($apiMsg).'
          : 'Access denied by Google Drive (403). Sign out and reconnect Google, or verify Google Drive API is enabled.',
      statusCode: 403,
      reason: reason,
    );
  }
  if (e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.receiveTimeout ||
      e.type == DioExceptionType.connectionError) {
    return const DriveSyncException(
      'Could not reach Google Drive. Check your internet connection and try again.',
    );
  }
  return DriveSyncException(
    apiMsg != null && apiMsg.isNotEmpty
        ? apiMsg
        : 'Google Drive request failed${status != null ? ' (HTTP $status)' : ''}. Try again later.',
    statusCode: status,
    reason: reason,
  );
}
