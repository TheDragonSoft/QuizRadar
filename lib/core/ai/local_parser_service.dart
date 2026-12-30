import 'dart:io';

import 'package:dio/dio.dart';

import '../models/models.dart';
import 'event_parser_json.dart';
import 'event_parser_prompt.dart';
import 'local_parser_driver.dart';
import 'timetable_ocr_parser.dart';
import 'vision_extractor.dart';

export 'event_parser_json.dart';
export 'event_parser_prompt.dart';
export 'local_parser_driver.dart';

/// Manages QuizRadar's 3-tier offline academic event & timetable parser GGUF
/// catalog (`Compact 0.5B`, `Balanced 1.5B`, `Pro 3B`) and executes
/// deterministic-first parsing + OCR repair with zero API keys required.
class LocalParserService {
  LocalParserService({LocalParserDriver? driver})
    : _driver = driver ?? LiveLocalParserDriver(),
      _isCustomDriver = driver != null;

  static const String defaultModelId = 'quizradar-event-parser-1.5b';

  /// Curated 3-tier quantized GGUF catalog trained via
  /// `ml/event_parser/train_colab_qlora.ipynb`.
  static const List<LocalParserModel> curatedModels = [
    LocalParserModel(
      id: 'quizradar-event-parser-0.5b',
      tier: LocalParserTier.compact05b,
      name: 'QuizRadar Parser 0.5B',
      filename: 'quizradar-event-parser-0.5b-q4_k_m.gguf',
      ollamaModelTag: 'quizradar-parser-0.5b',
      sizeLabel: '379 MB',
      ramHint: '~750 MB RAM',
      tag: 'Compact · Fastest',
      summary:
          'Lightest option for budget Android devices and quick setup.',
    ),
    LocalParserModel(
      id: 'quizradar-event-parser-1.5b',
      tier: LocalParserTier.balanced15b,
      name: 'QuizRadar Parser 1.5B',
      filename: 'quizradar-event-parser-1.5b-q4_k_m.gguf',
      ollamaModelTag: 'quizradar-parser-1.5b',
      sizeLabel: '940 MB',
      ramHint: '~1.4 GB RAM',
      tag: 'Balanced · Recommended',
      summary:
          'Good balance of speed and accuracy for laptops and modern Android.',
      expectedSha256:
          '3bf528d75ae68f29dac3bef4af7b87d2bac9e1f097f9807b8e8e35d3aa9b23e0',
    ),
    LocalParserModel(
      id: 'quizradar-event-parser-3b',
      tier: LocalParserTier.pro3b,
      name: 'QuizRadar Parser 3B',
      filename: 'quizradar-event-parser-3b-q4_k_m.gguf',
      ollamaModelTag: 'quizradar-parser-3b',
      sizeLabel: '1.84 GB',
      ramHint: '~2.6 GB RAM',
      tag: 'Pro · Highest accuracy',
      summary:
          'Best choice for dense timetables, room details, and bilingual EN/AR notices.',
      expectedSha256:
          'd1e8e59ba3cb969f61b7a2f797acb942c1ba6031ae3a6697d33f983b7b0adb28',
    ),
  ];

  static LocalParserModel modelById(String? id) => curatedModels.firstWhere(
    (m) => m.id == id || m.tier.code == id || m.ollamaModelTag == id,
    orElse: () => curatedModels[1],
  );

  final LocalParserDriver _driver;
  final bool _isCustomDriver;

  bool get _skipInWidgetTest =>
      !_isCustomDriver && Platform.environment.containsKey('FLUTTER_TEST');

  Future<List<LocalParserInstallState>> listModelStates({
    String? activeModelId,
  }) async {
    final activeId = modelById(activeModelId).id;
    if (_skipInWidgetTest) {
      return [
        for (final m in curatedModels)
          LocalParserInstallState(
            model: m,
            installed: false,
            active: m.id == activeId,
          ),
      ];
    }
    final files = await _driver.listInstalledFiles();
    return [
      for (final m in curatedModels)
        LocalParserInstallState(
          model: m,
          installed: files.containsKey(m.filename),
          active: m.id == activeId,
          localPath: files[m.filename],
        ),
    ];
  }

  Future<String> downloadModel(
    LocalParserModel model, {
    String? overrideUrl,
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final url = (overrideUrl ?? model.downloadUrl ?? '').trim();
    if (url.isEmpty) {
      throw StateError(
        'No remote release URL configured for ${model.name} yet. '
        'Import your exported .gguf file locally instead.',
      );
    }
    if (_skipInWidgetTest) return '';
    return _driver.downloadModel(
      model,
      downloadUrl: url,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  Future<String> importLocalGguf(
    LocalParserModel model,
    String sourcePath,
  ) async {
    if (_skipInWidgetTest) return '';
    return _driver.importLocalFile(model, sourcePath);
  }

  Future<void> deleteModel(LocalParserModel model) async {
    if (_skipInWidgetTest) return;
    await _driver.deleteModel(model);
  }

  /// Parses messy academic text (Moodle announcements, pasted WhatsApp/TA
  /// messages, syllabus excerpts, or raw OCR lines) via the local fine-tuned
  /// model and enforces QuizRadar's Honesty Doctrine (`INV-01`, `INV-02`).
  Future<ParsedEventPayload> parseText({
    required String rawText,
    EventParserTask task = EventParserTask.auto,
    String? referenceDateIso,
    bool preferDayFirst = true,
    ScheduleData? knownSchedule,
    AssessmentSource source = AssessmentSource.syllabusAi,
    String baseUrl = 'http://localhost:11434/v1',
    String? modelId,
    String? modelNameOverride,
  }) async {
    final trimmed = rawText.trim();
    final selected = modelById(modelId);
    if (trimmed.isEmpty) {
      return ParsedEventPayload(
        courses: const [],
        slots: const [],
        assessments: const [],
        proposals: const [],
        droppedItems: 0,
        modelUsed: selected.name,
      );
    }
    final userPrompt = buildEventParserUserPrompt(
      rawText: trimmed,
      task: task,
      referenceDateIso: referenceDateIso,
      preferDayFirst: preferDayFirst,
      knownSchedule: knownSchedule,
    );
    final rawJson = await _driver.generateJson(
      systemPrompt: kEventParserSystemPrompt,
      userPrompt: userPrompt,
      baseUrl: baseUrl,
      modelName: (modelNameOverride ?? '').trim().isNotEmpty
          ? modelNameOverride!.trim()
          : selected.ollamaModelTag,
    );
    return parseEventParserJson(
      rawJson,
      knownSchedule: knownSchedule,
      source: source,
      modelLabel: selected.name,
    );
  }

  /// Deterministic-first OCR escalation (`INTEGRATION.md` §1):
  /// 1. Runs `TimetableOcrParser.parseMultiPassDraft` first (< 20 ms).
  /// 2. If all slots are high-confidence and non-empty, returns immediately
  ///    without waking the LLM.
  /// 3. If empty or any slot has `needsReview` (corrupted tokens like `CSE2S2`,
  ///    missing rooms, fuzzy times), escalates to the fine-tuned local parser
  ///    with `knownSchedule` context, falling back safely to the deterministic
  ///    draft if the local server is unreachable or returns empty.
  Future<ExtractedTimetableResult> parseOrRepairOcrPasses(
    List<List<String>> passes, {
    ScheduleData? knownSchedule,
    String deterministicLabel = 'On-Device OCR + Table Parser',
    String baseUrl = 'http://localhost:11434/v1',
    String? modelId,
    String? modelNameOverride,
  }) async {
    final draft = TimetableOcrParser.parseMultiPassDraft(
      passes,
      modelLabel: deterministicLabel,
    );
    if (draft.slots.isNotEmpty && draft.reviewSlots.isEmpty) {
      return ExtractedTimetableResult(
        schedule: draft.toScheduleData(),
        droppedRows: draft.droppedRows,
        modelUsed: draft.modelUsed,
        scoredSlots: draft.slots,
      );
    }

    final rawText = formatOcrPassesForParser(passes);
    if (rawText.trim().isEmpty) {
      return ExtractedTimetableResult(
        schedule: draft.toScheduleData(),
        droppedRows: draft.droppedRows,
        modelUsed: draft.modelUsed,
        scoredSlots: draft.slots,
      );
    }

    try {
      final repaired = await parseText(
        rawText: rawText,
        task: EventParserTask.timetableOcr,
        knownSchedule: knownSchedule,
        baseUrl: baseUrl,
        modelId: modelId,
        modelNameOverride: modelNameOverride,
      );
      if (repaired.slots.isNotEmpty) {
        final schedule = repaired.toScheduleData();
        return ExtractedTimetableResult(
          schedule: schedule,
          droppedRows: repaired.droppedItems,
          modelUsed: '${repaired.modelUsed} (OCR repair)',
          scoredSlots: OcrConfidenceScorer.scoreExtractedSchedule(schedule),
        );
      }
    } catch (_) {
      // Safe fallback: preserve the deterministic draft without crashing.
    }

    return ExtractedTimetableResult(
      schedule: draft.toScheduleData(),
      droppedRows: draft.droppedRows,
      modelUsed: draft.modelUsed,
      scoredSlots: draft.slots,
    );
  }
}
