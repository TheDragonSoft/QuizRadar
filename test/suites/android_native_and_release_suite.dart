import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/ai/vision_extractor.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/planner.dart';
import 'package:quizradar/platform/android_share.dart';
import 'package:quizradar/platform/android_widget.dart';
import 'package:quizradar/platform/offline_ocr.dart';
import 'package:quizradar/platform/updater.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/import/timetable_import_dialog.dart';
import 'package:quizradar/ui/import/timetable_import_preview.dart';
import 'package:quizradar/ui/settings/settings_updates_card.dart';

class _StubOcrService extends OfflineOcrService {
  const _StubOcrService(this.passes);
  final List<List<String>> passes;

  @override
  bool get isSupported => true;

  @override
  String get platformModelLabel => 'Offline text reader (Android)';

  @override
  Future<List<List<String>>> extractMultiPassRowLines(
    Uint8List imageBytes, {
    String extension = 'png',
  }) async => passes;
}

class _FakeAppController extends AppController {
  _FakeAppController(this._initial);
  final AppState _initial;

  @override
  Future<AppState> build() async => _initial;
}

class _CustomAdapter implements HttpClientAdapter {
  _CustomAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('OfflineOcrService.parseOcrPasses', () {
    test('parses multi-pass map and filters empty strings', () {
      final parsed = OfflineOcrService.parseOcrPasses({
        'passes': [
          ['Course ID Course Name', '   ', 'CSE241 Digital Systems'],
          ['Sunday 09:00 to 10:30 C203 CSE241'],
          <String>[],
        ],
      });
      expect(parsed.length, 2);
      expect(parsed[0], ['Course ID Course Name', 'CSE241 Digital Systems']);
      expect(parsed[1], ['Sunday 09:00 to 10:30 C203 CSE241']);
    });

    test('parses flat list and safely ignores invalid payloads', () {
      expect(OfflineOcrService.parseOcrPasses(['row 1', '']), [
        ['row 1'],
      ]);
      expect(OfflineOcrService.parseOcrPasses(null), isEmpty);
      expect(OfflineOcrService.parseOcrPasses('invalid'), isEmpty);
    });
  });

  group('SharedImageEvent.fromChannelMap', () {
    test('decodes valid shared image payload', () {
      final bytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final ev = SharedImageEvent.fromChannelMap({
        'bytes': bytes,
        'mimeType': 'image/png',
        'filename': 'schedule.png',
      });
      expect(ev, isNotNull);
      expect(ev!.hasImage, isTrue);
      expect(ev.mimeType, 'image/png');
      expect(ev.filename, 'schedule.png');
    });

    test('maps native error codes to plain user messages', () {
      final tooLarge = SharedImageEvent.fromChannelMap({'error': 'too_large'});
      expect(tooLarge!.hasImage, isFalse);
      expect(tooLarge.error, SharedImageError.tooLarge);
      expect(tooLarge.error!.userMessage, contains('15 MB'));

      final badMime = SharedImageEvent.fromChannelMap({
        'error': 'unsupported_mime',
      });
      expect(badMime!.error, SharedImageError.unsupportedMime);
      expect(badMime.error!.userMessage, contains('PNG, JPG, and WebP'));

      final failed = SharedImageEvent.fromChannelMap({'error': 'read_failed'});
      expect(failed!.error, SharedImageError.readFailed);
    });
  });

  group('AndroidWidgetService.buildWidgetPayload', () {
    final now = DateTime(2026, 12, 23, 10, 0); // Wednesday 10:00

    test('returns unconfigured when app has no schedule or connected sources', () {
      final payload = AndroidWidgetService.buildWidgetPayload(
        const AppState(),
        now,
      );
      expect(payload['state'], 'unconfigured');
      expect(payload['nextClass'], isNull);
      expect(payload['nextAssessments'], isEmpty);
    });

    test('returns empty_day when connected but no classes or upcoming assessments', () {
      final payload = AndroidWidgetService.buildWidgetPayload(
        const AppState(moodleConnected: true),
        now,
      );
      expect(payload['state'], 'empty_day');
    });

    test('builds privacy-safe next class + max 2 assessments with Honesty Doctrine', () {
      const state = AppState(
        moodleConnected: true,
        moodleSiteName: 'MSA E-Learning',
        courses: [
          Course(
            id: 'CSE261',
            name: 'Algorithms and Data Structures',
            colorHex: '#0F766E',
          ),
        ],
        slots: [
          ScheduleSlot(
            id: 's-past',
            courseId: 'CSE261',
            dayIndex: 3, // Wed
            startTime: '08:00',
            endTime: '09:30',
            room: 'D202',
          ),
          ScheduleSlot(
            id: 's-next',
            courseId: 'CSE261',
            dayIndex: 3, // Wed
            startTime: '11:00',
            endTime: '12:30',
            room: null, // unknown room -> —
          ),
        ],
        assessments: [
          Assessment(
            id: 'a1',
            courseId: 'CSE261',
            title: 'Midterm Quiz 2',
            type: AssessmentType.classQuiz,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-24',
            rawScore: 9.5,
            maxScore: 10.0,
            feedback: 'Private TA feedback should never appear in widget',
          ),
          Assessment(
            id: 'a2',
            courseId: 'CSE261',
            title: 'Lab Assignment 5',
            type: AssessmentType.assignment,
            source: AssessmentSource.moodle,
            dateIso: '2026-12-26',
          ),
          Assessment(
            id: 'a3',
            courseId: 'CSE261',
            title: 'Final Project',
            type: AssessmentType.finalExam,
            source: AssessmentSource.moodle,
            dateIso: '2027-01-05',
          ),
        ],
      );

      final payload = AndroidWidgetService.buildWidgetPayload(state, now);
      expect(payload['state'], 'ready');
      final nextClass = payload['nextClass'] as Map<String, dynamic>;
      expect(nextClass['courseName'], 'Algorithms and Data Structures');
      expect(nextClass['timeRange'], '11:00–12:30');
      expect(nextClass['room'], '—');
      expect(nextClass['dayLabel'], 'Today');
      expect(nextClass['colorHex'], '#0F766E');

      final assessments = payload['nextAssessments'] as List<dynamic>;
      expect(assessments.length, 2);
      expect((assessments[0] as Map)['title'], 'Midterm Quiz 2');
      expect((assessments[0] as Map)['dueLabel'], 'Tomorrow');
      expect((assessments[0] as Map)['urgency'], 'critical');

      // Privacy check: zero grades, TA feedback, or site URLs in serialized JSON.
      final encoded = jsonEncode(payload);
      expect(encoded, isNot(contains('9.5/10')));
      expect(encoded, isNot(contains('Private TA feedback')));
      expect(encoded, isNot(contains('MSA E-Learning')));
    });

    test('filters Week A/B parity and sorts numeric times correctly', () {
      final weekNow = DateTime(2026, 12, 23, 8, 0);
      final todayParity = weekParityForDate(weekNow);
      final otherParity =
          todayParity == WeekParity.weekA ? WeekParity.weekB : WeekParity.weekA;
      final state = AppState(
        courses: const [Course(id: 'CSE241', name: 'EDA')],
        slots: [
          ScheduleSlot(
            id: 'off-week',
            courseId: 'CSE241',
            dayIndex: weekNow.weekday % 7,
            startTime: '08:30',
            endTime: '09:30',
            weekParity: otherParity,
          ),
          ScheduleSlot(
            id: 'ten',
            courseId: 'CSE241',
            dayIndex: weekNow.weekday % 7,
            startTime: '10:00',
            endTime: '11:00',
          ),
          ScheduleSlot(
            id: 'nine',
            courseId: 'CSE241',
            dayIndex: weekNow.weekday % 7,
            startTime: '9:00',
            endTime: '9:45',
            weekParity: todayParity,
          ),
        ],
      );
      final payload = AndroidWidgetService.buildWidgetPayload(state, weekNow);
      final nextClass = payload['nextClass'] as Map<String, dynamic>;
      expect(nextClass['timeRange'], '9:00–9:45');
    });
  });

  group('AppUpdater extensions & error mapping', () {
    test('resolveDownloadExtension allows valid packages and rejects unsafe ones', () {
      expect(
        AppUpdater.resolveDownloadExtension(
          'https://github.com/org/repo/releases/download/v6.0.0/QuizRadar-v6.0.0-windows-x64.zip',
        ),
        'zip',
      );
      expect(
        AppUpdater.resolveDownloadExtension(
          'https://github.com/org/repo/releases/download/v6.0.0/QuizRadar-v6.0.0-android-arm64.apk',
        ),
        'apk',
      );
      expect(
        () => AppUpdater.resolveDownloadExtension('https://example.com/run.bat'),
        throwsArgumentError,
      );
      expect(
        () => AppUpdater.resolveDownloadExtension('https://example.com/run.ps1'),
        throwsArgumentError,
      );
    });

    test('checkForUpdate decodes GitHub Releases application/octet-stream JSON', () async {
      final sha = 'a' * 64;
      final dio = Dio()
        ..httpClientAdapter = _CustomAdapter(
          (_) async => ResponseBody.fromString(
            jsonEncode({
              'version': '6.1.0',
              'notes': 'Release notes',
              'platforms': {
                'linux-x86_64': {
                  'url': 'https://github.com/org/repo/releases/download/v6.1.0/QuizRadar-v6.1.0-windows-x64.zip',
                  'sha256': sha,
                },
                'windows-x86_64': {
                  'url': 'https://github.com/org/repo/releases/download/v6.1.0/QuizRadar-v6.1.0-windows-x64.zip',
                  'sha256': sha,
                },
                'android-arm64': {
                  'url': 'https://github.com/org/repo/releases/download/v6.1.0/QuizRadar-v6.1.0-android-arm64.apk',
                  'sha256': sha,
                },
                'macos-arm64': {
                  'url': 'https://github.com/org/repo/releases/download/v6.1.0/QuizRadar-v6.1.0-macos.dmg',
                  'sha256': sha,
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/octet-stream'],
            },
          ),
        );
      final rel = await AppUpdater(dio: dio).checkForUpdate('6.0.0');
      expect(rel, isNotNull);
      expect(rel!.version, '6.1.0');
      expect(rel.sha256Hex, sha);
    });

    test('checkForUpdate maps HTTP 404 to UpdateException(notFound)', () async {
      final dio = Dio()
        ..httpClientAdapter = _CustomAdapter(
          (_) async => ResponseBody.fromString('Not Found', 404),
        );
      await expectLater(
        AppUpdater(dio: dio).checkForUpdate('6.0.0'),
        throwsA(
          isA<UpdateException>()
              .having((e) => e.code, 'code', UpdateErrorCode.notFound)
              .having((e) => e.message, 'message', 'No published release found yet.'),
        ),
      );
    });

    test('downloadVerified preserves .zip extension and validates SHA-256', () async {
      final bodyBytes = Uint8List.fromList(utf8.encode('PK\x03\x04dummy-zip'));
      final goodSha = sha256.convert(bodyBytes).toString();
      final tempDir = await Directory.systemTemp.createTemp('qr_upd_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final dio = Dio()
        ..httpClientAdapter = _CustomAdapter(
          (_) async => ResponseBody.fromBytes(bodyBytes, 200),
        );
      final updater = AppUpdater(dio: dio);

      final okFile = await updater.downloadVerified(
        ReleaseInfo(
          version: '6.1.0',
          notes: 'Fixes',
          downloadUrl: 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v6.1.0/QuizRadar-v6.1.0-windows-x64.zip',
          sha256Hex: goodSha,
        ),
        targetDir: tempDir,
      );
      expect(okFile.path, endsWith('.zip'));
      expect(okFile.existsSync(), isTrue);

      await expectLater(
        updater.downloadVerified(
          const ReleaseInfo(
            version: '6.1.1',
            notes: 'Bad',
            downloadUrl: 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v6.1.1/QuizRadar-v6.1.1-windows-x64.zip',
            sha256Hex:
                '0000000000000000000000000000000000000000000000000000000000000000',
          ),
          targetDir: tempDir,
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.code,
            'code',
            UpdateErrorCode.integrity,
          ),
        ),
      );
    });
  });

  group('UI widgets: adaptive TimetableImport & SettingsUpdatesCard', () {
    testWidgets('phone Share Sheet entry with AiBackendMode.off offers one-tap Read on device', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const stubOcr = _StubOcrService([
        [
          'Course ID Course Name',
          'CSE241 Electronic Design Automation',
          'Sunday From 09:00 to 10:30 C203 CSE241 Lecture',
        ],
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith(
              () => _FakeAppController(
                const AppState(aiBackendMode: AiBackendMode.off),
              ),
            ),
          ],
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.solarDawn),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: FilledButton(
                    onPressed: () => showTimetableImport(
                      ctx,
                      initialBytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
                      initialMimeType: 'image/png',
                      initialFileName: 'timetable.png',
                      ocrService: stubOcr,
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(find.text('Import shared timetable'), findsOneWidget);
      expect(find.text('Read on device'), findsOneWidget);

      await tester.tap(find.text('Read on device'));
      await tester.pumpAndSettle();

      expect(find.text('Read with Offline text reader (Android)'), findsOneWidget);
      expect(find.text('Merge schedule'), findsOneWidget);
    });

    testWidgets('TimetableResultPreview shows + N more slots when > 10 slots', (tester) async {
      final slots = List.generate(
        12,
        (i) => ScheduleSlot(
          id: 's$i',
          courseId: 'CSE241',
          dayIndex: i % 5,
          startTime: '09:00',
          endTime: '10:00',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          home: Scaffold(
            body: SingleChildScrollView(
              child: TimetableResultPreview(
                result: ExtractedTimetableResult(
                  schedule: ScheduleData(
                    courses: const [
                      Course(id: 'CSE241', name: 'Electronic Design Automation'),
                    ],
                    slots: slots,
                  ),
                  droppedRows: 0,
                  modelUsed: 'Offline text reader (Android)',
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('+ 2 more slots'), findsOneWidget);
    });

    testWidgets('SettingsUpdatesCard surfaces 404 cleanly and shows verified zip card', (tester) async {
      final payloadBytes = Uint8List.fromList(utf8.encode('PK\x03\x04zip'));
      final goodSha = sha256.convert(payloadBytes).toString();
      var call = 0;

      final dio = Dio()
        ..httpClientAdapter = _CustomAdapter((opts) async {
          call++;
          if (call == 1) {
            return ResponseBody.fromString('Not Found', 404);
          }
          if (opts.path.endsWith('latest.json')) {
            return ResponseBody.fromString(
              jsonEncode({
                'version': '7.1.0',
                'notes': 'New features',
                'platforms': {
                  'linux-x86_64': {
                    'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0/QuizRadar-v7.1.0-windows-x64.zip',
                    'sha256': goodSha,
                  },
                  'windows-x86_64': {
                    'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0/QuizRadar-v7.1.0-windows-x64.zip',
                    'sha256': goodSha,
                  },
                  'android-arm64': {
                    'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0/QuizRadar-v7.1.0-android-arm64.apk',
                    'sha256': goodSha,
                  },
                  'macos-arm64': {
                    'url': 'https://github.com/TheDragonSoft/QuizRadar/releases/download/v7.1.0/QuizRadar-v7.1.0-macos.dmg',
                    'sha256': goodSha,
                  },
                },
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromBytes(payloadBytes, 200);
        });

      String? lastStatus;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildObservatoryTheme(AppThemeMode.solarDawn),
          home: Scaffold(
            body: SettingsUpdatesCard(
              currentVersion: '7.0.0',
              updater: AppUpdater(dio: dio),
              isDesktopOverride: true,
              onStatus: (s) => lastStatus = s,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(find.text('No published release found yet.'), findsOneWidget);
      expect(lastStatus, 'No published release found yet.');

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(find.text('Release 7.1.0'), findsOneWidget);
      expect(find.text('Download update'), findsOneWidget);
    });
  });

  group('Android release build R8 & ProGuard configuration', () {
    test('build.gradle.kts enables R8 minification and resource shrinking', () {
      final gradleFile = File('android/app/build.gradle.kts');
      expect(gradleFile.existsSync(), isTrue);
      final contents = gradleFile.readAsStringSync();

      expect(contents, contains('isMinifyEnabled = true'));
      expect(contents, contains('isShrinkResources = true'));
      expect(contents, contains('proguard-android-optimize.txt'));
      expect(contents, contains('"proguard-rules.pro"'));
    });

    test('proguard-rules.pro exists with critical keep rules', () {
      final proguardFile = File('android/app/proguard-rules.pro');
      expect(proguardFile.existsSync(), isTrue);
      final rules = proguardFile.readAsStringSync();

      expect(rules, contains('-keep class com.quizradar.app.**'));
      expect(rules, contains('-keep class io.flutter.app.**'));
      expect(rules, contains('-keep class io.flutter.plugin.**'));
      expect(rules, contains('-keep class io.flutter.util.**'));
      expect(rules, contains('-keep class io.flutter.view.**'));
      expect(rules, contains('-keep class com.google.mlkit.**'));
      expect(rules, contains('-keep class com.google.android.gms.**'));
      expect(rules, contains('-keep class com.dexterous.**'));
      expect(rules, contains('-keep class androidx.security.crypto.**'));
      expect(rules, contains('-keep class com.google.crypto.tink.**'));
      expect(rules, contains('-keep class com.tekartik.sqflite.**'));
    });
  });
}
