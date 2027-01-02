import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectors/drive_sync/drive_backup.dart';
import '../connectors/drive_sync/drive_merge.dart';
import '../core/backup/backup_service.dart';
import '../core/db/app_store.dart';
import '../core/models/models.dart';
import '../core/util/async_mutex.dart';
import '../platform/quiet_hours_config.dart';
import '../platform/secure_store.dart';
import 'auth_notifier.dart';
import 'courses_notifier.dart';
import 'providers.dart';
import 'radar_notifier.dart';
import 'semester_notifier.dart';
import 'settings_notifier.dart';

/// Google Drive backup/merge and encrypted/plain local archive operations
/// delegated from `SyncNotifier` (`UC-11.2`, `UC-11.4`).
class SyncBackupOps {
  SyncBackupOps(this.ref);

  final Ref ref;
  final _drive = DriveAppDataSync();
  final _backup = const BackupService();

  AppStore get _db => ref.read(localStoreProvider);
  SecureSecretStore get _secrets => ref.read(secureStoreProvider);
  AsyncMutex get _mutex => ref.read(syncMutexProvider);

  Future<void> backupToDrive() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    await pushDriveBackup(token);
  }

  Future<bool> restoreFromDrive({required bool Function() isDisposed}) async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    return pullDriveBackup(token, isDisposed: isDisposed);
  }

  Future<void> pushDriveBackup(String googleAccessToken, {bool force = false}) async {
    final payload = await _backup.buildPayload(_db, secrets: _secrets);
    final cache = DriveSyncCache.decodeJson(await _db.getConfig(DriveSyncCache.configKey));
    final res = await _drive.pushV2(
      accessToken: googleAccessToken,
      payload: payload,
      cache: cache,
      force: force,
    );
    if (res.cache.isEmpty) {
      if (!cache.isEmpty) await _db.deleteConfig(DriveSyncCache.configKey);
    } else {
      await _db.setConfig(DriveSyncCache.configKey, res.cache.encodeJson());
    }
  }

  Future<bool> pullDriveBackup(
    String googleAccessToken, {
    required bool Function() isDisposed,
    bool force = false,
  }) async {
    final cache = DriveSyncCache.decodeJson(await _db.getConfig(DriveSyncCache.configKey));
    final res = await _drive.pullV2Cached(
      accessToken: googleAccessToken,
      cache: cache,
      force: force,
    );
    if (res.cache.isEmpty) {
      if (!cache.isEmpty) await _db.deleteConfig(DriveSyncCache.configKey);
    } else {
      await _db.setConfig(DriveSyncCache.configKey, res.cache.encodeJson());
    }
    if (res.unchanged) return true;
    final remote = res.payload;
    if (remote == null) return false;
    final local = await _backup.buildPayload(_db, secrets: _secrets);
    final plan = DriveBackupMerger.analyze(local: local, remote: remote);
    await applyBackupRestore(
      plan.mergedPayload,
      mode: RestoreMode.merge,
      isDisposed: isDisposed,
    );
    return true;
  }

  Future<DriveMergePlan?> inspectDriveConflict() async {
    final token = await ref.read(authNotifierProvider.notifier).requireGoogleAccessToken();
    final cache = DriveSyncCache.decodeJson(await _db.getConfig(DriveSyncCache.configKey));
    final remote = await _drive.pullV2(accessToken: token, cache: cache, force: true);
    if (remote == null) return null;
    final local = await _backup.buildPayload(_db, secrets: _secrets);
    return DriveBackupMerger.analyze(local: local, remote: remote);
  }

  Future<String> exportPersonalJsonAsync() =>
      _backup.exportPlainJson(_db, secrets: _secrets);

  String exportPersonalJson() {
    final c = ref.read(coursesNotifierProvider).valueOrNull;
    final r = ref.read(radarNotifierProvider).valueOrNull;
    final s = ref.read(settingsNotifierProvider).valueOrNull;
    final payload = BackupPayloadV2(
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      semesters: ref.read(semesterNotifierProvider).valueOrNull?.semesters ?? const [],
      courses: c?.courses ?? const [],
      slots: c?.slots ?? const [],
      exceptions: c?.exceptions ?? const [],
      customEvents: r?.customEvents ?? const [],
      completedTopicKeys: (r?.completedTopics ?? const {}).toList(),
      themeMode: s?.themeMode ?? AppThemeMode.obsidianNight,
      quietHours: s?.quietHours ?? const QuietHoursConfig(),
    );
    final jsonText = DriveAppDataSync.encodePrettyJson(payload.toJson());
    PrivacyScrub.assertNoSecrets(jsonText);
    return jsonText;
  }

  Future<Uint8List> exportEncryptedBackup(String passphrase) =>
      _backup.exportEncrypted(_db, passphrase, secrets: _secrets);

  Future<({BackupPayloadV2 payload, RestorePreview preview})> inspectBackupBytes(
    Uint8List bytes, {
    String? passphrase,
  }) => _backup.inspectBytes(bytes, passphrase: passphrase);

  Future<void> importPersonalJson(
    String rawJson, {
    required bool Function() isDisposed,
  }) async {
    final inspected = await _backup.inspectBytes(Uint8List.fromList(utf8.encode(rawJson)));
    await applyBackupRestore(
      inspected.payload,
      mode: RestoreMode.merge,
      isDisposed: isDisposed,
    );
  }

  Future<void> applyBackupRestore(
    BackupPayloadV2 payload, {
    RestoreMode mode = RestoreMode.merge,
    required bool Function() isDisposed,
  }) async {
    await _mutex.runExclusive(
      () => _backup.applyRestore(_db, payload, mode: mode),
      bumpsEpoch: true,
    );
    if (isDisposed()) return;
    ref.invalidate(semesterNotifierProvider);
    ref.invalidate(settingsNotifierProvider);
    await ref.read(coursesNotifierProvider.notifier).reload();
    await ref.read(radarNotifierProvider.notifier).reload();
  }
}
