import '../models/models.dart';
import '../util/iso_date_fast.dart';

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
    int? startMinutes,
    int? endMinutes,
  }) : _startMinutes = startMinutes,
       _endMinutes = endMinutes;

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
  final int? _startMinutes;
  final int? _endMinutes;

  int get startMinutes => _startMinutes ?? ScheduleResolver.toMinutes(startTime);
  int get endMinutes => _endMinutes ?? ScheduleResolver.toMinutes(endTime);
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
    final courseById = <String, Course>{for (final c in courses) c.id: c};

    Map<String, ScheduleException>? exBySlotId;
    List<ScheduleException>? extraSessions;
    for (final ex in exceptions) {
      if (ex.dateIso != dateIso) continue;
      if (ex.kind == ScheduleExceptionKind.extraSession) {
        (extraSessions ??= <ScheduleException>[]).add(ex);
      } else if (ex.slotId.isNotEmpty) {
        (exBySlotId ??= <String, ScheduleException>{})[ex.slotId] = ex;
      }
    }

    return _resolveIndexedDay(
      dateIso: dateIso,
      dayIdx: dayIdx,
      weekParity: weekParity,
      courseById: courseById,
      daySlots: slots,
      filterByDay: true,
      exBySlotId: exBySlotId,
      extraSessions: extraSessions,
    );
  }

  /// Batch-resolves multiple calendar dates in one pass, indexing courses,
  /// weekday slots, exceptions, and Week A anchor once across all [dates].
  static Map<String, List<ResolvedClassSession>> resolveForDates({
    required List<DateTime> dates,
    required List<Course> courses,
    required List<ScheduleSlot> slots,
    required List<ScheduleException> exceptions,
    Semester? semester,
  }) {
    if (dates.isEmpty) return const {};
    final courseById = <String, Course>{for (final c in courses) c.id: c};
    final slotsByDay = List<List<ScheduleSlot>>.generate(7, (_) => []);
    for (final s in slots) {
      if (s.dayIndex >= 0 && s.dayIndex < 7) slotsByDay[s.dayIndex].add(s);
    }
    final exByDate = <String, Map<String, ScheduleException>>{};
    final extraByDate = <String, List<ScheduleException>>{};
    for (final ex in exceptions) {
      if (ex.kind == ScheduleExceptionKind.extraSession) {
        (extraByDate[ex.dateIso] ??= []).add(ex);
      } else if (ex.slotId.isNotEmpty) {
        (exByDate[ex.dateIso] ??= {})[ex.slotId] = ex;
      }
    }
    final anchorMonday = parseWeekAAnchorMonday(semester?.weekAAnchorIso);
    final result = <String, List<ResolvedClassSession>>{};
    for (final date in dates) {
      final dateIso = formatDateIso(date);
      final dayIdx = date.weekday % 7;
      final epochDay = daysFromCivil(date.year, date.month, date.day);
      final parity = weekParityForEpochDay(epochDay, anchorMondayDay: anchorMonday);
      result[dateIso] = _resolveIndexedDay(
        dateIso: dateIso,
        dayIdx: dayIdx,
        weekParity: parity,
        courseById: courseById,
        daySlots: slotsByDay[dayIdx],
        filterByDay: false,
        exBySlotId: exByDate[dateIso],
        extraSessions: extraByDate[dateIso],
      );
    }
    return result;
  }

  static List<ResolvedClassSession> _resolveIndexedDay({
    required String dateIso,
    required int dayIdx,
    required WeekParity weekParity,
    required Map<String, Course> courseById,
    required List<ScheduleSlot> daySlots,
    required bool filterByDay,
    required Map<String, ScheduleException>? exBySlotId,
    required List<ScheduleException>? extraSessions,
  }) {
    final resolved = <ResolvedClassSession>[];

    for (final slot in daySlots) {
      if (filterByDay && slot.dayIndex != dayIdx) continue;
      if (slot.weekParity != WeekParity.every && slot.weekParity != weekParity) {
        continue;
      }
      final course = courseById[slot.courseId];
      final ex = exBySlotId?[slot.id];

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
          startMinutes: toMinutes(effStart),
          endMinutes: toMinutes(effEnd),
        ),
      );
    }

    if (extraSessions != null) {
      for (final ex in extraSessions) {
        final cid = ex.slotId.startsWith('extra:')
            ? ex.slotId.substring(6)
            : ex.slotId;
        final course = courseById[cid];
        final st = ex.newStartTime ?? '09:00';
        final et = ex.newEndTime ?? '10:00';
        resolved.add(
          ResolvedClassSession(
            id: ex.id,
            courseId: cid,
            courseName: course?.displayName ?? (cid.isNotEmpty ? cid : 'Extra session'),
            colorHex: course?.colorHex ?? kDefaultCourseColorHex,
            dateIso: dateIso,
            startTime: st,
            endTime: et,
            room: ex.newRoom,
            slotType: 'Extra session',
            exception: ex,
            isExtra: true,
            provenanceLabel: (ex.reason?.trim().isNotEmpty ?? false)
                ? ex.reason!.trim()
                : 'One-off session',
            startMinutes: toMinutes(st),
            endMinutes: toMinutes(et),
          ),
        );
      }
    }

    if (resolved.length > 1) {
      resolved.sort((a, b) {
        final t = a.startMinutes.compareTo(b.startMinutes);
        if (t != 0) return t;
        return a.courseName.compareTo(b.courseName);
      });
    }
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
    final fast = parseClockMinutesStrict(hhmm);
    if (fast != null) return fast;
    final colon = hhmm.indexOf(':');
    if (colon <= 0 || hhmm.indexOf(':', colon + 1) != -1) return 0;
    final h = int.tryParse(hhmm.substring(0, colon)) ?? 0;
    final m = int.tryParse(hhmm.substring(colon + 1)) ?? 0;
    return h * 60 + m;
  }

  static String formatDateIso(DateTime d) =>
      formatIsoDateYmd(d.year, d.month, d.day);
}
