import 'dart:convert';

import '../core/db/app_store.dart';
import '../core/models/models.dart';

/// Persisted sync health, `AuthExpired` circuit-breaker, and exponential backoff
/// (`5m -> 15m -> 60m`) policy per connector (`UC-05.5`, `UC-05.6`, `UC-06.3`).
class SyncHealthPolicy {
  const SyncHealthPolicy(this.db);

  final AppStore db;

  static const List<int> backoffMinutes = [5, 15, 60];

  static String _authExpiredKey(String source) => '${source}_auth_expired';
  static String _authAlertSentKey(String source) => '${source}_auth_alert_sent';
  static String _backoffKey(String source) => 'sync_backoff_$source';

  Future<bool> isAuthExpired(String source) async =>
      (await db.getConfig(_authExpiredKey(source))) == '1';

  /// Marks a connector's credentials expired and returns a 1-shot [ChangeEvent]
  /// only on the first detection so users are not spammed on every sync cycle.
  Future<ChangeEvent?> markAuthExpired({
    required String source,
    required String title,
    required String summary,
    required DateTime nowUtc,
  }) async {
    await db.setConfig(_authExpiredKey(source), '1');
    final alreadyAlerted = (await db.getConfig(_authAlertSentKey(source))) == '1';
    if (alreadyAlerted) return null;
    await db.setConfig(_authAlertSentKey(source), '1');
    return ChangeEvent(
      id: 'chg_auth_expired_${source}_${nowUtc.microsecondsSinceEpoch}',
      kind: ChangeKind.sourceConflict,
      title: title,
      summary: summary,
      entityId: 'auth:$source',
      detectedAtIso: nowUtc.toUtc().toIso8601String(),
    );
  }

  /// Clears expired flag, 1-shot alert guard, and backoff counter on reconnect.
  Future<void> clearAuthExpired(String source) async {
    await db.deleteConfig(_authExpiredKey(source));
    await db.deleteConfig(_authAlertSentKey(source));
    await clearBackoff(source);
  }

  Future<void> clearBackoff(String source) async {
    await db.deleteConfig(_backoffKey(source));
  }

  /// Records a transient failure and schedules the next background retry window
  /// (`5m -> 15m -> 60m`). Returns the chosen backoff duration.
  Future<Duration> recordTransientFailure(
    String source,
    DateTime nowUtc,
  ) async {
    var failures = 0;
    final raw = await db.getConfig(_backoffKey(source));
    if (raw != null && raw.isNotEmpty) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        failures = (map['failures'] as num?)?.toInt() ?? 0;
      } catch (_) {}
    }
    final nextFailures = failures + 1;
    final idx = (nextFailures - 1).clamp(0, backoffMinutes.length - 1);
    final mins = backoffMinutes[idx];
    final nextRetry = nowUtc.toUtc().add(Duration(minutes: mins));
    await db.setConfig(
      _backoffKey(source),
      jsonEncode({
        'failures': nextFailures,
        'nextRetryIso': nextRetry.toIso8601String(),
      }),
    );
    return Duration(minutes: mins);
  }

  /// Returns true when a background sync should skip [source] due to active
  /// backoff (`manual == true` always bypasses backoff).
  Future<bool> shouldSkipForBackoff(
    String source,
    DateTime nowUtc, {
    required bool manual,
  }) async {
    if (manual) return false;
    final raw = await db.getConfig(_backoffKey(source));
    if (raw == null || raw.isEmpty) return false;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final nextRetry = DateTime.tryParse(map['nextRetryIso'] as String? ?? '');
      if (nextRetry != null && nowUtc.toUtc().isBefore(nextRetry.toUtc())) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Records a clean `skippedOffline` audit run without polluting sync errors.
  Future<void> recordSkippedOffline({
    required String source,
    required DateTime nowUtc,
  }) async {
    final iso = nowUtc.toUtc().toIso8601String();
    await db.recordSyncRun(
      SyncRun(
        id: 'run_${source}_offline_${nowUtc.microsecondsSinceEpoch}',
        source: source,
        status: SyncRunStatus.skippedOffline,
        startedAtIso: iso,
        finishedAtIso: iso,
        errorMessage: 'Device offline; sync paused until connection returns.',
      ),
    );
  }
}
