import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../connector.dart';
import 'gmail_sync_helpers.dart';

/// Parsed sub-response from a Gmail `multipart/mixed` batch response.
class GmailBatchPartResult {
  const GmailBatchPartResult({
    required this.index,
    required this.statusCode,
    this.data,
    this.rawBody = '',
  });

  final int index;
  final int statusCode;
  final Map<String, dynamic>? data;
  final String rawBody;
}

/// Multipart MIME codec and transport for Google's Gmail Batch API
/// (`POST https://www.googleapis.com/batch/gmail/v1`, up to 50 sub-requests
/// per HTTP round-trip, `UC-06.3`).
class GmailBatchTransport {
  static const String batchEndpoint = 'https://www.googleapis.com/batch/gmail/v1';
  static const int maxBatchSize = 50;
  static const String messageFieldsMask =
      'id,threadId,historyId,labelIds,snippet,payload(mimeType,headers(name,value),body/data,parts(mimeType,body/data,parts(mimeType,body/data,parts(mimeType,body/data))))';

  static final _boundaryRe = RegExp(
    r'boundary\s*=\s*"?([^";\s]+)"?',
    caseSensitive: false,
  );
  static final _contentIdIdxRe = RegExp(r'item-(\d+)');
  static final _httpStatusRe = RegExp(r'^HTTP/\d(?:\.\d)?\s+(\d{3})');
  static final _lineBreakRe = RegExp(r'\r?\n');

  /// Encodes up to [maxBatchSize] `users.messages.get` requests into a single
  /// RFC 2046 `multipart/mixed` HTTP batch body with [messageFieldsMask].
  static String encodeBatchRequest({
    required List<String> messageIds,
    required String boundary,
  }) {
    final encodedFields = Uri.encodeQueryComponent(messageFieldsMask);
    final sb = StringBuffer();
    for (var i = 0; i < messageIds.length; i++) {
      final safeId = Uri.encodeComponent(messageIds[i]);
      sb.write('--$boundary\r\n');
      sb.write('Content-Type: application/http\r\n');
      sb.write('Content-ID: <item-$i>\r\n\r\n');
      sb.write(
        'GET /gmail/v1/users/me/messages/$safeId?format=full&fields=$encodedFields\r\n\r\n',
      );
    }
    sb.write('--$boundary--\r\n');
    return sb.toString();
  }

  /// Extracts the MIME boundary when [contentType] is `multipart/mixed`.
  static String? extractBoundary(String? contentType) {
    if (contentType == null) return null;
    if (!contentType.toLowerCase().contains('multipart/mixed')) return null;
    return _boundaryRe.firstMatch(contentType)?.group(1);
  }

  /// Parses a `multipart/mixed` batch response into individual part results.
  static List<GmailBatchPartResult> parseBatchResponse({
    required String rawBody,
    required String boundary,
  }) {
    final delimiter = '--$boundary';
    final segments = rawBody.split(delimiter);
    final parts = <GmailBatchPartResult>[];
    var sequentialIdx = 0;

    // Skip preamble (index 0) and epilogue (starts with '--').
    for (var i = 1; i < segments.length; i++) {
      final seg = segments[i];
      if (seg.startsWith('--')) break;
      final trimmed = seg.trim();
      if (trimmed.isEmpty) continue;

      final mimeSplit = _splitHeadersAndBody(trimmed);
      if (mimeSplit == null) continue;

      final idMatch = _contentIdIdxRe.firstMatch(mimeSplit.headers);
      final idx = idMatch != null
          ? (int.tryParse(idMatch.group(1)!) ?? sequentialIdx)
          : sequentialIdx;
      sequentialIdx++;

      final httpSplit = _splitHeadersAndBody(mimeSplit.body.trimLeft());
      final statusLine = (httpSplit?.headers ?? mimeSplit.body)
          .split(_lineBreakRe)
          .first
          .trim();
      final statusMatch = _httpStatusRe.firstMatch(statusLine);
      final statusCode = int.tryParse(statusMatch?.group(1) ?? '') ?? 500;
      final bodyText = httpSplit?.body.trim() ?? '';

      Map<String, dynamic>? parsedJson;
      if (statusCode >= 200 && statusCode < 300 && bodyText.isNotEmpty) {
        try {
          final decoded = jsonDecode(bodyText);
          if (decoded is Map<String, dynamic>) parsedJson = decoded;
        } catch (_) {}
      }

      parts.add(
        GmailBatchPartResult(
          index: idx,
          statusCode: statusCode,
          data: parsedJson,
          rawBody: bodyText,
        ),
      );
    }
    return parts;
  }

  static ({String headers, String body})? _splitHeadersAndBody(String input) {
    final crlf = input.indexOf('\r\n\r\n');
    final lf = input.indexOf('\n\n');
    if (crlf >= 0 && (lf < 0 || crlf < lf)) {
      return (headers: input.substring(0, crlf), body: input.substring(crlf + 4));
    }
    if (lf >= 0) {
      return (headers: input.substring(0, lf), body: input.substring(lf + 2));
    }
    return null;
  }

  /// Fetches [messageIds] in chunked `multipart/mixed` batch requests (<= 50/chunk).
  /// Returns `unsupported: true` when the transport/mock does not support the
  /// batch endpoint so the caller can seamlessly fall back to bounded GETs.
  static Future<({
    List<Map<String, dynamic>?> messages,
    List<String> errors,
    ConnectorErrorKind abortKind,
    bool unsupported,
  })> fetchMessagesBatch({
    required Dio dio,
    required List<String> messageIds,
    required Options authOptions,
    CancelToken? cancelToken,
  }) async {
    final results = List<Map<String, dynamic>?>.filled(messageIds.length, null);
    final errors = <String>[];
    var abortKind = ConnectorErrorKind.none;
    var rateLimitReported = false;

    for (var offset = 0; offset < messageIds.length; offset += maxBatchSize) {
      if (cancelToken?.isCancelled ?? false) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: batchEndpoint),
          reason: 'Gmail batch fetch cancelled',
        );
      }
      final end = math.min(offset + maxBatchSize, messageIds.length);
      final chunk = messageIds.sublist(offset, end);
      final boundary = 'quizradar_batch_${offset}_${chunk.length}';
      final reqBody = encodeBatchRequest(messageIds: chunk, boundary: boundary);

      Response<String> res;
      try {
        res = await dio.post<String>(
          batchEndpoint,
          data: reqBody,
          options: Options(
            headers: {
              ...?authOptions.headers,
              'Content-Type': 'multipart/mixed; boundary=$boundary',
            },
            responseType: ResponseType.plain,
          ),
          cancelToken: cancelToken,
        );
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) rethrow;
        final kind = GmailSyncHelpers.classifyError(e);
        if (kind == ConnectorErrorKind.authExpired) {
          return (messages: results, errors: errors, abortKind: ConnectorErrorKind.authExpired, unsupported: false);
        }
        if (kind == ConnectorErrorKind.offline) {
          return (messages: results, errors: [GmailSyncHelpers.friendlyError(kind, isMessageLevel: false)], abortKind: ConnectorErrorKind.offline, unsupported: false);
        }
        if (kind == ConnectorErrorKind.rateLimited) {
          return (messages: results, errors: [...errors, 'Gmail rate limit reached; remaining messages will retry next sync.'], abortKind: ConnectorErrorKind.rateLimited, unsupported: false);
        }
        if (offset == 0) {
          return (messages: results, errors: const <String>[], abortKind: ConnectorErrorKind.none, unsupported: true);
        }
        errors.add(GmailSyncHelpers.friendlyError(kind, isMessageLevel: true));
        break;
      }

      final respBoundary = extractBoundary(res.headers.value(Headers.contentTypeHeader));
      if (respBoundary == null || res.data == null) {
        if (offset == 0) {
          return (messages: results, errors: const <String>[], abortKind: ConnectorErrorKind.none, unsupported: true);
        }
        errors.add(GmailSyncHelpers.friendlyError(ConnectorErrorKind.transient, isMessageLevel: true));
        break;
      }

      final parts = parseBatchResponse(rawBody: res.data!, boundary: respBoundary);
      if (parts.isEmpty) {
        if (offset == 0) {
          return (messages: results, errors: const <String>[], abortKind: ConnectorErrorKind.none, unsupported: true);
        }
        errors.add(GmailSyncHelpers.friendlyError(ConnectorErrorKind.transient, isMessageLevel: true));
        break;
      }
      for (final part in parts) {
        final globalIdx = offset + part.index;
        if (part.statusCode == 401 || part.statusCode == 403) {
          return (
            messages: results,
            errors: errors,
            abortKind: ConnectorErrorKind.authExpired,
            unsupported: false,
          );
        }
        if (part.statusCode == 429) {
          abortKind = ConnectorErrorKind.rateLimited;
          if (!rateLimitReported) {
            rateLimitReported = true;
            errors.add(
              'Gmail rate limit reached; remaining messages will retry next sync.',
            );
          }
          continue;
        }
        if (part.statusCode == 404) continue;
        if (part.statusCode >= 200 && part.statusCode < 300) {
          if (globalIdx >= 0 && globalIdx < results.length) {
            results[globalIdx] = part.data;
          }
        } else {
          errors.add(
            GmailSyncHelpers.friendlyError(
              ConnectorErrorKind.transient,
              isMessageLevel: true,
            ),
          );
        }
      }
      if (abortKind != ConnectorErrorKind.none) break;
    }

    return (
      messages: results,
      errors: errors,
      abortKind: abortKind,
      unsupported: false,
    );
  }
}
