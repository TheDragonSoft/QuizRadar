import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quizradar/core/ai/local_parser_service.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/plan/event_time_classifier.dart';

class _FakeLocalParserDriver implements LocalParserDriver {
  _FakeLocalParserDriver({this.responseJson = '{}', this.shouldThrow = false});

  final Map<String, String> installed = {};
  final String responseJson;
  final bool shouldThrow;
  int generateCalls = 0;
  int onDeviceCalls = 0;
  String? lastSystemPrompt;
  String? lastUserPrompt;
  String? lastModelName;
  String? lastModelPath;
  bool disposed = false;

  @override
  Future<Map<String, String>> listInstalledFiles() async => Map.of(installed);

  @override
  Future<String> downloadModel(
    LocalParserModel model, {
    required String downloadUrl,
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    onProgress?.call(100);
    final path = '/tmp/${model.filename}';
    installed[model.filename] = path;
    return path;
  }

  @override
  Future<String> importLocalFile(
    LocalParserModel model,
    String sourcePath,
  ) async {
    final path = '/tmp/${model.filename}';
    installed[model.filename] = path;
    return path;
  }

  @override
  Future<void> deleteModel(LocalParserModel model) async {
    installed.remove(model.filename);
  }

  @override
  Future<String> generateJsonFromGguf({
    required String modelPath,
    required String systemPrompt,
    required String userPrompt,
  }) async {
    onDeviceCalls++;
    lastModelPath = modelPath;
    lastSystemPrompt = systemPrompt;
    lastUserPrompt = userPrompt;
    if (shouldThrow) throw StateError('On-device runtime failed');
    return responseJson;
  }

  @override
  Future<String> generateJson({
    required String systemPrompt,
    required String userPrompt,
    required String baseUrl,
    required String modelName,
  }) async {
    generateCalls++;
    lastSystemPrompt = systemPrompt;
    lastUserPrompt = userPrompt;
    lastModelName = modelName;
    if (shouldThrow) throw StateError('Local server offline');
    return responseJson;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  const sampleSchedule = ScheduleData(
    semester: 'Spring 2027',
    courses: [
      Course(
        id: 'CSE252',
        name: 'Computer Architecture',
        aliases: ['CA'],
        studentSection: 'Group B',
        instructorEmail: 'tarek@eng.uni.edu',
      ),
      Course(
        id: 'CS312',
        name: 'Software Engineering',
        aliases: ['SWE'],
      ),
    ],
    slots: [
      ScheduleSlot(
        id: 's1',
        courseId: 'CS312',
        dayIndex: 2,
        startTime: '14:00',
        endTime: '16:00',
        room: 'Lab 2',
        slotType: 'Lab',
        group: 'Group B',
      ),
    ],
  );

  group('LocalParserService 3-tier GGUF catalog & checksum verification', () {
    test('exposes Compact 0.5B, Balanced 1.5B, and Pro 3B tiers with lookup', () {
      expect(LocalParserService.curatedModels.length, 3);
      expect(
        LocalParserService.curatedModels.map((m) => m.tier.code).toList(),
        ['0.5b', '1.5b', '3b'],
      );
      expect(LocalParserService.modelById('0.5b').id, 'quizradar-event-parser-0.5b');
      expect(LocalParserService.modelById('quizradar-parser-3b').tier, LocalParserTier.pro3b);
      expect(LocalParserService.modelById('unknown').id, LocalParserService.defaultModelId);
    });

    test('LiveLocalParserDriver verifies SHA-256 on import and rejects mismatch', () async {
      final tmp = await Directory.systemTemp.createTemp('qr_gguf_test_');
      try {
        final modelsDir = Directory(p.join(tmp.path, 'models'));
        final srcFile = File(p.join(tmp.path, 'sample.gguf'));
        final bytes = utf8.encode('GGUF_FAKE_WEIGHTS_V1');
        await srcFile.writeAsBytes(bytes);
        final goodHash = sha256.convert(bytes).toString();

        final driver = LiveLocalParserDriver(modelsDirProvider: () async => modelsDir);
        final goodModel = LocalParserModel(
          id: 'test-model',
          tier: LocalParserTier.compact05b,
          name: 'Test 0.5B',
          filename: 'test-0.5b.gguf',
          ollamaModelTag: 'test-0.5b',
          sizeLabel: '1 KB',
          ramHint: '~10 MB',
          tag: 'Test',
          summary: 'Test',
          expectedSha256: goodHash,
        );

        final installedPath = await driver.importLocalFile(goodModel, srcFile.path);
        expect(File(installedPath).existsSync(), isTrue);
        final files = await driver.listInstalledFiles();
        expect(files.containsKey('test-0.5b.gguf'), isTrue);

        final badModel = LocalParserModel(
          id: 'test-model-bad',
          tier: LocalParserTier.compact05b,
          name: 'Test Bad',
          filename: 'test-bad.gguf',
          ollamaModelTag: 'test-bad',
          sizeLabel: '1 KB',
          ramHint: '~10 MB',
          tag: 'Test',
          summary: 'Test',
          expectedSha256: '0' * 64,
        );
        await expectLater(
          driver.importLocalFile(badModel, srcFile.path),
          throwsA(isA<ChecksumMismatchException>()),
        );

        await driver.deleteModel(goodModel);
        expect((await driver.listInstalledFiles()).isEmpty, isTrue);
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('event_parser_json Honesty Doctrine & Python corpus parity', () {
    test('enforces INV-01 (no TBA/null fabrication) and INV-02 (provenance)', () {
      const raw = '''
```json
{
  "courses": [{"id": "CSE252", "name": "Computer Architecture"}],
  "slots": [
    {"courseId": "CSE252", "dayIndex": 1, "startTime": "14:00", "endTime": "15:30", "room": "D113 O", "slotType": "Lecture", "group": "A", "weekParity": "every"},
    {"courseId": "CSE252", "dayIndex": 1, "startTime": "15:00", "endTime": "14:00", "room": "BAD", "slotType": "Lecture", "group": null, "weekParity": "every"}
  ],
  "assessments": [
    {"courseId": "CS312", "title": "Quiz 4", "type": "classQuiz", "dateIso": null, "startTime": "09:00", "endTime": "10:00", "room": "TBA", "timeKind": "undated", "provenanceNote": ""},
    {"courseId": "CS312", "title": "Invalid Feb 30", "type": "classQuiz", "dateIso": "2027-02-30", "startTime": null, "endTime": null, "room": null, "timeKind": "timeTba", "provenanceNote": "Bad date"},
    {"courseId": "CS312", "title": "Sheet 3", "type": "assignment", "dateIso": "2027-03-20", "startTime": "23:59", "endTime": null, "room": null, "timeKind": "dayDeadline", "provenanceNote": "Explicit Moodle cutoff"}
  ],
  "scheduleExceptions": [
    {"courseId": "CS312", "slotType": "Lab", "dateIso": "2027-03-16", "kind": "roomChanged", "newRoom": "C105", "newStartTime": null, "newEndTime": null, "provenanceNote": "TA moved lab to C105"}
  ]
}
```
''';
      final parsed = parseEventParserJson(raw, knownSchedule: sampleSchedule);
      expect(parsed.courses.length, 1);
      expect(parsed.slots.length, 1);
      expect(parsed.droppedItems, 2); // reversed slot + Feb 30 assessment
      expect(parsed.assessments.length, 2);

      final undated = parsed.assessments.first;
      expect(undated.dateIso, isNull);
      expect(undated.startTime, isNull); // INV-01: cannot have time when undated
      expect(undated.room, isNull); // INV-01: TBA stripped to null
      expect(undated.satisfiesProvenanceInvariant, isTrue); // INV-02
      expect(classifyAssessmentTime(undated), EventTimeKind.undated);

      final sheet = parsed.assessments.last;
      expect(sheet.courseName, 'Software Engineering');
      expect(classifyAssessmentTime(sheet), EventTimeKind.dayDeadline);

      expect(parsed.proposals.length, 1);
      expect(parsed.proposals.single.slotId, 's1');
      expect(parsed.proposals.single.newRoom, 'C105');
    });

    test('round-trips ml/event_parser/data/test.jsonl labels with 0 drops', () {
      final file = File('ml/event_parser/data/test.jsonl');
      if (!file.existsSync()) return;
      final lines = file
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .take(40)
          .toList();
      expect(lines.length, greaterThanOrEqualTo(20));
      for (final line in lines) {
        final rec = jsonDecode(line) as Map<String, dynamic>;
        final msgs = rec['messages'] as List<dynamic>;
        final goldJson = (msgs[2] as Map<String, dynamic>)['content'] as String;
        final parsed = parseEventParserJson(goldJson);
        expect(parsed.droppedItems, 0, reason: 'Dropped item on ${rec['id']}');
      }
    });
  });

  group('Deterministic-first OCR escalation', () {
    test('skips LLM call when deterministic OCR has high confidence', () async {
      final driver = _FakeLocalParserDriver();
      final service = LocalParserService(driver: driver);
      final res = await service.parseOrRepairOcrPasses(
        const [
          [
            'CSE252 Computer Architecture',
            'Sunday 08:30 to 10:00 CSE252 G202 B Lecture A',
          ],
        ],
        knownSchedule: sampleSchedule,
      );
      expect(driver.generateCalls, 0);
      expect(res.schedule.slots.length, 1);
      expect(res.schedule.slots.single.room, 'G202 B');
    });

    test('escalates to on-device GGUF parser on noisy OCR and injects known_courses', () async {
      const repairedJson =
          '{"courses":[{"id":"CSE252","name":"Computer Architecture"}],'
          '"slots":[{"courseId":"CSE252","dayIndex":1,"startTime":"14:00",'
          '"endTime":"15:30","room":"D113 O","slotType":"Lecture","group":"A",'
          '"weekParity":"every"}],"assessments":[],"scheduleExceptions":[]}';
      final driver = _FakeLocalParserDriver(responseJson: repairedJson);
      driver.installed['quizradar-event-parser-3b-q4_k_m.gguf'] =
          '/models/quizradar-event-parser-3b-q4_k_m.gguf';
      final service = LocalParserService(driver: driver);

      final res = await service.parseOrRepairOcrPasses(
        const [
          ['Mon&y 14:00 to 1 S:30 CSE2S2 01130 Lecture A'],
        ],
        knownSchedule: sampleSchedule,
        modelId: '3b',
      );
      expect(driver.onDeviceCalls, 1);
      expect(driver.generateCalls, 0);
      expect(driver.lastModelPath, '/models/quizradar-event-parser-3b-q4_k_m.gguf');
      expect(driver.lastUserPrompt, contains('CSE252'));
      expect(res.schedule.slots.length, 1);
      expect(res.schedule.slots.single.courseId, 'CSE252');
      expect(res.schedule.slots.single.room, 'D113 O');
      expect(res.modelUsed, contains('QuizRadar Parser 3B'));
    });

    test('parseText fails clearly when no GGUF is downloaded in on-device mode', () async {
      final service = LocalParserService(driver: _FakeLocalParserDriver());
      await expectLater(
        () => service.parseText(rawText: 'Quiz 2 on Thursday in Hall 3'),
        throwsA(isA<StateError>()),
      );
    });

    test('LiveLocalParserDriver rejects non-HTTPS or credentialed download URLs', () async {
      final driver = LiveLocalParserDriver();
      final model = LocalParserService.curatedModels.first;
      await expectLater(
        () => driver.downloadModel(model, downloadUrl: 'http://example.com/a.gguf'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        () => driver.downloadModel(model, downloadUrl: 'https://user:pass@example.com/a.gguf'),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        parseEventParserJson('{"courses":[{"id":"CS101","name":"Intro"}],"slots":[],"assessments":[],"scheduleExceptions":[]}').hasActionableItems,
        isFalse,
      );
    });

    test('falls back safely to deterministic draft if local server is offline', () async {
      final driver = _FakeLocalParserDriver(shouldThrow: true);
      final service = LocalParserService(driver: driver);
      final res = await service.parseOrRepairOcrPasses(
        const [
          [
            'CSE252 Computer Architecture',
            'Monday 09:00 to 10:30 CSE252 Lecture',
          ],
        ],
        preferOnDevice: false,
      );
      expect(driver.generateCalls, 1);
      expect(res.schedule.slots.length, 1);
      expect(res.schedule.slots.single.room, isNull);
    });
  });
}
