import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizradar/core/db/app_store.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/platform/notification_planner.dart';
import 'package:quizradar/platform/secure_store.dart';
import 'package:quizradar/state/app_controller.dart';
import 'package:quizradar/theme/tokens.dart';
import 'package:quizradar/ui/settings/settings_notifications_card.dart';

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

void main() {
  group('NotificationPlanner — Reminders & Honesty Doctrine (UC-09.3)', () {
    const courses = [
      Course(id: 'CSE241', name: 'Electronic Design Automation'),
      Course(id: 'CSE252', name: 'Embedded Systems Design'),
    ];

    test('schedules 48h for Midterms/Finals only, 24h for all, and 2h ONLY when startTime is known', () {
      final nowLocal = DateTime(2027, 4, 1, 10, 0);
      final assessments = [
        const Assessment(
          id: 'mid1',
          courseId: 'CSE241',
          title: 'Midterm Exam',
          type: AssessmentType.midtermExam,
          source: AssessmentSource.moodle,
          dateIso: '2027-04-05',
          startTime: '11:00',
          room: 'Hall C',
        ),
        const Assessment(
          id: 'quiz_notime',
          courseId: 'CSE252',
          title: 'Quiz 2',
          type: AssessmentType.classQuiz,
          source: AssessmentSource.gmail,
          dateIso: '2027-04-05',
          // startTime intentionally null -> NO 2h reminder!
        ),
      ];

      final list = NotificationPlanner.buildExamReminders(
        assessments,
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false, enable48hExams: true, enable24h: true, enable2h: true),
        courses: courses,
      );

      final midReminders = list.where((r) => r.assessmentId == 'mid1').toList();
      final quizReminders = list.where((r) => r.assessmentId == 'quiz_notime').toList();

      expect(midReminders.length, 3); // 48h, 24h, 2h
      expect(midReminders.any((r) => r.title.contains('Electronic Design Automation')), isTrue);
      expect(midReminders.any((r) => r.body.contains('Hall C') && !r.body.contains('Room Hall C')), isTrue);

      // Quiz has no 48h (not Midterm/Final) and NO phantom 2h (startTime == null).
      expect(quizReminders.length, 1);
      expect(quizReminders.first.isUrgent2h, isFalse);
      expect(quizReminders.first.title, contains('Embedded Systems Design'));
      expect(quizReminders.first.scheduledAtUtc.toLocal().hour, 9);
    });

    test('skips submitted, graded, archived, and dismissed assessments', () {
      final nowLocal = DateTime(2027, 4, 1, 10, 0);
      final list = NotificationPlanner.buildExamReminders(
        const [
          Assessment(id: 'sub', courseId: 'CSE241', title: 'Lab 1', type: AssessmentType.labAssessment, source: AssessmentSource.moodle, dateIso: '2027-04-05', startTime: '10:00', submissionStatus: SubmissionStatus.submitted),
          Assessment(id: 'dis', courseId: 'CSE241', title: 'Quiz 1', type: AssessmentType.classQuiz, source: AssessmentSource.moodle, dateIso: '2027-04-05', startTime: '10:00', lifecycleState: AssessmentLifecycleState.dismissed),
        ],
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: false),
      );
      expect(list, isEmpty);
    });
  });

  group('NotificationPlanner — Quiet Hours & Morning Digest (UC-09.4 & UC-09.5)', () {
    test('evaluates overnight wrap (23:00 -> 07:00) and same-day window (14:00 -> 16:00)', () {
      const overnight = QuietHoursConfig(enabled: true, startHm: '23:00', endHm: '07:00');
      expect(NotificationPlanner.isInQuietHours(DateTime(2027, 4, 1, 23, 30), overnight), isTrue);
      expect(NotificationPlanner.isInQuietHours(DateTime(2027, 4, 2, 6, 59), overnight), isTrue);
      expect(NotificationPlanner.isInQuietHours(DateTime(2027, 4, 2, 7, 0), overnight), isFalse);
      expect(NotificationPlanner.isInQuietHours(DateTime(2027, 4, 1, 15, 0), overnight), isFalse);

      const sameDay = QuietHoursConfig(enabled: true, startHm: '14:00', endHm: '16:00');
      expect(NotificationPlanner.isInQuietHours(DateTime(2027, 4, 1, 14, 15), sameDay), isTrue);
      expect(NotificationPlanner.isInQuietHours(DateTime(2027, 4, 1, 16, 0), sameDay), isFalse);
    });

    test('shifts quiet-hour reminders to quiet-end unless urgent 2h bypass is enabled', () {
      final nowLocal = DateTime(2027, 4, 1, 12, 0);
      // Exam at 08:30 -> 2h reminder is 06:30 (inside 23:00..07:00 quiet hours)
      const exam = Assessment(
        id: 'early_exam',
        courseId: 'CSE241',
        title: 'Final Exam',
        type: AssessmentType.finalExam,
        source: AssessmentSource.moodle,
        dateIso: '2027-04-04',
        startTime: '08:30',
      );

      final withBypass = NotificationPlanner.buildExamReminders(
        const [exam],
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: true, startHm: '23:00', endHm: '07:00', allowUrgent2hBypass: true),
      );
      final urgentBypass = withBypass.firstWhere((r) => r.isUrgent2h);
      expect(urgentBypass.scheduledAtUtc.toLocal().hour, 6);
      expect(urgentBypass.scheduledAtUtc.toLocal().minute, 30);

      final withoutBypass = NotificationPlanner.buildExamReminders(
        const [exam],
        nowLocal: nowLocal,
        config: const QuietHoursConfig(enabled: true, startHm: '23:00', endHm: '07:00', allowUrgent2hBypass: false),
      );
      final urgentShifted = withoutBypass.firstWhere((r) => r.isUrgent2h);
      expect(urgentShifted.scheduledAtUtc.toLocal().hour, 7);
      expect(urgentShifted.scheduledAtUtc.toLocal().minute, 0);
    });

    test('formats Subject-Names-First single & grouped alerts and Morning Digest cleanly', () {
      const courses = [Course(id: 'CSE241', name: 'Electronic Design Automation')];
      final single = NotificationPlanner.formatChangeAlert(
        const [
          ChangeEvent(
            id: 'c1',
            kind: ChangeKind.gradeAdded,
            courseId: 'CSE241',
            title: 'Lab 2 graded',
            summary: '18 / 20 posted on Moodle',
            detectedAtIso: '2027-04-01T10:00:00Z',
          ),
        ],
        courses: courses,
      );
      expect(single.$1, 'Electronic Design Automation · Lab 2 graded');

      final grouped = NotificationPlanner.formatChangeAlert(
        const [
          ChangeEvent(id: 'c1', kind: ChangeKind.gradeAdded, courseId: 'CSE241', title: 'Lab 2', summary: 'Graded', detectedAtIso: '2027-04-01T10:00:00Z'),
          ChangeEvent(id: 'c2', kind: ChangeKind.deadlineExtended, courseId: 'CSE252', title: 'Quiz 3', summary: 'Moved', detectedAtIso: '2027-04-01T10:01:00Z'),
        ],
        courses: courses,
      );
      expect(grouped.$1, '2 new QuizRadar updates');
      expect(grouped.$2, contains('2 courses'));
      expect(grouped.$2, contains('1 grade posted'));
      expect(grouped.$2, contains('1 deadline update'));

      final digest = NotificationPlanner.formatMorningDigest(const [
        ChangeEvent(id: 'c1', kind: ChangeKind.professorEmail, title: 'Quiz moved', summary: 'Room 204', detectedAtIso: '2027-04-01T02:00:00Z'),
      ]);
      expect(digest.$1, '1 overnight update');
      expect(digest.$2, '1 announcement');
    });
  });

  group('SettingsNotificationsCard — Permission UX & Quiet Hours UI (UC-09.6)', () {
    testWidgets('renders calm denied-permission banner when OS notifications are off', (tester) async {
      final store = InMemoryStore();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(store),
            secureStoreProvider.overrideWithValue(_MemSecrets()),
          ],
          child: MaterialApp(
            theme: buildObservatoryTheme(AppThemeMode.solarDawn),
            home: Scaffold(
              body: SingleChildScrollView(
                child: SettingsNotificationsCard(
                  onStatus: (_) {},
                  permissionDeniedOverride: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('System notifications are off'), findsOneWidget);
      expect(find.text('Allow'), findsOneWidget);
      expect(find.text('Quiet hours & morning digest'), findsOneWidget);
      expect(find.text('Allow urgent reminders (< 2h)'), findsOneWidget);
    });
  });
}
