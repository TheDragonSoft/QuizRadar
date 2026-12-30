import 'dart:convert';

import '../../core/models/models.dart';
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
    this.etag,
    this.lastModified,
    this.contentSha256,
  });

  final String id;
  final String label;
  final String url;
  final bool enabled;
  final bool importRecurringSlots;
  final String? lastSyncedIso;
  final int lastItemCount;
  final String? lastError;
  final String? etag;
  final String? lastModified;
  final String? contentSha256;

  /// Safe display URL with query strings/tokens stripped (`UC-06.4`).
  String get safeDisplayUrl => stripQueryForDisplay(url);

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

  IcsFeedSubscription copyWith({
    String? label,
    String? url,
    bool? enabled,
    bool? importRecurringSlots,
    String? lastSyncedIso,
    int? lastItemCount,
    String? lastError,
    bool clearError = false,
    String? etag,
    String? lastModified,
    String? contentSha256,
    bool clearCache = false,
  }) => IcsFeedSubscription(
    id: id,
    label: label ?? this.label,
    url: url ?? this.url,
    enabled: enabled ?? this.enabled,
    importRecurringSlots: importRecurringSlots ?? this.importRecurringSlots,
    lastSyncedIso: lastSyncedIso ?? this.lastSyncedIso,
    lastItemCount: lastItemCount ?? this.lastItemCount,
    lastError: clearError ? null : (lastError ?? this.lastError),
    etag: clearCache ? null : (etag ?? this.etag),
    lastModified: clearCache ? null : (lastModified ?? this.lastModified),
    contentSha256: clearCache ? null : (contentSha256 ?? this.contentSha256),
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
    if (etag != null) 'etag': etag,
    if (lastModified != null) 'lastModified': lastModified,
    if (contentSha256 != null) 'contentSha256': contentSha256,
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
        etag: json['etag'] as String?,
        lastModified: json['lastModified'] as String?,
        contentSha256: json['contentSha256'] as String?,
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
    this.unchangedFeedCount = 0,
  });

  final SyncPayload payload;
  final List<IcsFeedSubscription> updatedSubscriptions;
  final List<ScheduleSlot> recurringSlots;
  final int unchangedFeedCount;
}
