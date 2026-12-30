enum SyncRunStatus {
  idle('Idle'),
  queued('Queued'),
  running('Syncing…'),
  skippedOffline('Offline — skipped'),
  succeeded('Synced'),
  partialSuccess('Synced with warnings'),
  authExpired('Sign-in expired'),
  failedTransient('Sync failed');

  const SyncRunStatus(this.label);
  final String label;

  static SyncRunStatus fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => SyncRunStatus.idle,
  );
}

/// Audit log record for every sync attempt (`03-DOMAIN-AND-DATA.md`).
class SyncRun {
  SyncRun({
    required this.id,
    required this.source,
    required this.status,
    required this.startedAtIso,
    this.finishedAtIso,
    this.itemsFetched = 0,
    this.changesEmitted = 0,
    this.errorCode,
    String? errorMessage,
  }) : errorMessage = sanitizeErrorMessage(errorMessage);

  final String id;
  final String source;
  final SyncRunStatus status;
  final String startedAtIso;
  final String? finishedAtIso;
  final int itemsFetched;
  final int changesEmitted;
  final String? errorCode;
  final String? errorMessage;

  static final RegExp _wsTokenRe = RegExp(
    r'wstoken=[^&\s]+',
    caseSensitive: false,
  );
  static final RegExp _bearerRe = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _querySecretRe = RegExp(
    r'\b(access_token|refresh_token|authtoken|private_token|token|secret|api_key|key)=[^&\s]+',
    caseSensitive: false,
  );
  static final RegExp _jsonSecretRe = RegExp(
    r'"(access_token|refresh_token|wstoken|authtoken|private_token|token|secret|api_key)"\s*:\s*"[^"]*"',
    caseSensitive: false,
  );

  /// Redacts tokens and credentials before any persistence or UI display.
  static String? sanitizeErrorMessage(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed
        .replaceAll(_wsTokenRe, 'wstoken=[REDACTED]')
        .replaceAll(_bearerRe, 'Bearer [REDACTED]')
        .replaceAllMapped(_querySecretRe, (m) => '${m.group(1)}=[REDACTED]')
        .replaceAllMapped(_jsonSecretRe, (m) => '"${m.group(1)}":"[REDACTED]"');
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    'status': status.name,
    'startedAtIso': startedAtIso,
    if (finishedAtIso != null) 'finishedAtIso': finishedAtIso,
    'itemsFetched': itemsFetched,
    'changesEmitted': changesEmitted,
    if (errorCode != null) 'errorCode': errorCode,
    if (errorMessage != null) 'errorMessage': errorMessage,
  };

  factory SyncRun.fromJson(Map<String, dynamic> json) => SyncRun(
    id: (json['id'] as String).trim(),
    source: (json['source'] as String? ?? '').trim(),
    status: SyncRunStatus.fromString(json['status'] as String?),
    startedAtIso:
        (json['startedAtIso'] ?? json['started_at_iso'] ?? '') as String,
    finishedAtIso:
        (json['finishedAtIso'] ?? json['finished_at_iso']) as String?,
    itemsFetched:
        ((json['itemsFetched'] ?? json['items_fetched']) as num?)?.toInt() ?? 0,
    changesEmitted:
        ((json['changesEmitted'] ?? json['changes_emitted']) as num?)
            ?.toInt() ??
        0,
    errorCode: (json['errorCode'] ?? json['error_code']) as String?,
    errorMessage: (json['errorMessage'] ?? json['error_message']) as String?,
  );
}
