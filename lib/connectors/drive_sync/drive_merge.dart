import '../../core/backup/encrypted_archive.dart';
import '../../core/models/models.dart';

enum DriveMergeResolution { smartMerge, keepLocal, restoreRemote }

class DriveEntityConflict {
  const DriveEntityConflict({
    required this.entityType,
    required this.entityId,
    required this.label,
    required this.localSummary,
    required this.remoteSummary,
  });

  final String entityType;
  final String entityId;
  final String label;
  final String localSummary;
  final String remoteSummary;
}

class DriveMergePlan {
  const DriveMergePlan({
    required this.mergedPayload,
    required this.remotePayload,
    required this.conflicts,
    required this.localUpdatedAtIso,
    required this.remoteUpdatedAtIso,
    required this.localCourseCount,
    required this.remoteCourseCount,
    required this.localSlotCount,
    required this.remoteSlotCount,
  });

  final BackupPayloadV2 mergedPayload;
  final BackupPayloadV2 remotePayload;
  final List<DriveEntityConflict> conflicts;
  final String localUpdatedAtIso;
  final String remoteUpdatedAtIso;
  final int localCourseCount;
  final int remoteCourseCount;
  final int localSlotCount;
  final int remoteSlotCount;

  bool get hasConflicts => conflicts.isNotEmpty;
}

/// Deterministic per-entity cross-device backup merger (`UC-11.2`).
/// Non-conflicting additions across devices merge automatically; true same-entity
/// divergences are surfaced cleanly for user choice.
class DriveBackupMerger {
  static DriveMergePlan analyze({
    required BackupPayloadV2 local,
    required BackupPayloadV2 remote,
  }) {
    final localNewer = local.updatedAtIso.compareTo(remote.updatedAtIso) >= 0;
    final conflicts = <DriveEntityConflict>[];

    // 1. Semesters: union by ID
    final semMap = <String, Semester>{for (final s in remote.semesters) s.id: s};
    for (final s in local.semesters) {
      final r = semMap[s.id];
      if (r == null || localNewer) semMap[s.id] = s;
    }

    // 2. Courses: union by ID, detect name/section divergence
    final courseMap = <String, Course>{for (final c in remote.courses) c.id: c};
    for (final lc in local.courses) {
      final rc = courseMap[lc.id];
      if (rc == null) {
        courseMap[lc.id] = lc;
      } else if (rc.displayName != lc.displayName || rc.studentSection != lc.studentSection) {
        conflicts.add(DriveEntityConflict(
          entityType: 'course',
          entityId: lc.id,
          label: lc.displayName,
          localSummary: '${lc.displayName}${lc.studentSection != null ? ' (${lc.studentSection})' : ''}',
          remoteSummary: '${rc.displayName}${rc.studentSection != null ? ' (${rc.studentSection})' : ''}',
        ));
        courseMap[lc.id] = localNewer ? lc : rc;
      } else {
        courseMap[lc.id] = localNewer ? lc : rc;
      }
    }

    // 3. Slots: union by ID, detect time/room divergence
    final slotMap = <String, ScheduleSlot>{for (final s in remote.slots) s.id: s};
    for (final ls in local.slots) {
      final rs = slotMap[ls.id];
      if (rs == null) {
        slotMap[ls.id] = ls;
      } else if (rs.dedupeSignature != ls.dedupeSignature) {
        conflicts.add(DriveEntityConflict(
          entityType: 'slot',
          entityId: ls.id,
          label: courseMap[ls.courseId]?.displayName ?? ls.courseId,
          localSummary: '${ls.startTime}–${ls.endTime} ${ls.room ?? '—'}',
          remoteSummary: '${rs.startTime}–${rs.endTime} ${rs.room ?? '—'}',
        ));
        slotMap[ls.id] = localNewer ? ls : rs;
      }
    }

    // 4. Overrides: per-entity updatedAtIso newest-wins
    final ovMap = <String, AssessmentOverride>{for (final o in remote.overrides) o.assessmentId: o};
    for (final lo in local.overrides) {
      final ro = ovMap[lo.assessmentId];
      if (ro == null) {
        ovMap[lo.assessmentId] = lo;
      } else if (ro.userNotes != lo.userNotes ||
          !_mapsEqual(ro.overriddenFields, lo.overriddenFields)) {
        conflicts.add(DriveEntityConflict(
          entityType: 'override',
          entityId: lo.assessmentId,
          label: 'Assessment edit (${lo.assessmentId})',
          localSummary: 'Updated ${lo.updatedAtIso}',
          remoteSummary: 'Updated ${ro.updatedAtIso}',
        ));
        ovMap[lo.assessmentId] = lo.updatedAtIso.compareTo(ro.updatedAtIso) >= 0 ? lo : ro;
      }
    }

    // 5. Assessments, exceptions, checklist items, custom events, completed keys: union
    final assessMap = <String, Assessment>{for (final a in remote.assessments) a.id: a};
    for (final a in local.assessments) {
      final r = assessMap[a.id];
      if (r == null || (a.updatedAtIso ?? local.updatedAtIso).compareTo(r.updatedAtIso ?? remote.updatedAtIso) >= 0) {
        assessMap[a.id] = a;
      }
    }

    final exMap = <String, ScheduleException>{for (final e in remote.exceptions) e.id: e};
    for (final e in local.exceptions) {
      if (!exMap.containsKey(e.id) || localNewer) exMap[e.id] = e;
    }

    final checkMap = <String, ChecklistItem>{for (final i in remote.checklistItems) i.id: i};
    for (final i in local.checklistItems) {
      final r = checkMap[i.id];
      checkMap[i.id] = r == null ? i : i.copyWith(isDone: i.isDone || r.isDone);
    }

    final evMap = <String, CustomCalendarEvent>{for (final e in remote.customEvents) e.id: e};
    for (final e in local.customEvents) {
      if (!evMap.containsKey(e.id) || localNewer) evMap[e.id] = e;
    }

    final topics = {...remote.completedTopicKeys, ...local.completedTopicKeys}.toList()..sort();

    final merged = BackupPayloadV2(
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      semesters: semMap.values.toList(),
      courses: courseMap.values.toList(),
      slots: slotMap.values.toList(),
      exceptions: exMap.values.toList(),
      assessments: assessMap.values.toList(),
      overrides: ovMap.values.toList(),
      checklistItems: checkMap.values.toList(),
      customEvents: evMap.values.toList(),
      completedTopicKeys: topics,
      themeMode: localNewer ? local.themeMode : remote.themeMode,
      quietHours: localNewer ? local.quietHours : remote.quietHours,
    );

    return DriveMergePlan(
      mergedPayload: merged,
      remotePayload: remote,
      conflicts: conflicts,
      localUpdatedAtIso: local.updatedAtIso,
      remoteUpdatedAtIso: remote.updatedAtIso,
      localCourseCount: local.courses.length,
      remoteCourseCount: remote.courses.length,
      localSlotCount: local.slots.length,
      remoteSlotCount: remote.slots.length,
    );
  }

  static bool _mapsEqual(Map<String, dynamic> a, Map<String, dynamic> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
    }
    return true;
  }
}
