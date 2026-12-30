import '../models/models.dart';
import 'parse_models.dart';
import 'slot_date_resolver.dart';

class DateTimeResolution {
  const DateTimeResolution({
    this.dateIso,
    this.startTime,
    this.endTime,
    this.room,
    this.group,
    this.matchedSlot,
    required this.provenanceNote,
    this.warnings = const [],
  });

  final String? dateIso;
  final String? startTime;
  final String? endTime;
  final String? room;
  final String? group;
  final ScheduleSlot? matchedSlot;
  final String provenanceNote;
  final List<String> warnings;
}

/// Extracts explicit and relative dates/times/rooms against `ScheduleSlot`s,
/// `studentSection`, and `weekAAnchorIso` while strictly upholding `INV-01` & `INV-02`.
class DateTimeExtractor {
  const DateTimeExtractor();

  static final _months = <String, int>{
    'jan': 1, 'january': 1, 'يناير': 1, 'feb': 2, 'february': 2, 'فبراير': 2,
    'mar': 3, 'march': 3, 'مارس': 3, 'apr': 4, 'april': 4, 'ابريل': 4,
    'may': 5, 'مايو': 5, 'jun': 6, 'june': 6, 'يونيو': 6,
    'jul': 7, 'july': 7, 'يوليو': 7, 'aug': 8, 'august': 8, 'اغسطس': 8,
    'sep': 9, 'sept': 9, 'september': 9, 'سبتمبر': 9,
    'oct': 10, 'october': 10, 'اكتوبر': 10, 'nov': 11, 'november': 11, 'نوفمبر': 11,
    'dec': 12, 'december': 12, 'ديسمبر': 12,
  };

  static const _weekdays = <String, int>{
    'sunday': 0, 'sun': 0, 'الاحد': 0, 'احد': 0,
    'monday': 1, 'mon': 1, 'الاثنين': 1, 'اثنين': 1,
    'tuesday': 2, 'tue': 2, 'tues': 2, 'الثلاثاء': 2, 'ثلاثاء': 2,
    'wednesday': 3, 'wed': 3, 'الاربعاء': 3, 'اربعاء': 3,
    'thursday': 4, 'thu': 4, 'thur': 4, 'thurs': 4, 'الخميس': 4, 'خميس': 4,
    'friday': 5, 'fri': 5, 'الجمعه': 5, 'جمعه': 5,
    'saturday': 6, 'sat': 6, 'السبت': 6, 'سبت': 6,
  };

  static final _tomorrowRe = RegExp(r'\btomorrow\b|(?:بكره|غدا)', caseSensitive: false);
  static final _dmyMonthRe = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?([A-Za-z\u0600-\u06FF]{3,10}),?\s+(\d{4})\b', caseSensitive: false);
  static final _mdyMonthRe = RegExp(r'\b([A-Za-z]{3,9})\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})\b');
  static final _isoDateRe = RegExp(r'\b(20\d{2})-(\d{2})-(\d{2})\b');
  static final _numDateRe = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](20\d{2})\b');
  static final _mdMonthRe = RegExp(r'\b([A-Za-z]{3,9})\s+(\d{1,2})(?:st|nd|rd|th)?\b');
  static final _dmMonthRe = RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?([A-Za-z\u0600-\u06FF]{3,10})\b', caseSensitive: false);
  static final _shortNumDateRe = RegExp(
    r'(?:\b(?:sunday|sun|monday|mon|tuesday|tues?|wednesday|wed|thursday|thurs?|friday|fri|saturday|sat|on|by|until|till|before|due|date)\b|يوم)\s*[:(\-]?\s*(\d{1,2})/(\d{1,2})(?!\s*(?:/\d|pts?\b|points?\b|marks?\b|%|grades?\b|scores?\b))',
    caseSensitive: false,
  );
  static final _relEnWeekdayRe = RegExp(
    r'\b(next|this)\s+(sunday|sun|monday|mon|tuesday|tues?|wednesday|wed|thursday|thurs?|friday|fri|saturday|sat)\b',
    caseSensitive: false,
  );
  static final _relArWeekdayRe = RegExp(r'(?:يوم\s+)?(الاحد|الاثنين|الثلاثاء|الاربعاء|الخميس|الجمعه|السبت)\s+(القادم|الجاي)');

  DateTimeResolution resolve({
    required String subject,
    required String cleanBody,
    required DateTime sentDate,
    required Course? course,
    required List<ScheduleSlot> courseSlots,
    String? weekAAnchorIso,
    bool preferDayFirst = true,
    String? normSubject,
    String? normBody,
  }) {
    final normSubj = normSubject ?? normalizeBilingualText(subject);
    final normB = normBody ?? normalizeBilingualText(cleanBody);
    final combined = '$normSubj\n$normB';
    final preferredKind = SlotDateResolver.preferredSlotKind(combined);
    final courseLabel = course?.displayName ??
        (courseSlots.isNotEmpty ? courseSlots.first.courseId : 'course');

    // 1. Explicit date
    final explicit = _extractExplicitDate(normSubj, sentDate, preferDayFirst) ??
        _extractExplicitDate(normB, sentDate, preferDayFirst);
    if (explicit != null) {
      final dow = SlotDateResolver.sunZero(explicit.date.weekday);
      final picked = SlotDateResolver.pickSlotOnDay(
        courseSlots,
        dow: dow,
        date: explicit.date,
        preferredKind: preferredKind,
        studentSection: course?.studentSection,
        weekAAnchorIso: weekAAnchorIso,
      );
      if (picked.ambiguous) {
        return DateTimeResolution(
          dateIso: SlotDateResolver.iso(explicit.date),
          provenanceNote: '${explicit.note} Multiple ${SlotDateResolver.dayName(dow)} slots exist for $courseLabel — time and room left blank.',
          warnings: ['Multiple slots match this day — confirm time and room.'],
        );
      }
      final slot = picked.slot;
      if (slot != null) {
        final roomPart = formatRoomLabel(slot.room);
        return DateTimeResolution(
          dateIso: SlotDateResolver.iso(explicit.date),
          startTime: slot.startTime, endTime: slot.endTime,
          room: slot.room, group: slot.group, matchedSlot: slot,
          provenanceNote: '${explicit.note} Aligned with your $courseLabel ${slot.slotType ?? 'class'} slot (${slot.startTime}${roomPart != null ? ', $roomPart' : ''}).',
        );
      }
      return DateTimeResolution(dateIso: SlotDateResolver.iso(explicit.date), provenanceNote: explicit.note);
    }

    // 2. Relative "tomorrow" / "بكره" / "غدا"
    if (_tomorrowRe.hasMatch(combined)) {
      final date = DateTime.utc(sentDate.year, sentDate.month, sentDate.day).add(const Duration(days: 1));
      return _buildRelativeResolution('tomorrow', date, courseLabel, courseSlots, preferredKind, course?.studentSection, weekAAnchorIso);
    }

    // 3. Relative weekday ("next Tuesday's lab", "this Thursday", "الثلاثاء القادم")
    final relDay = _extractRelativeWeekday(combined, sentDate);
    if (relDay != null) {
      return _buildRelativeResolution(relDay.phrase, relDay.date, courseLabel, courseSlots, preferredKind, course?.studentSection, weekAAnchorIso);
    }

    // 4. Relative week ("next week", "not this week", "this week", "الاسبوع القادم")
    final relWeeks = _detectRelativeWeekOffset(combined);
    if (relWeeks != null && courseSlots.isNotEmpty) {
      final picked = SlotDateResolver.pickRelativeWeekSlot(
        courseSlots,
        sentDate: sentDate,
        weekOffset: relWeeks,
        preferredKind: preferredKind,
        studentSection: course?.studentSection,
        weekAAnchorIso: weekAAnchorIso,
      );
      if (picked.ambiguous && picked.date != null) {
        return DateTimeResolution(
          dateIso: SlotDateResolver.iso(picked.date!),
          provenanceNote: "Matched '${relWeeks == 0 ? 'this week' : 'next week'}' to $courseLabel, but multiple slots exist — time and room left blank.",
          warnings: ['Multiple slots match this day — confirm time and room.'],
        );
      }
      final slot = picked.slot;
      final date = picked.date;
      if (slot != null && date != null) {
        final roomPart = formatRoomLabel(slot.room);
        return DateTimeResolution(
          dateIso: SlotDateResolver.iso(date),
          startTime: slot.startTime, endTime: slot.endTime,
          room: slot.room, group: slot.group, matchedSlot: slot,
          provenanceNote: "Resolved '${relWeeks == 0 ? 'this week' : 'next week'}' using your $courseLabel ${slot.slotType ?? 'class'} slot (${SlotDateResolver.shortDay(slot.dayIndex)} ${slot.startTime}${roomPart != null ? ', $roomPart' : ''}).",
        );
      }
    }

    return const DateTimeResolution(provenanceNote: 'No date in the announcement — needs manual confirmation.');
  }

  DateTimeResolution _buildRelativeResolution(
    String phrase, DateTime date, String courseLabel,
    List<ScheduleSlot> courseSlots, String? preferredKind,
    String? studentSection, String? weekAAnchorIso,
  ) {
    final dow = SlotDateResolver.sunZero(date.weekday);
    final picked = SlotDateResolver.pickSlotOnDay(
      courseSlots, dow: dow, date: date, preferredKind: preferredKind,
      studentSection: studentSection, weekAAnchorIso: weekAAnchorIso,
    );
    if (picked.ambiguous) {
      return DateTimeResolution(
        dateIso: SlotDateResolver.iso(date),
        provenanceNote: "Matched '$phrase' to $courseLabel, but multiple ${SlotDateResolver.dayName(dow)} slots exist — time and room left blank.",
        warnings: ['Multiple slots match this day — confirm time and room.'],
      );
    }
    final slot = picked.slot;
    if (slot != null) {
      final roomPart = formatRoomLabel(slot.room);
      return DateTimeResolution(
        dateIso: SlotDateResolver.iso(date),
        startTime: slot.startTime, endTime: slot.endTime,
        room: slot.room, group: slot.group, matchedSlot: slot,
        provenanceNote: "Resolved '$phrase' using your $courseLabel ${slot.slotType ?? 'class'} slot (${SlotDateResolver.shortDay(dow)} ${slot.startTime}${roomPart != null ? ', $roomPart' : ''}).",
      );
    }
    return DateTimeResolution(
      dateIso: SlotDateResolver.iso(date),
      provenanceNote: "Resolved '$phrase' relative to announcement date (${SlotDateResolver.humanDate(date)}).",
    );
  }

  ({DateTime date, String note})? _extractExplicitDate(String text, DateTime sentDate, bool preferDayFirst) {
    for (final m in _dmyMonthRe.allMatches(text)) {
      final mon = _months[m.group(2)!.toLowerCase()];
      final dt = mon == null ? null : SlotDateResolver.validUtc(int.parse(m.group(3)!), mon, int.parse(m.group(1)!));
      if (dt != null) return (date: dt, note: 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).');
    }
    for (final m in _mdyMonthRe.allMatches(text)) {
      final mon = _months[m.group(1)!.toLowerCase()];
      final dt = mon == null ? null : SlotDateResolver.validUtc(int.parse(m.group(3)!), mon, int.parse(m.group(2)!));
      if (dt != null) return (date: dt, note: 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).');
    }
    final iso = _isoDateRe.firstMatch(text);
    if (iso != null) {
      final dt = SlotDateResolver.validUtc(int.parse(iso.group(1)!), int.parse(iso.group(2)!), int.parse(iso.group(3)!));
      if (dt != null) return (date: dt, note: 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).');
    }
    final numDate = _numDateRe.firstMatch(text);
    if (numDate != null) {
      final a = int.parse(numDate.group(1)!), b = int.parse(numDate.group(2)!), y = int.parse(numDate.group(3)!);
      final isAmbiguous = a <= 12 && b <= 12 && a != b;
      final useDmy = a > 12 ? true : (b > 12 ? false : preferDayFirst);
      final dt = SlotDateResolver.validUtc(y, useDmy ? b : a, useDmy ? a : b);
      if (dt != null) {
        final note = isAmbiguous
            ? "Interpreted '${numDate.group(0)}' as ${SlotDateResolver.humanDate(dt)} (${preferDayFirst ? 'DD/MM' : 'MM/DD'} setting)."
            : 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).';
        return (date: dt, note: note);
      }
    }
    for (final m in _mdMonthRe.allMatches(text)) {
      final mon = _months[m.group(1)!.toLowerCase()];
      final year = sentDate.year + (mon != null && sentDate.month >= 10 && mon <= 3 ? 1 : 0);
      final dt = mon == null ? null : SlotDateResolver.validUtc(year, mon, int.parse(m.group(2)!));
      if (dt != null) return (date: dt, note: 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).');
    }
    for (final m in _dmMonthRe.allMatches(text)) {
      final mon = _months[m.group(2)!.toLowerCase()];
      final year = sentDate.year + (mon != null && sentDate.month >= 10 && mon <= 3 ? 1 : 0);
      final dt = mon == null ? null : SlotDateResolver.validUtc(year, mon, int.parse(m.group(1)!));
      if (dt != null) return (date: dt, note: 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).');
    }
    return _extractContextualShortNumericDate(text, sentDate, preferDayFirst);
  }

  ({DateTime date, String note})? _extractContextualShortNumericDate(String text, DateTime sentDate, bool preferDayFirst) {
    for (final m in _shortNumDateRe.allMatches(text)) {
      final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
      final useDmy = a > 12 ? true : (b > 12 ? false : preferDayFirst);
      final mon = useDmy ? b : a, day = useDmy ? a : b;
      final year = sentDate.year + (sentDate.month >= 10 && mon <= 3 ? 1 : 0);
      final dt = SlotDateResolver.validUtc(year, mon, day);
      if (dt != null) {
        final raw = '${m.group(1)}/${m.group(2)}';
        final note = (a <= 12 && b <= 12 && a != b)
            ? "Interpreted '$raw' as ${SlotDateResolver.humanDate(dt)} (${preferDayFirst ? 'DD/MM' : 'MM/DD'} setting)."
            : 'Date found in announcement (${SlotDateResolver.humanDate(dt)}).';
        return (date: dt, note: note);
      }
    }
    return null;
  }

  ({DateTime date, String phrase})? _extractRelativeWeekday(String text, DateTime sentDate) {
    final en = _relEnWeekdayRe.firstMatch(text);
    if (en != null) {
      final qual = en.group(1)!.toLowerCase();
      final targetDow = _weekdays[en.group(2)!.toLowerCase()];
      if (targetDow != null) {
        final base = DateTime.utc(sentDate.year, sentDate.month, sentDate.day);
        final sentDow = SlotDateResolver.sunZero(base.weekday);
        var diff = (targetDow - sentDow + 7) % 7;
        if (diff == 0) diff = 7;
        if (qual == 'next' && diff <= 2 && sentDow != 6) diff += 7;
        return (date: base.add(Duration(days: diff)), phrase: en.group(0)!);
      }
    }
    final ar = _relArWeekdayRe.firstMatch(text);
    if (ar != null) {
      final targetDow = _weekdays[ar.group(1)!];
      if (targetDow != null) {
        final base = DateTime.utc(sentDate.year, sentDate.month, sentDate.day);
        var diff = (targetDow - SlotDateResolver.sunZero(base.weekday) + 7) % 7;
        if (diff == 0) diff = 7;
        return (date: base.add(Duration(days: diff)), phrase: ar.group(0)!);
      }
    }
    return null;
  }

  int? _detectRelativeWeekOffset(String text) {
    final l = text.toLowerCase();
    if (l.contains('not this week') || l.contains('week after next')) return 1;
    if (l.contains('next week') || l.contains('الاسبوع القادم') || l.contains('الاسبوع الجاي')) return 1;
    if (l.contains('this week') || l.contains('هذا الاسبوع')) return 0;
    return null;
  }
}
