import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/local_parser_service.dart';
import 'package:quizradar/core/db/in_memory_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notifications.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/theme_builder.dart';
import 'package:quizradar/ui/settings/settings_local_parser_card.dart';

class _MemSecrets extends SecureSecretStore {
  @override Future<String?> readMoodleToken() async => null;
  @override Future<void> writeMoodleToken(String t) async {}
  @override Future<void> clearMoodleToken() async {}
  @override Future<String?> readGmailAccessToken() async => null;
  @override Future<void> writeGmailAccessToken(String t) async {}
  @override Future<String?> readGmailRefreshToken() async => null;
  @override Future<void> writeGmailRefreshToken(String t) async {}
  @override Future<int?> readGmailExpiresAtEpoch() async => null;
  @override Future<void> writeGmailExpiresAtEpoch(int e) async {}
  @override Future<void> clearGmailTokens() async {}
  @override Future<String?> readGeminiApiKey() async => null;
  @override Future<void> writeGeminiApiKey(String k) async {}
  @override Future<void> clearGeminiApiKey() async {}
  @override Future<void> clearAll() async {}
}

class _StubParserDriver implements LocalParserDriver {
  final Map<String, String> files = {
    'quizradar-event-parser-1.5b-q4_k_m.gguf':
        '/models/quizradar-event-parser-1.5b-q4_k_m.gguf',
  };
  String? lastDownloadedUrl;

  @override
  Future<Map<String, String>> listInstalledFiles() async => Map.of(files);

  @override
  Future<String> downloadModel(
    LocalParserModel model, {
    required String downloadUrl,
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    lastDownloadedUrl = downloadUrl;
    onProgress?.call(50);
    onProgress?.call(100);
    files[model.filename] = '/models/${model.filename}';
    return files[model.filename]!;
  }

  @override
  Future<String> importLocalFile(
    LocalParserModel model,
    String sourcePath,
  ) async {
    files[model.filename] = '/models/${model.filename}';
    return files[model.filename]!;
  }

  @override
  Future<void> deleteModel(LocalParserModel model) async {
    files.remove(model.filename);
  }

  @override
  Future<String> generateJsonFromGguf({
    required String modelPath,
    required String systemPrompt,
    required String userPrompt,
  }) async =>
      '{"courses":[],"slots":[],"assessments":[{"courseId":"CSE252",'
      '"title":"Quiz 2","type":"classQuiz","dateIso":"2027-05-18",'
      '"startTime":"10:30","endTime":null,"room":"Hall 3",'
      '"timeKind":"timed","provenanceNote":"Extracted offline"}],'
      '"scheduleExceptions":[]}';

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  }) async => '{"courses":[],"slots":[],"assessments":[],"scheduleExceptions":[]}';

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets(
    'SettingsLocalParserPanel downloads a tier, opens offline parser sheet, and deletes stored model',
    (tester) async {
      final store = InMemoryStore();
      final driver = _StubParserDriver();
      final statuses = <String>[];

      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(_MemSecrets()),
            notificationServiceProvider.overrideWithValue(NotificationService()),
            localParserServiceProvider.overrideWithValue(
              LocalParserService(driver: driver),
            ),
          ],
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.obsidianNight),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SettingsLocalParserPanel(onStatus: statuses.add),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('QuizRadar Parser 0.5B'), findsOneWidget);
      expect(find.text('QuizRadar Parser 1.5B'), findsOneWidget);
      expect(find.text('QuizRadar Parser 3B'), findsOneWidget);
      expect(find.text('Ready · Selected'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // One-tap Download on Compact 0.5B
      final downloadBtn = find.text('Download (379 MB)');
      await tester.ensureVisible(downloadBtn);
      await tester.pumpAndSettle();
      await tester.tap(downloadBtn);
      await tester.pumpAndSettle();
      expect(driver.lastDownloadedUrl, contains('QuizRadar-Models/releases/download/v1'));
      expect(statuses.last, contains('QuizRadar Parser 0.5B downloaded'));
      expect(
        await store.getConfig('local_parser_model_id'),
        'quizradar-event-parser-0.5b',
      );

      // Open Parse text sheet and run offline sample parse
      final parseBtn = find.text('Parse text');
      await tester.ensureVisible(parseBtn);
      await tester.pumpAndSettle();
      await tester.tap(parseBtn);
      await tester.pumpAndSettle();
      expect(find.text('Parse text offline'), findsOneWidget);

      await tester.tap(find.text('Quiz notice (EN/AR)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parse offline'));
      await tester.pumpAndSettle();
      expect(find.text('Quiz 2'), findsOneWidget);
      expect(find.text('Hall 3'), findsOneWidget);

      await tester.tap(find.text('Add to Radar'));
      await tester.pumpAndSettle();
      final saved = await store.loadAssessments();
      expect(saved.any((a) => a.title == 'Quiz 2'), isTrue);

      // Delete stored 0.5B GGUF — requires confirmation dialog
      final deleteBtn = find.text('Delete').first;
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();
      expect(find.text('Remove QuizRadar Parser 0.5B?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(
        driver.files.containsKey('quizradar-event-parser-0.5b-q4_k_m.gguf'),
        isFalse,
      );
      expect(statuses.last, contains('Removed QuizRadar Parser 0.5B'));
    },
  );

  testWidgets(
    'SettingsLocalParserPanel renders cleanly at 360x800 in Solar Dawn without overflow',
    (tester) async {
      final store = InMemoryStore();
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(_MemSecrets()),
            notificationServiceProvider.overrideWithValue(NotificationService()),
            localParserServiceProvider.overrideWithValue(
              LocalParserService(driver: _StubParserDriver()),
            ),
          ],
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.solarDawn),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SettingsLocalParserPanel(onStatus: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('QuizRadar Parser 0.5B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
