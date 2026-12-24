import '../core/models/models.dart';

class SyncState {
  const SyncState({
    this.isSyncing = false,
    this.activeSyncSource,
    this.lastSyncSummary,
    this.syncErrors = const [],
    this.recentRuns = const [],
    this.moodleAuthExpired = false,
    this.gmailAuthExpired = false,
  });

  final bool isSyncing;
  final String? activeSyncSource;
  final String? lastSyncSummary;
  final List<String> syncErrors;
  final List<SyncRun> recentRuns;
  final bool moodleAuthExpired;
  final bool gmailAuthExpired;

  SyncState copyWith({
    bool? isSyncing,
    String? activeSyncSource,
    bool clearActiveSource = false,
    String? lastSyncSummary,
    List<String>? syncErrors,
    List<SyncRun>? recentRuns,
    bool? moodleAuthExpired,
    bool? gmailAuthExpired,
  }) => SyncState(
    isSyncing: isSyncing ?? this.isSyncing,
    activeSyncSource: clearActiveSource ? null : (activeSyncSource ?? this.activeSyncSource),
    lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
    syncErrors: syncErrors ?? this.syncErrors,
    recentRuns: recentRuns ?? this.recentRuns,
    moodleAuthExpired: moodleAuthExpired ?? this.moodleAuthExpired,
    gmailAuthExpired: gmailAuthExpired ?? this.gmailAuthExpired,
  );
}
