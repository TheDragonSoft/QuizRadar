import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/app.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';

class _FakeSecretStore extends SecureSecretStore {
  final _map = <String, String>{};
  @override
  Future<String?> readMoodleToken() async => _map['moodle'];
  @override
  Future<void> writeMoodleToken(String token) async => _map['moodle'] = token;
  @override
  Future<void> clearMoodleToken() async => _map.remove('moodle');
  @override
  Future<String?> readGmailAccessToken() async => _map['gmail'];
  @override
  Future<void> writeGmailAccessToken(String token) async => _map['gmail'] = token;
  @override
  Future<String?> readGmailRefreshToken() async => _map['gmail_ref'];
  @override
  Future<void> writeGmailRefreshToken(String token) async => _map['gmail_ref'] = token;
  @override
  Future<int?> readGmailExpiresAtEpoch() async =>
      _map['gmail_exp'] == null ? null : int.tryParse(_map['gmail_exp']!);
  @override
  Future<void> writeGmailExpiresAtEpoch(int epochSeconds) async =>
      _map['gmail_exp'] = epochSeconds.toString();
  @override
  Future<void> clearGmailTokens() async {
    _map.remove('gmail');
    _map.remove('gmail_ref');
    _map.remove('gmail_exp');
  }

  @override
  Future<String?> readGeminiApiKey() async => _map['gemini'];
  @override
  Future<void> writeGeminiApiKey(String key) async => _map['gemini'] = key;
  @override
  Future<void> clearGeminiApiKey() async => _map.remove('gemini');
  @override
  Future<void> clearAll() async => _map.clear();
}

void main() {
  testWidgets('QuizRadar v6 boots cleanly, completes onboarding, and switches celestial themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(1280, 800), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Sign in to Moodle'), findsOneWidget);

    await tester.tap(find.text('Start blank without Moodle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Radar'), findsWidgets);
    expect(find.text('Your academic radar is ready'), findsOneWidget);

    // Navigate to Schedule, Courses, Settings
    await tester.tap(find.text('Schedule'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Week A').evaluate().isNotEmpty || find.text('Week B').evaluate().isNotEmpty, isTrue);

    await tester.tap(find.text('Courses'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Add course'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Appearance'), findsOneWidget);

    // Switch through Solar Dawn -> Pitch Black -> Obsidian Night
    await tester.tap(find.text(AppThemeMode.solarDawn.label));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text(AppThemeMode.pitchBlack.label));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text(AppThemeMode.obsidianNight.label));
    await tester.pump(const Duration(milliseconds: 150));
  });

  testWidgets('360x800 Android mobile renders all 4 tabs with zero RenderFlex overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = InMemoryStore();
    await store.setConfig('onboarding_done', '1');
    await store.saveCourse(
      const Course(
        id: 'CSE241',
        name: 'Electronic Design Automation',
        aliases: ['CSE452'],
      ),
    );
    await store.upsertAssessments([
      Assessment(
        id: 'a1',
        courseId: 'CSE241',
        courseName: 'Electronic Design Automation',
        title: 'Makeup Quiz 1',
        type: AssessmentType.classQuiz,
        source: AssessmentSource.moodle,
        dateIso: DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10),
        startTime: '13:00',
        room: 'C203',
        submissionStatus: SubmissionStatus.notSubmitted,
      ),
    ]);
    await store.upsertGradeItems(const [
      GradeItem(
        id: 'g1',
        courseId: 'CSE241',
        name: 'Lab 6',
        rawScore: 5,
        maxScore: 10,
        feedback: 'Please run ISE locally.',
      ),
      GradeItem(
        id: 'g2',
        courseId: 'CSE241',
        name: 'Lecture Attendance',
        isAttendance: true,
        percentage: 66.7,
      ),
    ]);
    await store.addChangeEvents(const [
      ChangeEvent(
        id: 'c1',
        kind: ChangeKind.gradeChanged,
        courseId: 'CSE241',
        title: 'Lab 6',
        summary: '0 / 10 → 5 / 10',
        detectedAtIso: '2026-12-23T08:30:00Z',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(store),
          secureStoreProvider.overrideWithValue(_FakeSecretStore()),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: QuizRadarApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Makeup Quiz 1'), findsWidgets);
    expect(find.text('What changed (1)'), findsOneWidget);

    for (final tab in ['Schedule', 'Courses', 'Settings', 'Radar']) {
      await tester.tap(find.text(tab).last);
      await tester.pump(const Duration(milliseconds: 200));
    }
  });
}
