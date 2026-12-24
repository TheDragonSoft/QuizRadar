import '../models/models.dart';

/// A concrete class session on a specific calendar date after applying
/// `WeekParity` and `ScheduleException`s (`UC-03.1`, `UC-03.6`–`03.8`, `UC-04.1`).
class ResolvedClassSession {
  const ResolvedClassSession({
    required this.id,
    required this.courseId,
    required this.courseName,
    required this.colorHex,
    required this.dateIso,
    required this.startTime,
    required this.endTime,
    this.room,
    this.slotType,
    this.group,
    this.baseSlot,
    this.exception,
    this.isCancelled = false,
    this.isMoved = false,
    this.isExtra = false,
    this.provenanceLabel,
  });

  final String id;
  final String courseId;
  final String courseName;
  final String colorHex;
  final String dateIso;
  final String startTime;
  final String endTime;
  final String? room;
  final String? slotType;
  final String? group;
  final ScheduleSlot? baseSlot;
  final ScheduleException? exception;
  final bool isCancelled;
  final bool isMoved;
  final bool isExtra;
  final String? provenanceLabel;

  int get startMinutes => ScheduleResolver.toMinutes(startTime);
  int get endMinutes => ScheduleResolver.toMinutes(endTime);
}

class TodayClassesBriefing {
  const TodayClassesBriefing({
    required this.remainingCount,
    this.nextClass,
  });

  final int remainingCount;
  final ResolvedClassSession? nextClass;
}

/// Pure-Dart single source of truth resolving recurring `ScheduleSlot`s +
/// `WeekParity` + `ScheduleException`s for any date (Schedule grid, Radar
/// "Next class", and `DayEventsSheet`). Zero Flutter imports.
class ScheduleResolver {
  static List<ResolvedClassSession> resolveForDate({
    required DateTime date,
    required List<Course> courses,
    required List<ScheduleSlot> slots,
    required List<ScheduleException> exceptions,
    Semester? semester,
  }) {
    final dateIso = formatDateIso(date);
    final dayIdx = date.weekday % 7;
    final weekParity = semester != null
        ? semester.parityFor(date)
        : weekParityForSemesterDate(date);
    final courseById = {for (final c in courses) c.id: c};

    final exBySlotId = <String, ScheduleException>{};
    final extraSessions = <ScheduleException>[];
    for (final ex in exceptions) {
      if (ex.dateIso != dateIso) continue;
      if (ex.kind == ScheduleExceptionKind.extraSession) {
        extraSessions.add(ex);
      } else if (ex.slotId.isNotEmpty) {
        exBySlotId[ex.slotId] = ex;
      }
    }

    final resolved = <ResolvedClassSession>[];

    for (final slot in slots) {
      if (slot.dayIndex != dayIdx) continue;
      if (slot.weekParity != WeekParity.every && slot.weekParity != weekParity) {
        continue;
      }
      final course = courseById[slot.courseId];
      final ex = exBySlotId[slot.id];

      final isCancelled = ex?.kind == ScheduleExceptionKind.cancelled;
      final isMoved =
          ex?.kind == ScheduleExceptionKind.rescheduled ||
          ex?.kind == ScheduleExceptionKind.roomChanged;

      final effStart = (isMoved && ex?.newStartTime != null)
          ? ex!.newStartTime!
          : slot.startTime;
      final effEnd = (isMoved && ex?.newEndTime != null)
          ? ex!.newEndTime!
          : slot.endTime;
      final effRoom = (isMoved && ex?.newRoom != null) ? ex!.newRoom : slot.room;

      String? provenance;
      if (isCancelled) {
        provenance = (ex?.reason?.trim().isNotEmpty ?? false)
            ? 'Cancelled — ${ex!.reason!.trim()}'
            : 'Cancelled';
      } else if (isMoved) {
        final origParts = <String>[
          if (effStart != slot.startTime || effEnd != slot.endTime) slot.startTime,
          if (effRoom != slot.room && (slot.room?.isNotEmpty ?? false)) slot.room!,
        ];
        provenance = origParts.isNotEmpty
            ? 'Moved from ${origParts.join(' · ')}'
            : 'Updated for this date';
      }

      resolved.add(
        ResolvedClassSession(
          id: '${slot.id}@$dateIso',
          courseId: slot.courseId,
          courseName: course?.displayName ?? slot.courseId,
          colorHex: course?.colorHex ?? kDefaultCourseColorHex,
          dateIso: dateIso,
          startTime: effStart,
          endTime: effEnd,
          room: effRoom,
          slotType: slot.slotType,
          group: slot.group,
          baseSlot: slot,
          exception: ex,
          isCancelled: isCancelled,
          isMoved: isMoved,
          provenanceLabel: provenance,
        ),
      );
    }

    for (final ex in extraSessions) {
      final cid = ex.slotId.startsWith('extra:')
          ? ex.slotId.substring(6)
          : ex.slotId;
      final course = courseById[cid];
      resolved.add(
        ResolvedClassSession(
          id: ex.id,
          courseId: cid,
          courseName: course?.displayName ?? (cid.isNotEmpty ? cid : 'Extra session'),
          colorHex: course?.colorHex ?? kDefaultCourseColorHex,
          dateIso: dateIso,
          startTime: ex.newStartTime ?? '09:00',
          endTime: ex.newEndTime ?? '10:00',
          room: ex.newRoom,
          slotType: 'Extra session',
          exception: ex,
          isExtra: true,
          provenanceLabel: (ex.reason?.trim().isNotEmpty ?? false)
              ? ex.reason!.trim()
              : 'One-off session',
        ),
      );
    }

    resolved.sort((a, b) {
      final t = a.startMinutes.compareTo(b.startMinutes);
      if (t != 0) return t;
      return a.courseName.compareTo(b.courseName);
    });
    return resolved;
  }

  /// Computes today's remaining non-cancelled classes and the exact Next Class
  /// for the Radar briefing header (`UC-04.1`).
  static TodayClassesBriefing todayBriefing({
    required DateTime nowLocal,
    required List<Course> courses,
    required List<ScheduleSlot> slots,
    required List<ScheduleException> exceptions,
    Semester? semester,
  }) {
    final sessions = resolveForDate(
      date: nowLocal,
      courses: courses,
      slots: slots,
      exceptions: exceptions,
      semester: semester,
    );
    final nowMin = nowLocal.hour * 60 + nowLocal.minute;
    final remaining = sessions
        .where((s) => !s.isCancelled && s.endMinutes > nowMin)
        .toList();
    return TodayClassesBriefing(
      remainingCount: remaining.length,
      nextClass: remaining.isEmpty ? null : remaining.first,
    );
  }

  static int toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  static String formatDateIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
