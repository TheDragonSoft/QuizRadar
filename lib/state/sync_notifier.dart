import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/drive_sync/drive_merge.dart';
import '../core/backup/backup_service.dart';
import '../core/db/app_store.dart';
import 'providers.dart';
import 'sync_backup_ops.dart';
import 'sync_health_policy.dart';
import 'sync_state.dart';
import 'sync_wave_executor.dart';

export 'sync_state.dart';

final syncNotifierProvider = AsyncNotifierProvider<SyncNotifier, SyncState>(SyncNotifier.new);

class SyncNotifier extends AsyncNotifier<SyncState> {
  static const List<String> _sourceOrder = ['moodle', 'gmail', 'ics'];

  bool _disposed = false;
  bool _syncInFlight = false;
  bool _pendingAll = false;
  bool _pendingManual = false;
  final Set<String> _pendingSources = <String>{};
  Completer<void>? _activeWaveCompleter;
  Completer<void>? _nextWaveCompleter;
  final Map<String, CancelToken> _activeCancelTokens = <String, CancelToken>{};
  late SyncBackupOps _backupOps;
  late SyncWaveExecutor _waveExecutor;

  AppStore get _db => ref.read(localStoreProvider);

  @override
  Future<SyncState> build() async {
    _disposed = false;
    _backupOps = SyncBackupOps(ref);
    _waveExecutor = SyncWaveExecutor(
      ref: ref,
      isDisposed: () => _disposed,
      readState: () => state.valueOrNull ?? const SyncState(),
      emitState: (next) {
        if (!_disposed) state = AsyncData(next);
      },
      onSourceCancelToken: (source, tok) {
        if (tok == null) {
          _activeCancelTokens.remove(source);
        } else {
          _activeCancelTokens[source] = tok;
        }
      },
      queuedForWave: _queuedSet,
      hasMorePending: () => _pendingAll || _pendingSources.isNotEmpty,
      clearPendingOnOffline: () {
        _pendingAll = false;
        _pendingSources.clear();
      },
    );
    ref.onDispose(() {
      _disposed = true;
      for (final tok in _activeCancelTokens.values.toList()) {
        tok.cancel('disposed');
      }
      _activeCancelTokens.clear();
      _completeIfOpen(_activeWaveCompleter);
      _completeIfOpen(_nextWaveCompleter);
    });
    final health = SyncHealthPolicy(_db);
    final (recentRuns, moodleExp, gmailExp) = await (
      _db.loadSyncRuns(limit: 50),
      health.isAuthExpired('moodle'),
      health.isAuthExpired('gmail'),
    ).wait;
    return SyncState(
      recentRuns: recentRuns,
      moodleAuthExpired: moodleExp,
      gmailAuthExpired: gmailExp,
    );
  }

  Future<void> clearAuthExpired(String source) async {
    await SyncHealthPolicy(_db).clearAuthExpired(source);
    if (_disposed) return;
    final cur = state.valueOrNull ?? const SyncState();
    state = AsyncData(cur.copyWith(
      moodleAuthExpired: source == 'moodle' ? false : cur.moodleAuthExpired,
      gmailAuthExpired: source == 'gmail' ? false : cur.gmailAuthExpired,
    ));
  }

  /// Cancels any active or queued sync for [source] (e.g., when disconnecting
  /// a connector mid-wave so stale HTTP traffic stops immediately while sibling
  /// parallel sources continue cleanly).
  void cancelActiveSource(String source) {
    _pendingSources.remove(source);
    _activeCancelTokens.remove(source)?.cancel('disconnected:$source');
    final cur = state.valueOrNull;
    if (!_disposed && cur != null && (cur.queuedSources.contains(source) || cur.activeSyncSources.contains(source))) {
      final nextQueued = Set<String>.from(cur.queuedSources)..remove(source);
      final nextActive = Set<String>.from(cur.activeSyncSources)..remove(source);
      state = AsyncData(cur.copyWith(
        queuedSources: nextQueued,
        activeSyncSources: nextActive,
        currentSyncSource: nextActive.length == 1 ? nextActive.first : null,
        clearCurrentSource: nextActive.length != 1,
      ));
    }
  }

  /// Runs or enqueues a single-source sync (`'moodle'`, `'gmail'`, or `'ics'`)
  /// under the single-flight coalescing lock (`UC-10.1`, `UC-10.2`).
  Future<void> syncSingleSource(String source) =>
      _runSync(manual: true, onlySource: source);

  Future<void> syncAllSources({bool manual = true}) =>
      _runSync(manual: manual, onlySource: null);

  Future<void> _runSync({required bool manual, String? onlySource}) {
    if (_syncInFlight) {
      if (onlySource == null && !manual) {
        return _activeWaveCompleter?.future ?? Future.value();
      }
      if (onlySource == null) {
        _pendingAll = true;
      } else {
        _pendingSources.add(onlySource);
      }
      _pendingManual = _pendingManual || manual;
      _publishQueuedSources();
      _nextWaveCompleter ??= Completer<void>();
      return _nextWaveCompleter!.future;
    }

    _syncInFlight = true;
    final initialWave = Completer<void>();
    _activeWaveCompleter = initialWave;
    unawaited(_drainLoop(initialManual: manual, initialOnlySource: onlySource));
    return initialWave.future;
  }

  Future<void> _drainLoop({
    required bool initialManual,
    required String? initialOnlySource,
  }) async {
    var waveManual = initialManual;
    var waveAll = initialOnlySource == null;
    var waveSources = initialOnlySource == null
        ? List<String>.from(_sourceOrder)
        : <String>[initialOnlySource];

    try {
      while (!_disposed) {
        await _waveExecutor.executeWave(
          manual: waveManual,
          isAll: waveAll,
          sources: waveSources,
        );
        _completeIfOpen(_activeWaveCompleter);
        if (_disposed || (!_pendingAll && _pendingSources.isEmpty)) break;

        waveAll = _pendingAll;
        waveManual = _pendingManual;
        waveSources = _pendingAll
            ? List<String>.from(_sourceOrder)
            : [for (final s in _sourceOrder) if (_pendingSources.contains(s)) s];
        _pendingAll = false;
        _pendingManual = false;
        _pendingSources.clear();
        _activeWaveCompleter = _nextWaveCompleter ?? Completer<void>();
        _nextWaveCompleter = null;
      }
    } finally {
      _pendingAll = false;
      _pendingManual = false;
      _pendingSources.clear();
      _syncInFlight = false;
      _activeCancelTokens.clear();
      _completeIfOpen(_activeWaveCompleter);
      _completeIfOpen(_nextWaveCompleter);
      _activeWaveCompleter = null;
      _nextWaveCompleter = null;
      final cur = state.valueOrNull;
      if (!_disposed && cur != null && (cur.isSyncing || cur.queuedSources.isNotEmpty || cur.activeSyncSources.isNotEmpty)) {
        state = AsyncData(cur.copyWith(
          isSyncing: false, clearActiveSource: true, clearCurrentSource: true,
          activeSyncSources: const {}, queuedSources: const {},
        ));
      }
    }
  }

  Set<String> _queuedSet({Set<String> excludeSources = const {}}) {
    final set = <String>{..._pendingSources};
    if (_pendingAll) set.addAll(_sourceOrder);
    set.removeAll(excludeSources);
    return set;
  }

  void _publishQueuedSources() {
    if (_disposed) return;
    final cur = state.valueOrNull;
    if (cur == null) return;
    final next = <String>{...cur.queuedSources, ..._pendingSources};
    if (_pendingAll) next.addAll(_sourceOrder);
    next.removeAll(cur.activeSyncSources);
    next.remove(cur.currentSyncSource);
    state = AsyncData(cur.copyWith(queuedSources: next));
  }

  static void _completeIfOpen(Completer<void>? c) {
    if (c != null && !c.isCompleted) c.complete();
  }

  Future<void> backupToDrive() => _backupOps.backupToDrive();
  Future<bool> restoreFromDrive() => _backupOps.restoreFromDrive(isDisposed: () => _disposed);
  Future<void> pushDriveBackup(String token) => _backupOps.pushDriveBackup(token);
  Future<bool> pullDriveBackup(String token) => _backupOps.pullDriveBackup(token, isDisposed: () => _disposed);
  Future<DriveMergePlan?> inspectDriveConflict() => _backupOps.inspectDriveConflict();
  Future<String> exportPersonalJsonAsync() => _backupOps.exportPersonalJsonAsync();
  String exportPersonalJson() => _backupOps.exportPersonalJson();
  Future<Uint8List> exportEncryptedBackup(String passphrase) => _backupOps.exportEncryptedBackup(passphrase);
  Future<({BackupPayloadV2 payload, RestorePreview preview})> inspectBackupBytes(Uint8List bytes, {String? passphrase}) =>
      _backupOps.inspectBackupBytes(bytes, passphrase: passphrase);
  Future<void> importPersonalJson(String rawJson) => _backupOps.importPersonalJson(rawJson, isDisposed: () => _disposed);
  Future<void> applyBackupRestore(BackupPayloadV2 payload, {RestoreMode mode = RestoreMode.merge}) =>
      _backupOps.applyBackupRestore(payload, mode: mode, isDisposed: () => _disposed);
}
