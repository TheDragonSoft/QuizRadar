enum WeekParity {
  every,
  weekA,
  weekB;

  static WeekParity fromString(String? raw) => switch (raw?.toLowerCase()) {
    'a' || 'weeka' || 'odd' => WeekParity.weekA,
    'b' || 'weekb' || 'even' => WeekParity.weekB,
    _ => WeekParity.every,
  };
}

class Course {
  const Course({
    required this.id,
    required this.name,
    this.moodleId,
    this.aliases = const [],
    this.colorHex = '#2563EB',
    this.credits,
    this.instructorName,
    this.instructorEmail,
  });

  final String id;
  final String name;
  final int? moodleId;
  final List<String> aliases;
  final String colorHex;
  final double? credits;
  final String? instructorName;
  final String? instructorEmail;

  bool matchesCode(String candidate) {
    final norm = _normCode(candidate);
    if (norm.isEmpty) return false;
    if (_normCode(id) == norm) return true;
    return aliases.any((a) => _normCode(a) == norm);
  }

  static String _normCode(String s) =>
      s.toUpperCase().replaceAll(RegExp(r'[\s\-_]+'), '');

  Course copyWith({
    String? name,
    int? moodleId,
    List<String>? aliases,
    String? colorHex,
    double? credits,
    String? instructorName,
    String? instructorEmail,
  }) => Course(
    id: id,
    name: name ?? this.name,
    moodleId: moodleId ?? this.moodleId,
    aliases: aliases ?? this.aliases,
    colorHex: colorHex ?? this.colorHex,
    credits: credits ?? this.credits,
    instructorName: instructorName ?? this.instructorName,
    instructorEmail: instructorEmail ?? this.instructorEmail,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (moodleId != null) 'moodleId': moodleId,
    if (aliases.isNotEmpty) 'aliases': aliases,
    'colorHex': colorHex,
    if (credits != null) 'credits': credits,
    if (instructorName != null) 'instructorName': instructorName,
    if (instructorEmail != null) 'instructorEmail': instructorEmail,
  };

  factory Course.fromJson(Map<String, dynamic> json) => Course(
    id: (json['id'] as String).trim(),
    name: (json['name'] as String? ?? '').trim(),
    moodleId: json['moodleId'] as int?,
    aliases: (json['aliases'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const [],
    colorHex: (json['colorHex'] ?? json['color'] ?? '#2563EB') as String,
    credits: (json['credits'] as num?)?.toDouble(),
    instructorName: json['instructorName'] as String?,
    instructorEmail: json['instructorEmail'] as String?,
  );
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

  ScheduleSlot copyWith({
    String? courseId,
    int? dayIndex,
    String? startTime,
    String? endTime,
    String? room,
    String? slotType,
    String? group,
    WeekParity? weekParity,
  }) => ScheduleSlot(
    id: id,
    courseId: courseId ?? this.courseId,
    dayIndex: dayIndex ?? this.dayIndex,
    startTime: startTime ?? this.startTime,
    endTime: endTime ?? this.endTime,
    room: room ?? this.room,
    slotType: slotType ?? this.slotType,
    group: group ?? this.group,
    weekParity: weekParity ?? this.weekParity,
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
