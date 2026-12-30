import '../connectors/ics/ics_client.dart';
import '../core/ai/edge_ai_service.dart';
import '../core/ai/local_parser_service.dart';
import '../core/models/models.dart';
import '../platform/background_sync.dart';
import '../platform/quiet_hours_config.dart';

class SettingsState {
  const SettingsState({
    this.themeMode = AppThemeMode.obsidianNight,
    this.calendarViewMode = CalendarViewMode.week,
    this.aiBackendMode = AiBackendMode.off,
    this.edgeAiModelId = EdgeAiService.defaultModelId,
    this.localParserModelId = LocalParserService.defaultModelId,
    this.localAiUrl = 'http://localhost:11434/v1',
    this.localAiModel = 'qwen2.5vl:3b',
    this.hasGeminiKey = false,
    this.examRemindersEnabled = true,
    this.changeAlertsEnabled = true,
    this.quietHours = const QuietHoursConfig(),
    this.includePreReleases = false,
    this.autoSyncMinutes = BackgroundSyncController.defaultIntervalMinutes,
    this.minimizeToTray = true,
    this.icsSubscriptions = const [],
    this.onboardingDone = false,
    this.upgradedFromV6 = false,
  });

  final AppThemeMode themeMode;
  final CalendarViewMode calendarViewMode;
  final AiBackendMode aiBackendMode;
  final String edgeAiModelId;
  final String localParserModelId;
  final String localAiUrl;
  final String localAiModel;
  final bool hasGeminiKey;
  final bool examRemindersEnabled;
  final bool changeAlertsEnabled;
  final QuietHoursConfig quietHours;
  final bool includePreReleases;
  final int autoSyncMinutes;
  final bool minimizeToTray;
  final List<IcsFeedSubscription> icsSubscriptions;
  final bool onboardingDone;
  final bool upgradedFromV6;

  List<String> get icsFeedUrls => [for (final s in icsSubscriptions) s.url];

  SettingsState copyWith({
    AppThemeMode? themeMode,
    CalendarViewMode? calendarViewMode,
    AiBackendMode? aiBackendMode,
    String? edgeAiModelId,
    String? localParserModelId,
    String? localAiUrl,
    String? localAiModel,
    bool? hasGeminiKey,
    bool? examRemindersEnabled,
    bool? changeAlertsEnabled,
    QuietHoursConfig? quietHours,
    bool? includePreReleases,
    int? autoSyncMinutes,
    bool? minimizeToTray,
    List<IcsFeedSubscription>? icsSubscriptions,
    bool? onboardingDone,
    bool? upgradedFromV6,
  }) => SettingsState(
    themeMode: themeMode ?? this.themeMode,
    calendarViewMode: calendarViewMode ?? this.calendarViewMode,
    aiBackendMode: aiBackendMode ?? this.aiBackendMode,
    edgeAiModelId: edgeAiModelId ?? this.edgeAiModelId,
    localParserModelId: localParserModelId ?? this.localParserModelId,
    localAiUrl: localAiUrl ?? this.localAiUrl,
    localAiModel: localAiModel ?? this.localAiModel,
    hasGeminiKey: hasGeminiKey ?? this.hasGeminiKey,
    examRemindersEnabled: examRemindersEnabled ?? this.examRemindersEnabled,
    changeAlertsEnabled: changeAlertsEnabled ?? this.changeAlertsEnabled,
    quietHours: quietHours ?? this.quietHours,
    includePreReleases: includePreReleases ?? this.includePreReleases,
    autoSyncMinutes: autoSyncMinutes ?? this.autoSyncMinutes,
    minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    icsSubscriptions: icsSubscriptions ?? this.icsSubscriptions,
    onboardingDone: onboardingDone ?? this.onboardingDone,
    upgradedFromV6: upgradedFromV6 ?? this.upgradedFromV6,
  );
}
