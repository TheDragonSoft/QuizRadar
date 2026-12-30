import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../connector.dart';
import 'gmail_batch_transport.dart';

/// Error classification and batch/bounded concurrent message fetch helpers for
/// `GmailClient` (`UC-06.3`, `UC-10.1`).
class GmailSyncHelpers {
  static const int maxConcurrentMessages = 5;

  static ConnectorErrorKind classifyError(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403) return ConnectorErrorKind.authExpired;
      if (status == 429) return ConnectorErrorKind.rateLimited;
      final body = error.response?.data?.toString().toLowerCase() ?? '';
      if (body.contains('invalid_grant') ||
          body.contains('invalid credentials')) {
        return ConnectorErrorKind.authExpired;
      }
      if (error.error is SocketException ||
          error.type == DioExceptionType.connectionError) {
        return ConnectorErrorKind.offline;
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.badCertificate) {
        return ConnectorErrorKind.tlsOrNetwork;
      }
    }
    return ConnectorErrorKind.transient;
  }

  static String friendlyError(
    ConnectorErrorKind kind, {
    required bool isMessageLevel,
  }) => switch (kind) {
    ConnectorErrorKind.authExpired =>
      'Google session expired. Reconnect in Settings.',
    ConnectorErrorKind.rateLimited =>
      'Gmail rate limit reached. Sync will retry automatically.',
    ConnectorErrorKind.offline => 'No network connection while reaching Gmail.',
    ConnectorErrorKind.tlsOrNetwork =>
      'Could not reach Gmail securely or the connection timed out. Try again shortly.',
    _ => isMessageLevel
        ? 'Could not read one Gmail message. Sync will retry next time.'
        : 'Could not load Gmail messages. Try syncing again.',
  };

  /// Uses Gmail multipart batch API when [useBatchApi] is true and there are
  /// multiple unseen messages; falls back seamlessly to [fetchMessagesBounded].
  static Future<({
    List<Map<String, dynamic>?> messages,
    List<String> errors,
    ConnectorErrorKind abortKind,
  })> fetchMessagesOptimized({
    required Dio dio,
    required List<String> messageIds,
    required Options authOptions,
    bool useBatchApi = true,
    CancelToken? cancelToken,
  }) async {
    if (messageIds.isEmpty) {
      return (
        messages: const <Map<String, dynamic>?>[],
        errors: const <String>[],
        abortKind: ConnectorErrorKind.none,
      );
    }
    if (useBatchApi && messageIds.length > 1) {
      final batch = await GmailBatchTransport.fetchMessagesBatch(
        dio: dio,
        messageIds: messageIds,
        authOptions: authOptions,
        cancelToken: cancelToken,
      );
      if (!batch.unsupported) {
        return (
          messages: batch.messages,
          errors: batch.errors,
          abortKind: batch.abortKind,
        );
      }
    }
    return fetchMessagesBounded(
      dio: dio,
      messageIds: messageIds,
      authOptions: authOptions,
      cancelToken: cancelToken,
    );
  }

  /// Fetches Gmail message payloads in bounded concurrency ([maxConcurrentMessages])
  /// with partial `fields` projection, preserving deterministic [messageIds]
  /// order and stopping immediately on `AuthExpired`, HTTP `429`, or cancel.
  static Future<({
    List<Map<String, dynamic>?> messages,
    List<String> errors,
    ConnectorErrorKind abortKind,
  })> fetchMessagesBounded({
    required Dio dio,
    required List<String> messageIds,
    required Options authOptions,
    CancelToken? cancelToken,
  }) async {
    final results = List<Map<String, dynamic>?>.filled(messageIds.length, null);
    final perIndexError = List<String?>.filled(messageIds.length, null);
    var abortKind = ConnectorErrorKind.none;
    var rateLimitReported = false;
    var offlineReported = false;
    var nextIdx = 0;

    final workerCount = math.min(maxConcurrentMessages, messageIds.length);
    Future<void> worker() async {
      while (true) {
        if ((cancelToken?.isCancelled ?? false) ||
            abortKind == ConnectorErrorKind.authExpired ||
            abortKind == ConnectorErrorKind.rateLimited ||
            abortKind == ConnectorErrorKind.offline) {
          return;
        }
        final idx = nextIdx++;
        if (idx >= messageIds.length) return;
        final id = messageIds[idx];
        try {
          final res = await dio.get<Map<String, dynamic>>(
            '/messages/$id',
            queryParameters: const {
              'format': 'full',
              'fields': GmailBatchTransport.messageFieldsMask,
            },
            options: authOptions,
            cancelToken: cancelToken,
          );
          results[idx] = res.data;
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel) return;
          final kind = classifyError(e);
          if (kind == ConnectorErrorKind.authExpired) {
            abortKind = ConnectorErrorKind.authExpired;
            return;
          }
          if (kind == ConnectorErrorKind.rateLimited) {
            if (abortKind == ConnectorErrorKind.none) {
              abortKind = ConnectorErrorKind.rateLimited;
            }
            if (!rateLimitReported) {
              rateLimitReported = true;
              perIndexError[idx] =
                  'Gmail rate limit reached; remaining messages will retry next sync.';
            }
            return;
          }
          if (kind == ConnectorErrorKind.offline) {
            if (abortKind == ConnectorErrorKind.none) {
              abortKind = ConnectorErrorKind.offline;
            }
            if (!offlineReported) {
              offlineReported = true;
              perIndexError[idx] = friendlyError(kind, isMessageLevel: false);
            }
            return;
          }
          perIndexError[idx] = friendlyError(kind, isMessageLevel: true);
        } catch (e) {
          final kind = classifyError(e);
          perIndexError[idx] = friendlyError(kind, isMessageLevel: true);
        }
      }
    }

    if (workerCount > 0) {
      await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
    }
    return (
      messages: results,
      errors: [for (final err in perIndexError) if (err != null) err],
      abortKind: abortKind,
    );
  }
}
