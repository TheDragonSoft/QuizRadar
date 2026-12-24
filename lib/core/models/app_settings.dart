enum AppThemeMode {
  solarDawn('Solar Dawn'),
  obsidianNight('Obsidian Night');

  const AppThemeMode(this.label);
  final String label;

  bool get isDark => this != AppThemeMode.solarDawn;

  static AppThemeMode fromString(String? raw) {
    if (raw == 'solarDawn' || raw == 'dawn') return AppThemeMode.solarDawn;
    // Legacy 'pitchBlack' / 'pitch' configs map seamlessly to Obsidian Night (pure black OLED).
    return AppThemeMode.obsidianNight;
  }
}

enum CalendarViewMode {
  day('Day'),
  threeDay('3-Day'),
  week('Week');

  const CalendarViewMode(this.label);
  final String label;

  static CalendarViewMode fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => CalendarViewMode.week,
  );
}

enum AiBackendMode {
  off('Off (Fully local)'),
  onDeviceEdge('On-Device AI (LiteRT-LM)'),
  geminiByok('Gemini (BYOK)'),
  localOpenAi('Local AI (Ollama / OpenAI-compatible)');

  const AiBackendMode(this.label);
  final String label;

  static AiBackendMode fromString(String? raw) => values.firstWhere(
    (v) => v.name == raw,
    orElse: () => AiBackendMode.off,
  );
}

class SourceSyncStatus {
  const SourceSyncStatus({
    required this.source,
    this.connected = false,
    this.lastSyncedIso,
    this.itemCount = 0,
    this.error,
  });

  final String source;
  final bool connected;
  final String? lastSyncedIso;
  final int itemCount;
  final String? error;
}

class CustomCalendarEvent {
  const CustomCalendarEvent({
    required this.id,
    required this.title,
    required this.dateIso,
    this.startTime,
    this.endTime,
    this.room,
    this.notes,
  });

  final String id;
  final String title;
  final String dateIso;
  final String? startTime;
  final String? endTime;
  final String? room;
  final String? notes;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'dateIso': dateIso,
    if (startTime != null) 'startTime': startTime,
    if (endTime != null) 'endTime': endTime,
    if (room != null) 'room': room,
    if (notes != null) 'notes': notes,
  };

  factory CustomCalendarEvent.fromJson(Map<String, dynamic> json) =>
      CustomCalendarEvent(
        id: json['id'] as String,
        title: json['title'] as String,
        dateIso: json['dateIso'] as String,
        startTime: json['startTime'] as String?,
        endTime: json['endTime'] as String?,
        room: json['room'] as String?,
        notes: json['notes'] as String?,
      );
}
