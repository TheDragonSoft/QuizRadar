import 'course.dart';

enum WeekParity {
  every,
  weekA,
  weekB;

  static WeekParity fromString(String? raw) => switch (raw?.toLowerCase()) {
    'a' || 'weeka' || 'odd' => WeekParity.weekA,
    'b' || 'weekb' || 'even' => WeekParity.weekB,
    _ => WeekParity.every,
  };

  String get label => switch (this) {
    WeekParity.every => 'Every week',
    WeekParity.weekA => 'Week A',
    WeekParity.weekB => 'Week B',
  };
}

class ScheduleSlot {
  const ScheduleSlot({
    required this.id,
    required this.courseId,
    required this.dayIndex,
    required this.startTime,
    required this.endTime,
    this.room,
    this.slotType,
    this.group,
    this.weekParity = WeekParity.every,
    this.instructorOverride,
  });

  final String id;
  final String courseId;

  /// 0 = Sunday, 1 = Monday, ..., 6 = Saturday.
  final int dayIndex;

  /// 24-hour "HH:MM".
  final String startTime;

  /// 24-hour "HH:MM".
  final String endTime;
  final String? room;
  final String? slotType;
  final String? group;
  final WeekParity weekParity;
  final String? instructorOverride;

  /// Structural signature used when deduplicating identical slots during merge.
  String get dedupeSignature {
    final normRoom = (room ?? '').trim().toUpperCase();
    final normType = (slotType ?? '').trim().toLowerCase();
    final normGroup = (group ?? '').trim().toUpperCase();
    return '$dayIndex|${startTime.trim()}|${endTime.trim()}|$normRoom|$normType|$normGroup|${weekParity.name}';
  }

  ScheduleSlot copyWith({
    String? courseId,
    int? dayIndex,
    String? startTime,
    String? endTime,
    String? room,
    String? slotType,
    String? group,
    WeekParity? weekParity,
    String? instructorOverride,
    bool clearRoom = false,
    bool clearGroup = false,
    bool clearInstructorOverride = false,
  }) => ScheduleSlot(
    id: id,
    courseId: courseId ?? this.courseId,
    dayIndex: dayIndex ?? this.dayIndex,
    startTime: startTime ?? this.startTime,
    endTime: endTime ?? this.endTime,
    room: clearRoom ? null : (room ?? this.room),
    slotType: slotType ?? this.slotType,
    group: clearGroup ? null : (group ?? this.group),
    weekParity: weekParity ?? this.weekParity,
    instructorOverride: clearInstructorOverride
        ? null
        : (instructorOverride ?? this.instructorOverride),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseId': courseId,
    'dayIndex': dayIndex,
    'startTime': startTime,
    'endTime': endTime,
    if (room != null) 'room': room,
    if (slotType != null) 'slotType': slotType,
    if (group != null) 'group': group,
    'weekParity': weekParity.name,
    if (instructorOverride != null) 'instructorOverride': instructorOverride,
  };

  factory ScheduleSlot.fromJson(Map<String, dynamic> json) => ScheduleSlot(
    id: (json['id'] as String).trim(),
    courseId: (json['courseId'] ?? json['course_id'] ?? '') as String,
    dayIndex: (json['dayIndex'] ?? json['day_index'] ?? 0) as int,
    startTime: (json['startTime'] ?? json['start_time'] ?? '') as String,
    endTime: (json['endTime'] ?? json['end_time'] ?? '') as String,
    room: _nonEmpty(json['room'] as String?),
    slotType: _nonEmpty((json['slotType'] ?? json['type']) as String?),
    group: _nonEmpty(json['group'] as String?),
    weekParity: WeekParity.fromString(json['weekParity'] as String?),
    instructorOverride: _nonEmpty(json['instructorOverride'] as String?),
  );

  static String? _nonEmpty(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}

class _ScheduleLookupIndex {
  _ScheduleLookupIndex(List<Course> courses, this._slots)
    : coursesLen = courses.length,
      slotsLen = _slots.length,
      courseByNormCode = _buildCourseMap(courses);

  final int coursesLen;
  final int slotsLen;
  final List<ScheduleSlot> _slots;
  final Map<String, Course> courseByNormCode;
  Map<String, List<ScheduleSlot>>? _slotsByCanonicalUpper;

  Map<String, List<ScheduleSlot>> get slotsByCanonicalUpper =>
      _slotsByCanonicalUpper ??= _buildSlotsMap(courseByNormCode, _slots);

  static Map<String, Course> _buildCourseMap(List<Course> courses) {
    final map = <String, Course>{};
    for (final c in courses) {
      final normId = Course.normalizeCourseCode(c.id);
      if (normId.isNotEmpty) map.putIfAbsent(normId, () => c);
      for (final a in c.aliases) {
        final normA = Course.normalizeCourseCode(a);
        if (normA.isNotEmpty) map.putIfAbsent(normA, () => c);
      }
    }
    return map;
  }

  static Map<String, List<ScheduleSlot>> _buildSlotsMap(
    Map<String, Course> courseMap,
    List<ScheduleSlot> slots,
  ) {
    if (slots.isEmpty) return const {};
    final byCanon = <String, List<ScheduleSlot>>{};
    for (final s in slots) {
      final rawUpper = s.courseId.toUpperCase();
      final norm = Course.normalizeCourseCode(s.courseId);
      final resolved = norm.isEmpty ? null : courseMap[norm];
      final key = (resolved?.id ?? s.courseId).toUpperCase();
      byCanon.putIfAbsent(key, () => <ScheduleSlot>[]).add(s);
      if (rawUpper != key) {
        byCanon.putIfAbsent(rawUpper, () => <ScheduleSlot>[]).add(s);
      }
    }
    return byCanon;
  }
}

class ScheduleData {
  const ScheduleData({
    this.semester,
    this.courses = const [],
    this.slots = const [],
  });

  static final Expando<_ScheduleLookupIndex> _indexCache =
      Expando<_ScheduleLookupIndex>('ScheduleDataLookupIndex');

  final String? semester;
  final List<Course> courses;
  final List<ScheduleSlot> slots;

  _ScheduleLookupIndex _lookupIndex() {
    var cached = _indexCache[this];
    if (cached == null ||
        cached.coursesLen != courses.length ||
        cached.slotsLen != slots.length) {
      cached = _ScheduleLookupIndex(courses, slots);
      _indexCache[this] = cached;
    }
    return cached;
  }

  Course? findCourse(String? code) {
    if (code == null || courses.isEmpty) return null;
    final norm = Course.normalizeCourseCode(code);
    if (norm.isEmpty) return null;
    return _lookupIndex().courseByNormCode[norm];
  }

  List<ScheduleSlot> slotsForCourse(String courseId) {
    if (slots.isEmpty) return const [];
    final canonical = findCourse(courseId)?.id ?? courseId;
    final matched = _lookupIndex().slotsByCanonicalUpper[canonical.toUpperCase()];
    return matched == null ? const [] : List<ScheduleSlot>.of(matched);
  }

  factory ScheduleData.fromJson(Map<String, dynamic> json) => ScheduleData(
    semester: json['semester'] as String?,
    courses: (json['courses'] as List<dynamic>? ?? const [])
        .map((e) => Course.fromJson(e as Map<String, dynamic>))
        .toList(),
    slots: (json['slots'] as List<dynamic>? ?? const [])
        .map((e) => ScheduleSlot.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    if (semester != null) 'semester': semester,
    'courses': courses.map((c) => c.toJson()).toList(),
    'slots': slots.map((s) => s.toJson()).toList(),
  };
}
