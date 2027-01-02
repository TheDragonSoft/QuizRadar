import 'package:dio/dio.dart';

import '../connector.dart';
import 'gmail_sync_helpers.dart';

/// Incremental Gmail History API cursor and paginated `/messages` discovery
/// helpers (`UC-06.3`).
class GmailHistoryCursor {
  static const int maxMessageListPages = 3;
  static const int maxHistoryPages = 5;
  static const String _historyFields =
      'history(messagesAdded/message(id,threadId)),historyId,nextPageToken';
  static const String _listFields = 'messages(id,threadId),nextPageToken';

  /// Returns the numerically larger Gmail `historyId` string.
  static String? maxHistoryId(String? a, String? b) {
    if (a == null || a.isEmpty) return (b != null && b.isNotEmpty) ? b : null;
    if (b == null || b.isEmpty) return a;
    final biA = BigInt.tryParse(a);
    final biB = BigInt.tryParse(b);
    if (biA != null && biB != null) return biB > biA ? b : a;
    if (biA != null && biB == null) return a;
    return b;
  }

  /// Queries `users.history.list` incrementally from [startHistoryId].
  /// Signals `fallbackToSearch: true` on HTTP 404 (expired historyId) or
  /// non-auth format mismatches so the caller falls back to `/messages`.
  static Future<({
    List<String> messageIds,
    String? historyId,
    bool fallbackToSearch,
    ConnectorErrorKind errorKind,
  })> listHistoryAdded({
    required Dio dio,
    required String startHistoryId,
    required Options authOptions,
    CancelToken? cancelToken,
  }) async {
    final ids = <String>[];
    final seen = <String>{};
    String? latestHistoryId;
    String? pageToken;

    for (var page = 0; page < maxHistoryPages; page++) {
      try {
        final res = await dio.get<Map<String, dynamic>>(
          '/history',
          queryParameters: {
            'startHistoryId': startHistoryId,
            'historyTypes': 'messageAdded',
            'maxResults': 100,
            'fields': _historyFields,
            if (pageToken != null) 'pageToken': pageToken,
          },
          options: authOptions,
          cancelToken: cancelToken,
        );
        final data = res.data;
        if (data == null ||
            (!data.containsKey('historyId') && !data.containsKey('history'))) {
          return (
            messageIds: const <String>[],
            historyId: null,
            fallbackToSearch: true,
            errorKind: ConnectorErrorKind.none,
          );
        }
        latestHistoryId = maxHistoryId(
          latestHistoryId,
          data['historyId']?.toString(),
        );
        for (final entry in (data['history'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()) {
          for (final added
              in (entry['messagesAdded'] as List<dynamic>? ?? const [])
                  .whereType<Map<String, dynamic>>()) {
            final msg = added['message'] as Map<String, dynamic>?;
            final id = msg?['id']?.toString();
            if (id != null && id.isNotEmpty && seen.add(id)) {
              ids.add(id);
            }
          }
        }
        final next = data['nextPageToken']?.toString();
        if (next == null || next.isEmpty) {
          pageToken = null;
          break;
        }
        pageToken = next;
        if (page == maxHistoryPages - 1) {
          return (
            messageIds: const <String>[],
            historyId: null,
            fallbackToSearch: true,
            errorKind: ConnectorErrorKind.none,
          );
        }
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) rethrow;
        final status = e.response?.statusCode;
        if (status == 404 || status == 400) {
          return (
            messageIds: const <String>[],
            historyId: null,
            fallbackToSearch: true,
            errorKind: ConnectorErrorKind.none,
          );
        }
        final kind = GmailSyncHelpers.classifyError(e);
        if (kind == ConnectorErrorKind.authExpired ||
            kind == ConnectorErrorKind.rateLimited ||
            kind == ConnectorErrorKind.offline) {
          return (
            messageIds: const <String>[],
            historyId: null,
            fallbackToSearch: false,
            errorKind: kind,
          );
        }
        return (
          messageIds: const <String>[],
          historyId: null,
          fallbackToSearch: true,
          errorKind: ConnectorErrorKind.none,
        );
      }
    }

    return (
      messageIds: ids,
      historyId: latestHistoryId,
      fallbackToSearch: false,
      errorKind: ConnectorErrorKind.none,
    );
  }

  /// Paginates `users.messages.list` up to [maxPages] (50 IDs per page)
  /// using partial `fields` projection.
  static Future<List<String>> listMessagesPaginated({
    required Dio dio,
    required String query,
    required Options authOptions,
    int maxPages = maxMessageListPages,
    CancelToken? cancelToken,
  }) async {
    final ids = <String>[];
    final seen = <String>{};
    String? pageToken;

    for (var page = 0; page < maxPages; page++) {
      final res = await dio.get<Map<String, dynamic>>(
        '/messages',
        queryParameters: {
          'q': query,
          'maxResults': 50,
          'fields': _listFields,
          if (pageToken != null) 'pageToken': pageToken,
        },
        options: authOptions,
        cancelToken: cancelToken,
      );
      for (final m in (res.data?['messages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final id = m['id']?.toString();
        if (id != null && id.isNotEmpty && seen.add(id)) {
          ids.add(id);
        }
      }
      final next = res.data?['nextPageToken']?.toString();
      if (next == null || next.isEmpty) break;
      pageToken = next;
    }
    return ids;
  }

  /// Best-effort fetch of current `historyId` from `/profile?fields=historyId`.
  static Future<String?> fetchProfileHistoryId({
    required Dio dio,
    required Options authOptions,
    CancelToken? cancelToken,
  }) async {
    try {
      final res = await dio.get<Map<String, dynamic>>(
        '/profile',
        queryParameters: const {'fields': 'historyId'},
        options: authOptions,
        cancelToken: cancelToken,
      );
      final id = res.data?['historyId']?.toString();
      return (id != null && id.isNotEmpty) ? id : null;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      return null;
    } catch (_) {
      return null;
    }
  }
}
