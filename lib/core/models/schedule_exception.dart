enum ScheduleExceptionKind {
  cancelled('Cancelled'),
  rescheduled('Rescheduled'),
  roomChanged('Room changed'),
  extraSession('Extra session');

  const ScheduleExceptionKind(this.label);
  final String label;

  static ScheduleExceptionKind fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => ScheduleExceptionKind.cancelled,
  );
}

/// One-off date override on a recurring [ScheduleSlot] (`UC-03.5`),
/// preserving the underlying weekly timetable untouched.
class ScheduleException {
  const ScheduleException({
    required this.id,
    required this.slotId,
    required this.dateIso,
    required this.kind,
    this.newStartTime,
    this.newEndTime,
    this.newRoom,
    this.reason,
  });

  final String id;
  final String slotId;
  final String dateIso;
  final ScheduleExceptionKind kind;
  final String? newStartTime;
  final String? newEndTime;
  final String? newRoom;
  final String? reason;

  ScheduleException copyWith({
    String? slotId,
    String? dateIso,
    ScheduleExceptionKind? kind,
    String? newStartTime,
    String? newEndTime,
    String? newRoom,
    String? reason,
  }) => ScheduleException(
    id: id,
    slotId: slotId ?? this.slotId,
    dateIso: dateIso ?? this.dateIso,
    kind: kind ?? this.kind,
    newStartTime: newStartTime ?? this.newStartTime,
    newEndTime: newEndTime ?? this.newEndTime,
    newRoom: newRoom ?? this.newRoom,
    reason: reason ?? this.reason,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'slotId': slotId,
    'dateIso': dateIso,
    'kind': kind.name,
    if (newStartTime != null) 'newStartTime': newStartTime,
    if (newEndTime != null) 'newEndTime': newEndTime,
    if (newRoom != null) 'newRoom': newRoom,
    if (reason != null) 'reason': reason,
  };

  factory ScheduleException.fromJson(Map<String, dynamic> json) =>
      ScheduleException(
        id: (json['id'] as String).trim(),
        slotId: (json['slotId'] ?? json['slot_id'] ?? '') as String,
        dateIso: (json['dateIso'] ?? json['date_iso'] ?? '') as String,
        kind: ScheduleExceptionKind.fromString(json['kind'] as String?),
        newStartTime: _nonEmpty((json['newStartTime'] ?? json['new_start_time']) as String?),
        newEndTime: _nonEmpty((json['newEndTime'] ?? json['new_end_time']) as String?),
        newRoom: _nonEmpty((json['newRoom'] ?? json['new_room']) as String?),
        reason: _nonEmpty(json['reason'] as String?),
      );

  static String? _nonEmpty(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
