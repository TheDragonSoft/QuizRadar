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

class ScheduleData {
  const ScheduleData({
    this.semester,
    this.courses = const [],
    this.slots = const [],
  });

  final String? semester;
  final List<Course> courses;
  final List<ScheduleSlot> slots;

  Course? findCourse(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    for (final c in courses) {
      if (c.matchesCode(code)) return c;
    }
    return null;
  }

  List<ScheduleSlot> slotsForCourse(String courseId) {
    final canonical = findCourse(courseId)?.id ?? courseId;
    return slots
        .where(
          (s) =>
              s.courseId.toUpperCase() == canonical.toUpperCase() ||
              (findCourse(s.courseId)?.id == canonical),
        )
        .toList();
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
