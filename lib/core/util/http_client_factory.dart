import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Factory for pooled, keep-alive, gzip-enabled [Dio] HTTP clients.
///
/// Centralizes connection-pool tuning (`maxConnectionsPerHost`, `idleTimeout`)
/// and compression headers across Moodle, Gmail, ICS, and Google OAuth clients
/// so Riverpod providers can manage lifecycle disposal via `ref.onDispose`.
class HttpClientFactory {
  const HttpClientFactory._();

  static const int defaultMaxConnectionsPerHost = 8;
  static const Duration defaultIdleTimeout = Duration(seconds: 30);
  static const Duration defaultConnectTimeout = Duration(seconds: 12);
  static const Duration defaultReceiveTimeout = Duration(seconds: 20);

  /// Creates a tuned [Dio] instance backed by an [IOHttpClientAdapter] with
  /// HTTP keep-alive pooling and `Accept-Encoding: gzip`.
  static Dio create({
    String baseUrl = '',
    Duration connectTimeout = defaultConnectTimeout,
    Duration receiveTimeout = defaultReceiveTimeout,
    String? contentType,
    ResponseType responseType = ResponseType.json,
    Map<String, dynamic>? headers,
    int maxConnectionsPerHost = defaultMaxConnectionsPerHost,
    Duration idleTimeout = defaultIdleTimeout,
  }) {
    final mergedHeaders = <String, dynamic>{
      HttpHeaders.acceptEncodingHeader: 'gzip',
      if (headers != null) ...headers,
    };

    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        contentType: contentType,
        responseType: responseType,
        headers: mergedHeaders,
      ),
    );

    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..maxConnectionsPerHost = maxConnectionsPerHost
        ..idleTimeout = idleTimeout
        ..autoUncompress = true,
    );

    return dio;
  }
}
