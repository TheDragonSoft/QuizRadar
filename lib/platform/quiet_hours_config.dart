import 'dart:convert';

class ScheduledReminder {
  const ScheduledReminder({
    required this.id,
    required this.assessmentId,
    required this.title,
    required this.body,
    required this.scheduledAtUtc,
    this.isUrgent2h = false,
  });

  final int id;
  final String assessmentId;
  final String title;
  final String body;
  final DateTime scheduledAtUtc;
  final bool isUrgent2h;
}

/// Persisted Quiet Hours & Reminder Tier preferences (`UC-09.3`, `UC-09.4`).
class QuietHoursConfig {
  const QuietHoursConfig({
    this.enabled = true,
    this.startHm = '23:00',
    this.endHm = '07:00',
    this.allowUrgent2hBypass = true,
    this.enable48hExams = true,
    this.enable24h = true,
    this.enable2h = true,
    this.daytimeReminderHour = 9,
  });

  final bool enabled;
  final String startHm;
  final String endHm;
  final bool allowUrgent2hBypass;
  final bool enable48hExams;
  final bool enable24h;
  final bool enable2h;
  final int daytimeReminderHour;

  QuietHoursConfig copyWith({
    bool? enabled,
    String? startHm,
    String? endHm,
    bool? allowUrgent2hBypass,
    bool? enable48hExams,
    bool? enable24h,
    bool? enable2h,
    int? daytimeReminderHour,
  }) => QuietHoursConfig(
    enabled: enabled ?? this.enabled,
    startHm: startHm ?? this.startHm,
    endHm: endHm ?? this.endHm,
    allowUrgent2hBypass: allowUrgent2hBypass ?? this.allowUrgent2hBypass,
    enable48hExams: enable48hExams ?? this.enable48hExams,
    enable24h: enable24h ?? this.enable24h,
    enable2h: enable2h ?? this.enable2h,
    daytimeReminderHour: daytimeReminderHour ?? this.daytimeReminderHour,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'startHm': startHm,
    'endHm': endHm,
    'allowUrgent2hBypass': allowUrgent2hBypass,
    'enable48hExams': enable48hExams,
    'enable24h': enable24h,
    'enable2h': enable2h,
    'daytimeReminderHour': daytimeReminderHour,
  };

  factory QuietHoursConfig.fromJson(Map<String, dynamic> json) => QuietHoursConfig(
    enabled: json['enabled'] as bool? ?? true,
    startHm: json['startHm'] as String? ?? '23:00',
    endHm: json['endHm'] as String? ?? '07:00',
    allowUrgent2hBypass: json['allowUrgent2hBypass'] as bool? ?? true,
    enable48hExams: json['enable48hExams'] as bool? ?? true,
    enable24h: json['enable24h'] as bool? ?? true,
    enable2h: json['enable2h'] as bool? ?? true,
    daytimeReminderHour: (json['daytimeReminderHour'] as num?)?.toInt().clamp(6, 20) ?? 9,
  );

  static QuietHoursConfig decodeOrDefault(String? raw) {
    if (raw == null || raw.isEmpty) return const QuietHoursConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return QuietHoursConfig.fromJson(decoded);
    } catch (_) {}
    return const QuietHoursConfig();
  }
}
