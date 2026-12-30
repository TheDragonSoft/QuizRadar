import '../core/models/models.dart';

class SyncState {
  const SyncState({
    this.isSyncing = false,
    this.activeSyncSource,
    this.currentSyncSource,
    this.activeSyncSources = const {},
    this.queuedSources = const {},
    this.lastSyncSummary,
    this.syncErrors = const [],
    this.recentRuns = const [],
    this.moodleAuthExpired = false,
    this.gmailAuthExpired = false,
  });

  final bool isSyncing;
  final String? activeSyncSource;
  final String? currentSyncSource;
  final Set<String> activeSyncSources;
  final Set<String> queuedSources;
  final String? lastSyncSummary;
  final List<String> syncErrors;
  final List<SyncRun> recentRuns;
  final bool moodleAuthExpired;
  final bool gmailAuthExpired;

  bool isSourceSyncing(String source) =>
      isSyncing && (activeSyncSources.contains(source) || currentSyncSource == source);

  bool isSourceQueued(String source) => queuedSources.contains(source);

  SyncRun? latestRunFor(String source) {
    for (final r in recentRuns) {
      if (r.source == source) return r;
    }
    return null;
  }

  SyncState copyWith({
    bool? isSyncing,
    String? activeSyncSource,
    bool clearActiveSource = false,
    String? currentSyncSource,
    bool clearCurrentSource = false,
    Set<String>? activeSyncSources,
    Set<String>? queuedSources,
    String? lastSyncSummary,
    List<String>? syncErrors,
    List<SyncRun>? recentRuns,
    bool? moodleAuthExpired,
    bool? gmailAuthExpired,
  }) => SyncState(
    isSyncing: isSyncing ?? this.isSyncing,
    activeSyncSource: clearActiveSource
        ? null
        : (activeSyncSource ?? this.activeSyncSource),
    currentSyncSource: clearCurrentSource
        ? null
        : (currentSyncSource ?? this.currentSyncSource),
    activeSyncSources: activeSyncSources ?? this.activeSyncSources,
    queuedSources: queuedSources ?? this.queuedSources,
    lastSyncSummary: lastSyncSummary ?? this.lastSyncSummary,
    syncErrors: syncErrors ?? this.syncErrors,
    recentRuns: recentRuns ?? this.recentRuns,
    moodleAuthExpired: moodleAuthExpired ?? this.moodleAuthExpired,
    gmailAuthExpired: gmailAuthExpired ?? this.gmailAuthExpired,
  );
}
