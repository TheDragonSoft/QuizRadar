import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../../core/parse/ics_parser.dart';
import '../connector.dart';

/// Persisted calendar feed subscription (`UC-06.4`–`06.5`).
class IcsFeedSubscription {
  const IcsFeedSubscription({
    required this.id,
    required this.label,
    required this.url,
    this.enabled = true,
    this.importRecurringSlots = false,
    this.lastSyncedIso,
    this.lastItemCount = 0,
    this.lastError,
  });

  final String id;
  final String label;
  final String url;
  final bool enabled;
  final bool importRecurringSlots;
  final String? lastSyncedIso;
  final int lastItemCount;
  final String? lastError;

  /// Safe display URL with query strings/tokens stripped (`UC-06.4`).
  String get safeDisplayUrl => IcsFeedClient.stripQueryForDisplay(url);

  IcsFeedSubscription copyWith({
    String? label,
    String? url,
    bool? enabled,
    bool? importRecurringSlots,
    String? lastSyncedIso,
    int? lastItemCount,
    String? lastError,
    bool clearError = false,
  }) => IcsFeedSubscription(
    id: id,
    label: label ?? this.label,
    url: url ?? this.url,
    enabled: enabled ?? this.enabled,
    importRecurringSlots: importRecurringSlots ?? this.importRecurringSlots,
    lastSyncedIso: lastSyncedIso ?? this.lastSyncedIso,
    lastItemCount: lastItemCount ?? this.lastItemCount,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'url': url,
    'enabled': enabled,
    'importRecurringSlots': importRecurringSlots,
    'lastSyncedIso': lastSyncedIso,
    'lastItemCount': lastItemCount,
    'lastError': lastError,
  };

  factory IcsFeedSubscription.fromJson(Map<String, dynamic> json) =>
      IcsFeedSubscription(
        id: json['id'] as String? ?? 'ics_${DateTime.now().microsecondsSinceEpoch}',
        label: json['label'] as String? ?? 'Calendar Feed',
        url: json['url'] as String? ?? '',
        enabled: json['enabled'] as bool? ?? true,
        importRecurringSlots: json['importRecurringSlots'] as bool? ?? false,
        lastSyncedIso: json['lastSyncedIso'] as String?,
        lastItemCount: (json['lastItemCount'] as num?)?.toInt() ?? 0,
        lastError: json['lastError'] as String?,
      );

  static List<IcsFeedSubscription> decodeList(
    String? rawSubs, {
    String? legacyUrlsRaw,
  }) {
    if (rawSubs != null && rawSubs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSubs);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((m) => IcsFeedSubscription.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      } catch (_) {}
    }
    if (legacyUrlsRaw != null && legacyUrlsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(legacyUrlsRaw);
        if (decoded is List) {
          return [
            for (var i = 0; i < decoded.length; i++)
              IcsFeedSubscription(
                id: 'ics_legacy_$i',
                label: Uri.tryParse(decoded[i].toString())?.host ?? 'Calendar Feed',
                url: decoded[i].toString(),
              ),
          ];
        }
      } catch (_) {}
    }
    return const [];
  }
}

class IcsSubscriptionSyncResult {
  const IcsSubscriptionSyncResult({
    required this.payload,
    required this.updatedSubscriptions,
    this.recurringSlots = const [],
  });

  final SyncPayload payload;
  final List<IcsFeedSubscription> updatedSubscriptions;
  final List<ScheduleSlot> recurringSlots;
}

/// Resilient `.ics` / `webcal://` calendar feed client (`UC-06.4`–`06.6`).
class IcsFeedClient {
  IcsFeedClient({Dio? dio, IcsParser? parser})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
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

  static String stripQueryForDisplay(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return 'calendar feed';
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    ).toString();
  }

  /// Validates that a URL returns a valid `BEGIN:VCALENDAR` document.
  Future<IcsParseResult> validateAndFetch({
    required String url,
    required ScheduleData schedule,
    bool importRecurringSlots = false,
    DateTime? windowStart,
    DateTime? windowEnd,
  }) async {
    final cleanUrl = normalizeFeedUrl(url);
    final res = await _dio.get<String>(cleanUrl);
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
    );
    return res.payload;
  }

  Future<IcsSubscriptionSyncResult> syncSubscriptions({
    required List<IcsFeedSubscription> subscriptions,
    required ScheduleData schedule,
    DateTime? windowStart,
    DateTime? windowEnd,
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
          if (!sub.enabled) return;
          try {
            final parsed = await validateAndFetch(
              url: sub.url,
              schedule: schedule,
              importRecurringSlots: sub.importRecurringSlots,
              windowStart: windowStart,
              windowEnd: windowEnd,
            );
            assessments.addAll(parsed.assessments);
            cancelledUids.addAll(parsed.cancelledUids);
            recurringSlots.addAll(parsed.recurringSlots);
            updated[i] = sub.copyWith(
              lastSyncedIso: nowIso,
              lastItemCount: parsed.assessments.length,
              clearError: true,
            );
          } catch (e) {
            final safeUri = stripQueryForDisplay(sub.url);
            final label = sub.label.trim().isNotEmpty ? sub.label.trim() : safeUri;
            final msg = _friendlyError(e);
            errors.add('$label: $msg');
            updated[i] = sub.copyWith(lastError: msg);
          }
        }(),
    ]);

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
