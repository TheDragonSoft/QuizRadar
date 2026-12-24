import 'package:dio/dio.dart' hide CancelToken;
import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:quizradar/core/ai/edge_ai_service.dart';
import 'package:quizradar/core/ai/timetable_ocr_parser.dart';
import 'package:quizradar/core/ai/vision_extractor.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/google_oauth.dart';
import 'package:quizradar/platform/notifications.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeEdgeDriver implements EdgeAiDriver {
  final Map<String, EdgeDriverInstallation> installs = {};
  String rawOutput = '{}';
  bool initialized = false;
  int generateCalls = 0;

  @override
  Future<void> initialize() async {
    initialized = true;
  }

  @override
  Future<List<EdgeDriverInstallation>> listInstallations() async =>
      installs.values.toList();

  @override
  Future<void> installVariant(
    LiteRtLmVariant variant, {
    void Function(int percent)? onProgress,
    CancelToken? cancelToken,
  }) async {
    onProgress?.call(25);
    onProgress?.call(100);
    for (final k in installs.keys.toList()) {
      final prev = installs[k]!;
      installs[k] = EdgeDriverInstallation(
        installationId: prev.installationId,
        catalogVariant: prev.catalogVariant,
        isActive: false,
        isInstalled: prev.isInstalled,
      );
    }
    final id = 'inst_${variant.id}';
    installs[id] = EdgeDriverInstallation(
      installationId: id,
      catalogVariant: variant.id,
      isActive: true,
      isInstalled: true,
    );
  }

  @override
  Future<void> activateInstallation(String installationId) async {
    for (final k in installs.keys.toList()) {
      final prev = installs[k]!;
      installs[k] = EdgeDriverInstallation(
        installationId: prev.installationId,
        catalogVariant: prev.catalogVariant,
        isActive: k == installationId,
        isInstalled: prev.isInstalled,
      );
    }
  }

  @override
  Future<void> uninstallInstallation(String installationId) async {
    installs.remove(installationId);
  }

  @override
  Future<String> generateFromImage({
    required LiteRtLmVariant variant,
    required Uint8List imageBytes,
    required String prompt,
  }) async {
    generateCalls++;
    return rawOutput;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android native Google OAuth PKCE', () {
    test('uses single-slash custom scheme redirect URI and public client ID', () {
      expect(
        GoogleOAuthClient.androidRedirectUri,
        'com.quizradar.app:/oauth/google',
      );
      expect(
        GoogleOAuthClient.defaultAndroidClientId,
        endsWith('.apps.googleusercontent.com'),
      );
    });

    test('extractAuthCodeFromCallback validates state, errors, and code', () {
      expect(
        () => GoogleOAuthClient.extractAuthCodeFromCallback(
          Uri.parse('com.quizradar.app:/oauth/google?code=abc&state=wrong'),
          expectedState: 'expected123',
        ),
        throwsStateError,
      );
      expect(
        () => GoogleOAuthClient.extractAuthCodeFromCallback(
          Uri.parse(
            'com.quizradar.app:/oauth/google?error=access_denied&state=expected123',
          ),
          expectedState: 'expected123',
        ),
        throwsStateError,
      );
      expect(
        () => GoogleOAuthClient.extractAuthCodeFromCallback(
          Uri.parse('com.quizradar.app:/oauth/google?state=expected123'),
          expectedState: 'expected123',
        ),
        throwsStateError,
      );
      final code = GoogleOAuthClient.extractAuthCodeFromCallback(
        Uri.parse('com.quizradar.app:/oauth/google?code=ok_code&state=expected123'),
        expectedState: 'expected123',
      );
      expect(code, 'ok_code');
    });

    test('signInAndroidCustomScheme exchanges PKCE code without client_secret', () async {
      const channel = MethodChannel('test.quizradar.oauth');
      final pkce = GoogleOAuthClient.generatePkce();
      String? launchedUrl;
      Map<String, dynamic>? tokenBody;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'launchAndAwaitRedirect');
            final args = Map<String, dynamic>.from(call.arguments as Map);
            launchedUrl = args['authUrl'] as String;
            expect(args['scheme'], 'com.quizradar.app');
            return 'com.quizradar.app:/oauth/google?code=auth_42&state=${pkce.state}';
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          tokenBody = Map<String, dynamic>.from(options.data as Map);
          return ResponseBody.fromString(
            '{"access_token":"at_android","refresh_token":"rt_android","expires_in":3600}',
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      final client = GoogleOAuthClient(dio: dio, androidChannel: channel);
      final tokens = await client.signInAndroidCustomScheme(
        clientId: GoogleOAuthClient.defaultAndroidClientId,
        pkceOverride: pkce,
      );

      expect(launchedUrl, isNotNull);
      final authUri = Uri.parse(launchedUrl!);
      expect(authUri.queryParameters['redirect_uri'], 'com.quizradar.app:/oauth/google');
      expect(authUri.queryParameters['code_challenge_method'], 'S256');
      expect(authUri.queryParameters['state'], pkce.state);

      expect(tokenBody?['code'], 'auth_42');
      expect(tokenBody?['code_verifier'], pkce.verifier);
      expect(tokenBody?['redirect_uri'], 'com.quizradar.app:/oauth/google');
      expect(tokenBody?.containsKey('client_secret'), isFalse);
      expect(tokens.accessToken, 'at_android');
      expect(tokens.refreshToken, 'rt_android');
    });

    test('signInAndroidCustomScheme surfaces cancellation cleanly', () async {
      const channel = MethodChannel('test.quizradar.oauth.cancel');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(
              code: 'CANCELLED',
              message: 'Google sign-in was cancelled.',
            );
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final client = GoogleOAuthClient(androidChannel: channel);
      await expectLater(
        client.signInAndroidCustomScheme(
          clientId: GoogleOAuthClient.defaultAndroidClientId,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('On-Device Edge AI (LiteRT-LM)', () {
    test('curated vision models are ungated and support images', () {
      expect(EdgeAiService.curatedModels.length, 3);
      for (final m in EdgeAiService.curatedModels) {
        expect(m.variant.supportsImage, isTrue);
        expect(m.variant.file.gated, isFalse);
        expect(m.variant.file.sha256, isNotEmpty);
      }
      expect(EdgeAiService.modelById(null).id, EdgeAiService.defaultModelId);
    });

    test('rejects PDF mime types and uninstalled models honestly', () async {
      final driver = _FakeEdgeDriver();
      final service = EdgeAiService(driver: driver);
      final extractor = VisionExtractor(edgeAi: service);

      await expectLater(
        extractor.extractTimetable(
          bytes: Uint8List.fromList([1, 2, 3]),
          mimeType: 'application/pdf',
          mode: AiBackendMode.onDeviceEdge,
        ),
        throwsA(isA<ArgumentError>()),
      );

      await expectLater(
        extractor.extractTimetable(
          bytes: Uint8List.fromList([1, 2, 3]),
          mimeType: 'image/png',
          mode: AiBackendMode.onDeviceEdge,
        ),
        throwsA(
          isA<TimetableExtractionException>().having(
            (e) => e.code,
            'code',
            'no_vision_model',
          ),
        ),
      );
    });

    test('downloads, activates, and extracts validated timetable JSON', () async {
      final driver = _FakeEdgeDriver()
        ..rawOutput = '''
Here is the extracted schedule:
```json
{
  "semester": "Fall 2026",
  "courses": [
    {"id": "CSE252", "name": "Embedded Systems Design"},
    {"id": "", "name": "Broken Row"}
  ],
  "slots": [
    {"id": "s1", "courseId": "CSE252", "dayIndex": 1, "startTime": "09:00", "endTime": "10:30", "room": "B102"},
    {"id": "bad", "courseId": "CSE252", "dayIndex": 9, "startTime": "99:00", "endTime": "10:30"}
  ]
}
```
''';
      final service = EdgeAiService(driver: driver);
      final model = EdgeAiService.curatedModels.first;
      final progress = <int>[];
      await service.downloadAndActivate(model, onProgress: progress.add);
      expect(progress, [25, 100]);

      final states = await service.listModelStates();
      expect(states.first.installed, isTrue);
      expect(states.first.active, isTrue);

      final extractor = VisionExtractor(edgeAi: service);
      final res = await extractor.extractTimetable(
        bytes: Uint8List.fromList([137, 80, 78, 71]),
        mimeType: 'image/png',
        mode: AiBackendMode.onDeviceEdge,
        edgeModelId: model.id,
      );

      expect(driver.generateCalls, 1);
      expect(res.modelUsed.toLowerCase(), contains('on-device'));
      expect(res.schedule.courses.length, 1);
      expect(res.schedule.slots.length, 1);
      expect(res.droppedRows, 2);
    });

    test('repairs stray keyless strings, 1-digit times, day names, and empty optionals', () {
      const messy =
          '{"HONESTY RULES (strict):", "semester": "", '
          '"courses": [{"id": "CS201", "name": "Algorithms"},], '
          '"slots": [{"courseId": "CS201", "dayIndex": "Monday", '
          '"startTime": "9:00", "endTime": "10:30", "room": "", "slotType": "Lecture",}]}';

      final res = VisionExtractor.parseTimetableJson(messy, 'LFM2.5-VL 450M');
      expect(res.schedule.semester, isNull);
      expect(res.schedule.courses.single.id, 'CS201');
      final slot = res.schedule.slots.single;
      expect(slot.dayIndex, 1);
      expect(slot.startTime, '09:00');
      expect(slot.endTime, '10:30');
      expect(slot.room, isNull);
      expect(slot.slotType, 'Lecture');
    });

    test('recovers complete courses and slots from truncated JSON output', () {
      const truncated =
          '{"semester": "Fall 2026", '
          '"courses": [{"id": "CSE252", "name": "Embedded Systems"}], '
          '"slots": ['
          '{"courseId": "CSE252", "dayIndex": 0, "startTime": "09:00", "endTime": "10:30", "room": "B102"}, '
          '{"courseId": "CSE252", "dayIndex": 2, "startTi';

      final res = VisionExtractor.parseTimetableJson(truncated, 'LFM2.5-VL 450M');
      expect(res.schedule.semester, 'Fall 2026');
      expect(res.schedule.courses.single.id, 'CSE252');
      expect(res.schedule.slots.length, 1);
      expect(res.schedule.slots.single.startTime, '09:00');
      expect(res.schedule.slots.single.room, 'B102');
    });

    test('TimetableOcrParser parses real 3x Windows OCR output from MSA timetable', () {
      const realOcrRows = [
        'Course ID Course Name',
        'CSE241 Electronic Design Automation',
        'CSE252 Embedded Systems Design',
        'CSE261 Algorithms and Data Structures',
        'CSE262 Software Engineering',
        'CSE263 Machine Learning and Pattern Recognition',
        'GSE211 Mathematical Analysis and Numerical Methods',
        'ROOM Cane iD Croto type Groao No',
        'Sunday From 08:00 to 09:00 C212 0 GSE211 c',
        'Sunday From 09.00 to 10.00 C2120 GSE211 c',
        'Sunday From 11:00 to 1230 0203 0 CSE252',
        'Sunday From 14:00 to 15:30 0202 0 CSE241',
        'From 08:00 to 0900 D1130 CSE262',
        'Monday From 09:00 to 10:30 D1130 CSE262 Lecti.re B',
        "Mon&y 11:30 to 13:00 L1020 CSE241 Lect'.re B",
        'From 13:00 to 14:00 C203 0 CSE263',
        '14:00 to IS:30 CSE263',
        '1600 to 17.00 0322 B CSE262 Tutorial',
        'Tuesday from 13:00 to 14:00 G202 B GSE211 Tutorial c',
        'Tuesday From 14:00 to 15:00 G202 B GSE211 Tutorial c',
        'Wednesday to 09:30 CSE263',
        'Wednesday from 09:30 to 11:00 0202 0 CSE261',
        'Wednesday from 1100 to 12:30 0202 0 CSE261',
        'Wednesday From 14:00 to 15:30 0114 0 CSE261',
        'Wednesday from 16.00 to 17.00 L1020 CSE2S2 Tutorial',
        'Thursday from 11:00t01200 L1020 CSE2S2 c',
        'Thursday 12:00 to 13.00 L1020 CSE2S2 Lectl.re c',
        'Thursday CSE261 Tutorial c',
      ];

      final res = TimetableOcrParser.parseRows(realOcrRows);
      expect(res.schedule.courses.length, 6);
      expect(
        res.schedule.courses.map((c) => c.id),
        containsAll(['CSE241', 'CSE252', 'CSE261', 'CSE262', 'CSE263', 'GSE211']),
      );
      // 18 complete rows parsed cleanly; 2 rows missing start/end time dropped honestly!
      expect(res.schedule.slots.length, 18);
      expect(res.droppedRows, 2);

      // Verify fuzzy OCR normalization against legend (CSE2S2 -> CSE252) & day carry-forward!
      final mondaySlots =
          res.schedule.slots.where((s) => s.dayIndex == 1).toList();
      expect(mondaySlots.length, 6);
      expect(mondaySlots.first.courseId, 'CSE262');
      expect(mondaySlots.first.startTime, '08:00');
      expect(mondaySlots.first.endTime, '09:00');
      expect(mondaySlots.first.room, 'D113 O');

      final thuSlots =
          res.schedule.slots.where((s) => s.dayIndex == 4).toList();
      expect(thuSlots.length, 2);
      expect(thuSlots.every((s) => s.courseId == 'CSE252'), isTrue);
      expect(thuSlots.first.startTime, '11:00');
      expect(thuSlots.first.endTime, '12:00');
    });

    test('TimetableOcrParser.parseMultiPass recovers 20/20 exact slots from 3x + 4x contrast passes', () {
      const pass3x = [
        'Course ID Course Name',
        'CSE241 Electronic Design Automation',
        'CSE252 Embedded Systems Design',
        'CSE261 Algorithms and Data Structures',
        'CSE262 Software Engineering',
        'CSE263 Machine Learning and Pattern Recognition',
        'GSE211 Mathematical Analysis and Numerical Methods',
        'ROOM Cane iD Croto type Groao No',
        'Sunday From 08:00 to 09:00 C212 0 GSE211 c',
        'Sunday From 09.00 to 10.00 C2120 GSE211 c',
        'Sunday From 11:00 to 1230 0203 0 CSE252',
        'Sunday From 14:00 to 15:30 0202 0 CSE241',
        'From 08:00 to 0900 D1130 CSE262',
        'Monday From 09:00 to 10:30 D1130 CSE262 Lecti.re B',
        "Mon&y 11:30 to 13:00 L1020 CSE241 Lect'.re B",
        'From 13:00 to 14:00 C203 0 CSE263',
        '14:00 to IS:30 CSE263',
        '1600 to 17.00 0322 B CSE262 Tutorial',
        'Tuesday from 13:00 to 14:00 G202 B GSE211 Tutorial c',
        'Tuesday From 14:00 to 15:00 G202 B GSE211 Tutorial c',
        'Wednesday to 09:30 CSE263',
        'Wednesday from 09:30 to 11:00 0202 0 CSE261',
        'Wednesday from 1100 to 12:30 0202 0 CSE261',
        'Wednesday From 14:00 to 15:30 0114 0 CSE261',
        'Wednesday from 16.00 to 17.00 L1020 CSE2S2 Tutorial',
        'Thursday from 11:00t01200 L1020 CSE2S2 c',
        'Thursday 12:00 to 13.00 L1020 CSE2S2 Lectl.re c',
        'Thursday CSE261 Tutorial c',
      ];
      const pass4xContrast = [
        'Course ID Course Name',
        'CSE241 Electronic Design Automation',
        'CSE252 Embedded Systems Design',
        'CSE261 Algorithms and Data Structures',
        'CSE262 Software Engineering',
        'CSE263 Machine Learning and Pattern Recognition',
        'GSE211 Mathematical Analysis and Numerical Methods',
        'Care ID Tne No',
        'Sunday grom 08:00 to 09.00 C2120 GSE211 c',
        'Sunday from 09:00 to 10:00 C2120 GSE211 Lecture c',
        'Sunday From 11:00 to 12:30 0203 0 CSE252',
        'Sunday From 1400 to 1 S:30 0202 0 CSE241 Lab',
        'Monday From 08:00 to 09:00 D1130 CSE262',
        'Monday From 09 00 to 1030 01130 CSE262 Lecture',
        "Monday Rom 11:30 to 13.00 CSE241 Lect're",
        'Monday grom 13:00 to 14:00 C203 0 CSE263 Lecture',
        'Monday from 14:00 to 15:30 C203 0 CSE263',
        'Monday from 16:00 to 17.00 0322B CSE262 Tutorial',
        'Tuesday Bom 13:00 to 14:00 G202 B GSE211 Tutorial c',
        'Tuesday grom 14.00 to 1 S:OO C202 B GSE211 Tutorial c',
        'Wednesday from 08:00 to 09:30 0203 0 CSE263 Lab',
        'Wednesday From 0930 to 11:00 0202 0 CSE261',
        'Wednesday 1230 0202 0 CSE261 Lab',
        'Wednesday from 14:00 to IS:30 DI 140 CSE261 Lecture',
        'Wednesday from 16:00 1700 L1020 CSE2S2 Tutorial',
        'Thursday From 11:00 to 12:00 L1020 CSE252 Lecture c',
        'Thursday grom 12:00 to 13:00 L1020 CSE2S2 Lect.re c',
        'Thursday from 14:00 to 1 S:OO D222 0 CSE261 Tutorial c',
      ];

      final res = TimetableOcrParser.parseMultiPass([pass3x, pass4xContrast]);
      expect(res.schedule.courses.length, 6);
      expect(res.schedule.slots.length, 20);
      expect(res.droppedRows, 0);
      // Every single slot has a non-null room recovered across the two passes!
      expect(res.schedule.slots.every((s) => s.room != null && s.room!.isNotEmpty), isTrue);

      // Verify both previously dropped rows are now recovered cleanly!
      final wedLab = res.schedule.slots.firstWhere(
        (s) => s.dayIndex == 3 && s.courseId == 'CSE263',
      );
      expect(wedLab.startTime, '08:00');
      expect(wedLab.endTime, '09:30');
      expect(wedLab.room, 'D203 O');
      expect(wedLab.slotType, 'Lab');

      final thuTut = res.schedule.slots.firstWhere(
        (s) => s.dayIndex == 4 && s.courseId == 'CSE261',
      );
      expect(thuTut.startTime, '14:00');
      expect(thuTut.endTime, '15:00');
      expect(thuTut.room, 'D222 O');
      expect(thuTut.slotType, 'Tutorial');

      // Every parsed course automatically receives a distinct subject color!
      final uniqueColors =
          res.schedule.courses.map((c) => c.colorHex.toUpperCase()).toSet();
      expect(uniqueColors.length, 6);
    });
  });

  group('Local Notifications planner', () {
    test('schedules 24h & 2h reminders for timed exams and never fabricates time', () {
      final now = DateTime(2026, 12, 20, 10, 0);
      final items = [
        // Timed upcoming exam -> both 24h and 2h reminders
        const Assessment(
          id: 'a1',
          courseId: 'CSE252',
          title: 'Midterm Exam',
          type: AssessmentType.midtermExam,
          source: AssessmentSource.moodle,
          dateIso: '2026-12-23',
          startTime: '14:00',
          room: 'C203',
        ),
        // Untimed upcoming assignment -> 24h only, no fabricated hour
        const Assessment(
          id: 'a2',
          courseId: 'CSE263',
          title: 'Lab Report',
          type: AssessmentType.assignment,
          source: AssessmentSource.moodle,
          dateIso: '2026-12-24',
        ),
        // Already submitted -> skipped
        const Assessment(
          id: 'a3',
          courseId: 'CSE252',
          title: 'Done Quiz',
          type: AssessmentType.classQuiz,
          source: AssessmentSource.moodle,
          dateIso: '2026-12-23',
          startTime: '10:00',
          submissionStatus: SubmissionStatus.submitted,
        ),
        // Undated -> skipped
        const Assessment(
          id: 'a4',
          courseId: 'CSE354',
          title: 'TBA Project',
          type: AssessmentType.assignment,
          source: AssessmentSource.manual,
        ),
      ];

      final scheduled = NotificationService.buildExamReminders(
        items,
        nowLocal: now,
      );
      expect(scheduled.length, 4);
      // Sorted chronologically by fire time:
      // 0: a1 (48h before Dec 23 14:00 = Dec 21 14:00 — Midterm 48h tier)
      // 1: a1 (24h before Dec 23 14:00 = Dec 22 14:00)
      // 2: a2 (24h before Dec 24 09:00 = Dec 23 09:00)
      // 3: a1 (2h before Dec 23 14:00 = Dec 23 12:00)
      expect(scheduled[0].assessmentId, 'a1');
      expect(scheduled[0].body, 'In 2 days at 14:00 · Room C203');
      expect(scheduled[1].assessmentId, 'a1');
      expect(scheduled[1].body, 'Tomorrow at 14:00 · Room C203');
      expect(scheduled[2].assessmentId, 'a2');
      expect(scheduled[2].body, 'Tomorrow');
      expect(scheduled[3].assessmentId, 'a1');
      expect(scheduled[3].title, 'In 2 hours · CSE252');
      for (final r in scheduled) {
        expect(r.id, inInclusiveRange(10000, 19999));
      }
    });

    test('formatChangeAlert formats single and batched updates cleanly', () {
      final one = NotificationService.formatChangeAlert([
        const ChangeEvent(
          id: 'c1',
          kind: ChangeKind.gradeAdded,
          courseId: 'CSE252',
          title: 'Grade posted',
          summary: 'Assignment 2: 8.5 / 10',
          detectedAtIso: '2026-12-23T12:00:00Z',
        ),
      ]);
      expect(one.$1, 'CSE252 · Grade posted');
      expect(one.$2, 'Assignment 2: 8.5 / 10');

      final many = NotificationService.formatChangeAlert([
        const ChangeEvent(
          id: 'c1',
          kind: ChangeKind.gradeAdded,
          title: 'Grade posted',
          summary: '8.5/10',
          detectedAtIso: '2026-12-23T12:00:00Z',
        ),
        const ChangeEvent(
          id: 'c2',
          kind: ChangeKind.deadlineExtended,
          title: 'Deadline shifted',
          summary: 'Moved to Friday',
          detectedAtIso: '2026-12-23T12:00:00Z',
        ),
        const ChangeEvent(
          id: 'c3',
          kind: ChangeKind.professorEmail,
          title: 'New email',
          summary: 'Room change',
          detectedAtIso: '2026-12-23T12:00:00Z',
        ),
      ]);
      expect(many.$1, '3 new QuizRadar updates');
      expect(many.$2, '3 updates — 1 grade posted, 1 deadline update, 1 announcement');
    });
  });

  group('Subject color palette assignment', () {
    test('handles single course, custom colors, mixed defaults, and 11+ wraparound', () {
      const single = [Course(id: 'CSE241', name: 'EDA')];
      expect(assignDistinctCourseColors(single).single.colorHex, kDefaultCourseColorHex);

      const allCustom = [
        Course(id: 'A', name: 'A', colorHex: '#7C3AED'),
        Course(id: 'B', name: 'B', colorHex: '#059669'),
      ];
      final kept = assignDistinctCourseColors(allCustom);
      expect(kept.map((c) => c.colorHex).toList(), ['#7C3AED', '#059669']);

      const mixed = [
        Course(id: 'C1', name: 'Custom Rose', colorHex: '#E11D48'),
        Course(id: 'C2', name: 'Default 1'),
        Course(id: 'C3', name: 'Default 2'),
      ];
      final resMixed = assignDistinctCourseColors(mixed);
      expect(resMixed[0].colorHex, '#E11D48');
      expect(resMixed.map((c) => c.colorHex.toUpperCase()).toSet().length, 3);

      final twelve = List.generate(
        12,
        (i) => Course(id: 'SUB${i.toString().padLeft(2, '0')}', name: 'Subject $i'),
      );
      final resTwelve = assignDistinctCourseColors(twelve);
      expect(resTwelve.length, 12);
      expect(
        resTwelve.map((c) => c.colorHex.toUpperCase()).toSet().length,
        kCourseColorPalette.length,
      );
    });
  });
}
