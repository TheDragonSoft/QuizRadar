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

  @override
  Future<Map<String, String>> listInstalledFiles() async => Map.of(files);

  @override
  Future<String> downloadModel(
    LocalParserModel model, {
    required String downloadUrl,
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async => '/models/${model.filename}';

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
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  }) async => '{"courses":[],"slots":[],"assessments":[],"scheduleExceptions":[]}';
}

void main() {
  testWidgets(
    'SettingsLocalParserPanel renders all 3 GGUF tiers, switches tier, and deletes stored model',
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
      expect(find.text('Selected · Stored'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch active tier to Pro 3B
      final useProBtn = find.text('Use tier').last;
      await tester.ensureVisible(useProBtn);
      await tester.pumpAndSettle();
      await tester.tap(useProBtn);
      await tester.pumpAndSettle();
      expect(statuses.last, contains('QuizRadar Parser 3B'));
      expect(
        await store.getConfig('local_parser_model_id'),
        'quizradar-event-parser-3b',
      );

      // Delete stored 1.5B GGUF — requires confirmation dialog
      final deleteBtn = find.text('Delete').first;
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();
      expect(find.text('Remove QuizRadar Parser 1.5B?'), findsOneWidget);
      expect(driver.files, isNotEmpty);

      // Confirm deletion inside AlertDialog
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(driver.files, isEmpty);
      expect(statuses.last, contains('Removed QuizRadar Parser 1.5B'));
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
