import 'package:dio/dio.dart';

import '../../core/models/models.dart';
import '../connector.dart';
import 'moodle_errors.dart';
import 'moodle_mappers.dart';
import 'moodle_sync_cache.dart';
import 'moodle_sync_tasks.dart';

/// Batched `mod_assign_get_assignments` discovery for healthy courses with
/// automatic per-course isolation fallback on server error/timeout (`UC-05.4`).
class MoodleAssignmentDiscovery {
  static void collectCourses({
    required Map<String, dynamic> rawAssign,
    required Set<int> allowedCids,
    required Map<int, Course> byMoodleId,
    required Map<int, int> idxByCid,
    required String cleanBase,
    required String nowIso,
    required List<List<Assessment>> assignsByCourse,
    required Map<int, AssignmentCacheEntry> assignWatermarks,
  }) {
    for (final cObj in (rawAssign['courses'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()) {
      final respCid = (cObj['id'] as num?)?.toInt();
      if (respCid == null || !allowedCids.contains(respCid)) continue;
      final course = byMoodleId[respCid];
      final idx = idxByCid[respCid];
      if (course == null || idx == null) continue;
      final list = <Assessment>[];
      for (final a in (cObj['assignments'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final m = MoodleMappers.mapAssignment(
          raw: a, course: course, cleanBase: cleanBase, nowIso: nowIso,
        );
        if (m != null) {
          list.add(m);
          if (m.moodleAssignId != null) {
            assignWatermarks[m.moodleAssignId!] = AssignmentCacheEntry(
              timeModified: (a['timemodified'] as num?)?.toInt() ?? 0,
              dueEpoch: (a['duedate'] as num?)?.toInt() ?? 0,
              cutoffEpoch: (a['cutoffdate'] as num?)?.toInt() ?? 0,
            );
          }
        }
      }
      assignsByCourse[idx] = list;
    }
  }

  /// Fetches assignments for a single course with 1 bounded transient retry.
  static Future<MoodleException?> fetchSingleCourse({
    required MoodleWsCaller callWs,
    required String cleanBase,
    required String token,
    required int cid,
    required Map<int, Course> byMoodleId,
    required Map<int, int> idxByCid,
    required String nowIso,
    required List<List<Assessment>> assignsByCourse,
    required Map<int, AssignmentCacheEntry> assignWatermarks,
    required List<String> errors,
    required List<String> notes,
    CancelToken? cancelToken,
  }) async {
    final course = byMoodleId[cid]!;
    try {
      final rawAssign = await MoodleSyncTasks.callReadOnlyWithRetry(
        callWs: callWs, baseUrl: cleanBase, token: token,
        function: 'mod_assign_get_assignments',
        params: {'courseids[0]': cid},
        cancelToken: cancelToken,
      );
      if (rawAssign is Map<String, dynamic>) {
        collectCourses(
          rawAssign: rawAssign, allowedCids: {cid}, byMoodleId: byMoodleId,
          idxByCid: idxByCid, cleanBase: cleanBase, nowIso: nowIso,
          assignsByCourse: assignsByCourse, assignWatermarks: assignWatermarks,
        );
      }
    } on MoodleException catch (e) {
      if (e.isAuthExpired) return e;
      if (e.isModuleDisabled) { MoodleSyncTasks.addUnique(notes, e.message); }
      else if (e.isServerError) {
        MoodleSyncTasks.addUnique(notes, 'Moodle returned a server error for ${course.displayName} assignments.');
      } else {
        MoodleSyncTasks.addUnique(errors, e.message);
      }
    } catch (e) {
      if (!MoodleSyncTasks.isCancelled(e, cancelToken)) {
        MoodleSyncTasks.addUnique(errors, 'Could not sync assignments for ${course.displayName}. Try syncing again.');
      }
    }
    return null;
  }

  /// Attempts one batched `mod_assign_get_assignments` RPC for [healthyCids].
  /// Returns `needsFallback: true` ONLY on server errors, retryable transients,
  /// or invalid format — never fanning out on offline, captive portal, or 429.
  static Future<({bool needsFallback, MoodleException? authEx})> tryBatch({
    required MoodleWsCaller callWs,
    required String cleanBase,
    required String token,
    required List<int> healthyCids,
    required Map<int, Course> byMoodleId,
    required Map<int, int> idxByCid,
    required String nowIso,
    required List<List<Assessment>> assignsByCourse,
    required Map<int, AssignmentCacheEntry> assignWatermarks,
    required List<String> errors,
    required List<String> notes,
    CancelToken? cancelToken,
  }) async {
    final batchParams = {
      for (var i = 0; i < healthyCids.length; i++) 'courseids[$i]': healthyCids[i],
    };
    try {
      final rawAssign = await callWs(
        baseUrl: cleanBase, token: token,
        function: 'mod_assign_get_assignments',
        params: batchParams,
        cancelToken: cancelToken,
      );
      if (rawAssign is Map<String, dynamic>) {
        collectCourses(
          rawAssign: rawAssign, allowedCids: healthyCids.toSet(),
          byMoodleId: byMoodleId, idxByCid: idxByCid, cleanBase: cleanBase,
          nowIso: nowIso, assignsByCourse: assignsByCourse,
          assignWatermarks: assignWatermarks,
        );
      }
      return (needsFallback: false, authEx: null);
    } on MoodleException catch (e) {
      if (e.isAuthExpired) return (needsFallback: false, authEx: e);
      if (e.isModuleDisabled) {
        MoodleSyncTasks.addUnique(notes, e.message);
        return (needsFallback: false, authEx: null);
      }
      if (e.isServerError || e.isRetryableTransient || e.kind == ConnectorErrorKind.invalidFormat) {
        return (needsFallback: true, authEx: null);
      }
      MoodleSyncTasks.addUnique(errors, e.message);
      return (needsFallback: false, authEx: null);
    } catch (e) {
      if (MoodleSyncTasks.isCancelled(e, cancelToken)) {
        return (needsFallback: false, authEx: null);
      }
      return (needsFallback: true, authEx: null);
    }
  }
}
