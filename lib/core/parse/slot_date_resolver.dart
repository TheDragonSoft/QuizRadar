import '../models/models.dart';
import 'section_filter.dart';

/// Timetable slot-picking and calendar formatting helpers for `DateTimeExtractor`.
class SlotDateResolver {
  static String? preferredSlotKind(String text) {
    final l = text.toLowerCase();
    if (l.contains('tutorial') || l.contains('سكشن')) return 'tutorial';
    if (l.contains('lab') || l.contains('معمل')) return 'lab';
    if (l.contains('lecture') || l.contains('محاضره')) return 'lecture';
    return null;
  }

  static ({ScheduleSlot? slot, bool ambiguous}) pickSlotOnDay(
    List<ScheduleSlot> slots, {
    required int dow,
    required DateTime date,
    required String? preferredKind,
    required String? studentSection,
    required String? weekAAnchorIso,
  }) {
    final parity = weekParityForSemesterDate(date, weekAAnchorIso: weekAAnchorIso);
    var pool = slots
        .where((s) => s.dayIndex == dow && (s.weekParity == WeekParity.every || s.weekParity == parity))
        .toList();
    if (pool.isEmpty) return (slot: null, ambiguous: false);
    pool = _filterByKindAndSection(pool, preferredKind, studentSection);
    if (pool.length == 1) return (slot: pool.first, ambiguous: false);
    final distinct = {for (final s in pool) '${s.startTime}|${s.endTime}|${s.room ?? ''}'};
    if (distinct.length > 1) return (slot: null, ambiguous: true);
    return (slot: pool.first, ambiguous: false);
  }

  static ({ScheduleSlot? slot, DateTime? date, bool ambiguous}) pickRelativeWeekSlot(
    List<ScheduleSlot> slots, {
    required DateTime sentDate,
    required int weekOffset,
    required String? preferredKind,
    required String? studentSection,
    required String? weekAAnchorIso,
  }) {
    final narrowed = _filterByKindAndSection(slots, preferredKind, studentSection);
    final candidates = <(ScheduleSlot, DateTime)>[];
    for (final s in narrowed) {
      final dt = resolveRelativeSlotDate(
        sentDate: sentDate,
        weekOffset: weekOffset,
        targetDayIndex: s.dayIndex,
      );
      final parity = weekParityForSemesterDate(dt, weekAAnchorIso: weekAAnchorIso);
      if (s.weekParity == WeekParity.every || s.weekParity == parity) {
        candidates.add((s, dt));
      }
    }
    if (candidates.isEmpty) return (slot: null, date: null, ambiguous: false);
    final first = candidates.first;
    final sameDayMatches = candidates.where((c) => c.$1.dayIndex == first.$1.dayIndex).toList();
    if (sameDayMatches.length > 1) {
      final distinct = {for (final c in sameDayMatches) '${c.$1.startTime}|${c.$1.endTime}|${c.$1.room ?? ''}'};
      if (distinct.length > 1) return (slot: null, date: first.$2, ambiguous: true);
    }
    return (slot: first.$1, date: first.$2, ambiguous: false);
  }

  static List<ScheduleSlot> _filterByKindAndSection(
    List<ScheduleSlot> slots,
    String? preferredKind,
    String? studentSection,
  ) {
    var pool = slots;
    if (preferredKind != null) {
      final byKind = pool.where((s) => (s.slotType ?? '').toLowerCase() == preferredKind).toList();
      if (byKind.isNotEmpty) pool = byKind;
    }
    if (studentSection != null && studentSection.trim().isNotEmpty) {
      final target = SectionFilter.normalizeSectionToken(studentSection);
      final bySec = pool
          .where((s) => s.group != null && SectionFilter.normalizeSectionToken(s.group!) == target)
          .toList();
      if (bySec.isNotEmpty) pool = bySec;
    }
    return pool;
  }

  static DateTime resolveRelativeSlotDate({
    required DateTime sentDate,
    required int weekOffset,
    required int targetDayIndex,
  }) {
    final base = DateTime.utc(sentDate.year, sentDate.month, sentDate.day);
    final sentDow = sunZero(base.weekday);
    var daysForward = (targetDayIndex - sentDow + 7) % 7;
    if (weekOffset == 0 && daysForward == 0) daysForward = 7;
    if (weekOffset > 0) {
      daysForward = sentDow == 6
          ? (targetDayIndex + 1) + (7 * weekOffset)
          : daysForward + (7 * weekOffset);
    }
    return base.add(Duration(days: daysForward));
  }

  static DateTime? validUtc(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final dt = DateTime.utc(y, m, d);
    return (dt.year == y && dt.month == m && dt.day == d) ? dt : null;
  }

  static int sunZero(int dartWeekday) =>
      dartWeekday == DateTime.sunday ? 0 : dartWeekday;

  static String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String shortDay(int sunZero) =>
      const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][sunZero % 7];

  static String dayName(int sunZero) =>
      const ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'][sunZero % 7];

  static String humanDate(DateTime d) {
    const mos = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${mos[d.month - 1]} ${d.year}';
  }
}
