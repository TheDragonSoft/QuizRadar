import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';

class _ScreenshotSecrets extends SecureSecretStore {
  _ScreenshotSecrets({this.moodleToken});
  final String? moodleToken;
  @override Future<String?> readMoodleToken() async => moodleToken;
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

Future<void> _loadRealFonts() async {
  Future<void> loadFont(String family, String path) async {
    final file = File(path);
    expect(file.existsSync(), isTrue, reason: 'Font file missing: $path');
    final bytes = file.readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await loadFont('PlusJakartaSans', 'assets/fonts/PlusJakartaSans-Variable.ttf');
  await loadFont('JetBrainsMono', 'assets/fonts/JetBrainsMono-Variable.ttf');

  final envRoot = Platform.environment['FLUTTER_ROOT'];
  final home = Platform.environment['HOME'] ?? '';
  final matPaths = [
    if (envRoot != null && envRoot.isNotEmpty)
      '$envRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    if (home.isNotEmpty)
      '$home/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  final matFile = matPaths.map(File.new).firstWhere(
    (f) => f.existsSync(),
    orElse: () => File(matPaths.first),
  );
  expect(matFile.existsSync(), isTrue, reason: 'MaterialIcons-Regular.otf missing');
  final matBytes = matFile.readAsBytesSync();
  final matLoader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.view(matBytes.buffer)));
  await matLoader.load();
}

Future<InMemoryStore> _seedPopulatedStore(AppThemeMode mode, {bool onboardingDone = true}) async {
  final store = InMemoryStore();
  await store.setConfig('theme_mode', mode.name);
  await store.setConfig('onboarding_done', onboardingDone ? '1' : '0');
  if (onboardingDone) {
    await store.setConfig('moodle_url', 'https://lms.uni.edu');
    await store.setConfig('moodle_site_name', 'Engineering LMS');
  }
  await store.saveSemester(const Semester(
    id: kDefaultSemesterId,
    name: 'Spring 2027',
    startDateIso: '2027-02-01',
    endDateIso: '2027-06-15',
    weekAAnchorIso: '2027-02-01',
    isActive: true,
    createdAtIso: '2027-01-15T00:00:00Z',
  ));
  if (!onboardingDone) return store;

  await store.saveCourses(const [
    Course(
      id: 'CSE241',
      name: 'Electronic Design Automation',
      moodleId: 401,
      studentSection: 'Section 2',
      instructorName: 'Dr. H. Mansour',
      colorHex: '#2563EB',
      syllabusWeights: [
        SyllabusWeight(id: 'w1', label: 'Midterm', weightPercent: 30),
        SyllabusWeight(id: 'w2', label: 'Labs', weightPercent: 20),
        SyllabusWeight(id: 'w3', label: 'Final', weightPercent: 50),
      ],
    ),
    Course(
      id: 'CSE252',
      name: 'Embedded Systems Design',
      moodleId: 402,
      studentSection: 'Section 1',
      instructorName: 'Dr. M. Kamal',
      colorHex: '#059669',
    ),
    Course(
      id: 'CSE263',
      name: 'Machine Learning',
      colorHex: '#7C3AED',
    ),
  ]);

  final now = DateTime.now();
  final d1 = now.add(const Duration(days: 1)).toIso8601String().substring(0, 10);
  final d2 = now.add(const Duration(days: 2)).toIso8601String().substring(0, 10);
  final d5 = now.add(const Duration(days: 5)).toIso8601String().substring(0, 10);
  final todayIso = now.toIso8601String().substring(0, 10);
  final todayIdx = now.weekday == DateTime.sunday ? 0 : now.weekday;

  await store.saveSlot(ScheduleSlot(
    id: 's1', courseId: 'CSE241', dayIndex: todayIdx, startTime: '09:00', endTime: '10:30', room: 'C203', slotType: 'Lecture',
  ));
  await store.saveSlot(const ScheduleSlot(
    id: 's2', courseId: 'CSE252', dayIndex: 1, startTime: '11:00', endTime: '12:30', room: 'D203', slotType: 'Lab',
  ));
  await store.saveSlot(const ScheduleSlot(
    id: 's3', courseId: 'CSE263', dayIndex: 3, startTime: '13:00', endTime: '14:30', room: 'Hall B', slotType: 'Lecture',
  ));
  await store.saveScheduleException(ScheduleException(
    id: 'ex1', slotId: 's1', dateIso: todayIso, kind: ScheduleExceptionKind.rescheduled,
    newStartTime: '10:00', newEndTime: '11:30', newRoom: 'Hall C', reason: 'Moved for lab demo',
  ));

  await store.upsertAssessments([
    Assessment(
      id: 'a1', courseId: 'CSE241', courseName: 'Electronic Design Automation',
      title: 'Midterm Exam', type: AssessmentType.midtermExam, source: AssessmentSource.moodle,
      dateIso: d1, startTime: '10:00', room: 'C203',
      lifecycleState: AssessmentLifecycleState.conflicted, confidence: ConfidenceTier.conflicted,
      topics: const ['RTL Synthesis', 'Static Timing Analysis', 'Verilog FSM'],
    ),
    Assessment(
      id: 'a2', courseId: 'CSE252', courseName: 'Embedded Systems Design',
      title: 'RTOS Lab Quiz 2', type: AssessmentType.labAssessment, source: AssessmentSource.gmail,
      dateIso: d2, startTime: '13:00', room: 'Lab 2',
      provenanceNote: 'Extracted from Dr. Kamal email', confidence: ConfidenceTier.inferred,
      topics: const ['FreeRTOS Semaphores', 'DMA Interrupts'],
    ),
    Assessment(
      id: 'a3', courseId: 'CSE263', courseName: 'Machine Learning',
      title: 'Assignment 3: Backpropagation', type: AssessmentType.assignment, source: AssessmentSource.moodle,
      dateIso: d5, startTime: '23:59', submissionStatus: SubmissionStatus.notSubmitted,
    ),
    Assessment(
      id: 'a4', courseId: 'CSE252', courseName: 'Embedded Systems Design',
      title: 'Hardware Demo Check-off', type: AssessmentType.labAssessment, source: AssessmentSource.gmail,
      dateIso: todayIso, startTime: null,
    ),
    const Assessment(
      id: 'a5', courseId: 'CSE263', courseName: 'Machine Learning',
      title: 'Final Project Proposal', type: AssessmentType.assignment, source: AssessmentSource.moodle,
      dateIso: null,
    ),
  ]);
  await store.saveCustomEvent(CustomCalendarEvent(
    id: 'ev_demo',
    title: 'Engineering Career Fair',
    dateIso: todayIso,
  ));

  await store.upsertEvidence([
    AssessmentEvidence(
      id: 'ev1', assessmentId: 'a1', source: AssessmentSource.moodle, externalId: 'm1',
      extractedDateIso: d1, extractedTime: '10:00', extractedRoom: 'C203',
      snippet: 'Midterm Exam', observedAtIso: '2027-03-01T08:00:00Z', isConflicting: true,
    ),
    AssessmentEvidence(
      id: 'ev2', assessmentId: 'a1', source: AssessmentSource.gmail, externalId: 'g1',
      extractedDateIso: d1, extractedTime: '11:00', extractedRoom: 'Hall A',
      snippet: 'Midterm Room Update', observedAtIso: '2027-03-02T09:00:00Z', isConflicting: true,
    ),
  ]);

  await store.upsertGradeItems(const [
    GradeItem(id: 'g1', courseId: 'CSE241', name: 'Lecture Attendance', isAttendance: true, percentage: 71.5),
    GradeItem(id: 'g2', courseId: 'CSE241', name: 'Midterm', rawScore: 24, maxScore: 30, feedback: 'Strong FSM derivation.'),
    GradeItem(id: 'g3', courseId: 'CSE241', name: 'Labs', rawScore: 18, maxScore: 20),
  ]);
  await store.addChangeEvents(const [
    ChangeEvent(
      id: 'ch1', kind: ChangeKind.gradeChanged, courseId: 'CSE241',
      title: 'Midterm graded', summary: '24 / 30 (80%)', detectedAtIso: '2027-03-02T11:00:00Z',
    ),
  ]);
  return store;
}

Future<void> _capturePng(WidgetTester tester, GlobalKey boundaryKey, String fileName) async {
  final dir = Directory('build/review_screenshots/m4');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  await tester.runAsync(() async {
    final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('${dir.path}/$fileName').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets(
    'Render M4 real-font review screenshots across Desktop/Mobile & Dawn/Night',
    skip: Platform.environment['CAPTURE_M4_SCREENSHOTS'] != '1',
    (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await _loadRealFonts();
      final outDir = Directory('build/review_screenshots/m4');
      if (outDir.existsSync()) outDir.deleteSync(recursive: true);
      outDir.createSync(recursive: true);

      Future<void> snap({
        required Size size,
        required AppThemeMode mode,
        required String name,
        bool onboardingDone = true,
        Future<void> Function()? navigate,
      }) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        final store = await _seedPopulatedStore(mode, onboardingDone: onboardingDone);
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                localStoreProvider.overrideWithValue(store),
                secureStoreProvider.overrideWithValue(
                  _ScreenshotSecrets(moodleToken: onboardingDone ? 'fake-token' : null),
                ),
              ],
              child: MediaQuery(
                data: MediaQueryData(size: size, disableAnimations: true),
                child: const QuizRadarApp(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        if (navigate != null) {
          await navigate();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        }
        await _capturePng(tester, key, name);
        await store.close();
      }

    // 1. Onboarding (Desktop Night + Mobile Dawn)
    await snap(size: const Size(1366, 840), mode: AppThemeMode.obsidianNight, onboardingDone: false, name: 'm4_onboarding_desktop_night.png');
    await snap(size: const Size(390, 844), mode: AppThemeMode.solarDawn, onboardingDone: false, name: 'm4_onboarding_mobile_dawn.png');

    // 2. Radar + Conflict Resolution Inspector (Desktop Dawn, Desktop Night, Mobile Night, Mobile Dawn)
    await snap(size: const Size(1366, 840), mode: AppThemeMode.solarDawn, name: 'm4_radar_desktop_dawn.png', navigate: () async {
      await tester.tap(find.text('Midterm Exam').first);
    });
    await snap(size: const Size(1366, 840), mode: AppThemeMode.obsidianNight, name: 'm4_radar_desktop_night.png', navigate: () async {
      await tester.tap(find.text('Midterm Exam').first);
    });
    await snap(size: const Size(390, 844), mode: AppThemeMode.obsidianNight, name: 'm4_radar_mobile_night.png');
    await snap(size: const Size(390, 844), mode: AppThemeMode.solarDawn, name: 'm4_radar_mobile_dawn.png');

    // 3. Schedule (Desktop Dawn + Desktop Night + Mobile Night)
    await snap(size: const Size(1366, 840), mode: AppThemeMode.solarDawn, name: 'm4_schedule_desktop_dawn.png', navigate: () async {
      await tester.tap(find.text('Schedule').first);
    });
    await snap(size: const Size(1366, 840), mode: AppThemeMode.obsidianNight, name: 'm4_schedule_desktop_night.png', navigate: () async {
      await tester.tap(find.text('Schedule').first);
    });
    await snap(size: const Size(390, 844), mode: AppThemeMode.obsidianNight, name: 'm4_schedule_mobile_night.png', navigate: () async {
      await tester.tap(find.text('Schedule').last);
    });

    // 4. Courses + Honest Grades & What-If (Desktop Night + Desktop Dawn)
    await snap(size: const Size(1366, 840), mode: AppThemeMode.obsidianNight, name: 'm4_courses_grades_desktop_night.png', navigate: () async {
      await tester.tap(find.text('Courses').first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.textContaining('Grades (').first);
    });
    await snap(size: const Size(1366, 840), mode: AppThemeMode.solarDawn, name: 'm4_courses_grades_desktop_dawn.png', navigate: () async {
      await tester.tap(find.text('Courses').first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.textContaining('Grades (').first);
    });

    // 5. Settings (Desktop Night + Mobile Dawn)
    await snap(size: const Size(1366, 840), mode: AppThemeMode.obsidianNight, name: 'm4_settings_desktop_night.png', navigate: () async {
      await tester.tap(find.text('Settings').first);
    });
    await snap(size: const Size(390, 844), mode: AppThemeMode.solarDawn, name: 'm4_settings_mobile_dawn.png', navigate: () async {
      await tester.tap(find.text('Settings').last);
    });

    tester.view.resetPhysicalSize();
    expect(Directory('build/review_screenshots/m4').listSync().length, 13);
  });
}
