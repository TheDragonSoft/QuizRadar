import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/ics_parser.dart';
import '../connector.dart';
import 'ics_subscription.dart';

export 'ics_subscription.dart';

/// Resilient `.ics` / `webcal://` calendar feed client (`UC-06.4`–`06.6`).
class IcsFeedClient {
  IcsFeedClient({Dio? dio, IcsParser? parser})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 20),
              responseType: ResponseType.plain,
            ),
          ),
      _parser = parser ?? const IcsParser();

  static const int maxFeeds = 10;

  final Dio _dio;
  final IcsParser _parser;

  /// Normalizes `webcal://` -> `https://` and rejects insecure `http://` URLs.
  static String normalizeFeedUrl(String raw) {
    var clean = raw.trim();
    if (clean.toLowerCase().startsWith('webcal://')) {
      clean = 'https://${clean.substring(9)}';
    }
    final uri = Uri.tryParse(clean);
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      throw ArgumentError(
        'Calendar feed URL must start with https:// or webcal://',
      );
    }
    return uri.toString();
  }

  static String stripQueryForDisplay(String url) =>
      IcsFeedSubscription.stripQueryForDisplay(url);

  /// Validates that a URL returns a valid `BEGIN:VCALENDAR` document.
  Future<IcsParseResult> validateAndFetch({
    required String url,
    required ScheduleData schedule,
    bool importRecurringSlots = false,
    DateTime? windowStart,
    DateTime? windowEnd,
    CancelToken? cancelToken,
  }) async {
    final cleanUrl = normalizeFeedUrl(url);
    final res = await _dio.get<String>(cleanUrl, cancelToken: cancelToken);
    final body = res.data ?? '';
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('<!DOCTYPE') ||
        trimmed.startsWith('<html') ||
        !body.contains('BEGIN:VCALENDAR')) {
      throw const FormatException(
        'This URL did not return a valid calendar (.ics) file.',
      );
    }
    return _parser.parseDetailed(
      body,
      schedule: schedule,
      importRecurringSlots: importRecurringSlots,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );
  }

  Future<SyncPayload> syncFeeds({
    required List<String> feedUrls,
    required ScheduleData schedule,
    DateTime? windowStart,
    DateTime? windowEnd,
    CancelToken? cancelToken,
  }) async {
    final subs = <IcsFeedSubscription>[];
    final seen = <String>{};
    for (var i = 0; i < feedUrls.length; i++) {
      try {
        final norm = normalizeFeedUrl(feedUrls[i]);
        if (!seen.add(norm)) continue;
        subs.add(IcsFeedSubscription(id: 'ics_$i', label: '', url: norm));
      } catch (_) {
        // Ignore invalid legacy URLs in batch sync.
      }
    }
    final res = await syncSubscriptions(
      subscriptions: subs,
      schedule: schedule,
      windowStart: windowStart,
      windowEnd: windowEnd,
      cancelToken: cancelToken,
    );
    return res.payload;
  }

  Future<IcsSubscriptionSyncResult> syncSubscriptions({
    required List<IcsFeedSubscription> subscriptions,
    required ScheduleData schedule,
    DateTime? windowStart,
    DateTime? windowEnd,
    CancelToken? cancelToken,
  }) async {
    final bounded = subscriptions.take(maxFeeds).toList();
    final assessments = <Assessment>[];
    final cancelledUids = <String>[];
    final recurringSlots = <ScheduleSlot>[];
    final errors = <String>[];
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final updated = List<IcsFeedSubscription>.from(bounded);

    await Future.wait([
      for (var i = 0; i < bounded.length; i++)
        () async {
          final sub = bounded[i];
          if (!sub.enabled || (cancelToken?.isCancelled ?? false)) return;
          try {
            final parsed = await validateAndFetch(
              url: sub.url,
              schedule: schedule,
              importRecurringSlots: sub.importRecurringSlots,
              windowStart: windowStart,
              windowEnd: windowEnd,
              cancelToken: cancelToken,
            );
            assessments.addAll(parsed.assessments);
            cancelledUids.addAll(parsed.cancelledUids);
            recurringSlots.addAll(parsed.recurringSlots);
            updated[i] = sub.copyWith(
              lastSyncedIso: nowIso,
              lastItemCount: parsed.assessments.length,
              clearError: true,
            );
          } on DioException catch (e) {
            if (e.type == DioExceptionType.cancel) return;
            final safeUri = stripQueryForDisplay(sub.url);
            final label = sub.label.trim().isNotEmpty ? sub.label.trim() : safeUri;
            final msg = _friendlyError(e);
            errors.add('$label: $msg');
            updated[i] = sub.copyWith(lastError: msg);
          } catch (e) {
            final safeUri = stripQueryForDisplay(sub.url);
            final label = sub.label.trim().isNotEmpty ? sub.label.trim() : safeUri;
            final msg = _friendlyError(e);
            errors.add('$label: $msg');
            updated[i] = sub.copyWith(lastError: msg);
          }
        }(),
    ]);

    if (cancelToken?.isCancelled ?? false) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: 'ics'),
        reason: 'ICS sync cancelled',
      );
    }

    return IcsSubscriptionSyncResult(
      payload: SyncPayload(
        assessments: assessments,
        errors: errors,
        cancelledExternalIds: cancelledUids,
      ),
      updatedSubscriptions: updated,
      recurringSlots: recurringSlots,
    );
  }

  static String _friendlyError(Object e) {
    if (e is FormatException) return e.message;
    if (e is DioException) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) {
        return 'Calendar feed requires sign-in or the link expired.';
      }
      if (status == 404) return 'Calendar feed not found. Check the link.';
      if (e.type == DioExceptionType.badCertificate) {
        return "Could not verify the calendar server's security certificate.";
      }
      if (e.error is SocketException || e.type == DioExceptionType.connectionError) {
        return 'Could not reach calendar feed. Check your internet connection.';
      }
      if (e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout) {
        return 'Calendar feed did not respond in time. Try again shortly.';
      }
    }
    return 'Could not sync this calendar feed.';
  }
}
