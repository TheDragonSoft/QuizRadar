import 'package:quizradar/core/backup/backup_payload.dart';
import 'package:quizradar/core/models/models.dart';
import 'package:quizradar/core/parse/announcement_parser.dart';

/// Deterministic stress-dataset generator shared across all performance
/// benchmark & regression suites (realistic multi-semester university load).
class PerfFixtureFactory {
  static final DateTime refNow = DateTime.utc(2026, 10, 15, 10, 30);

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static const String activeSemesterId = 'sem_fall_2026';
  static const List<String> archivedSemesterIds = [
    'sem_spring_2026',
    'sem_fall_2025',
  ];

  static List<Semester> buildSemesters() => [
    const Semester(
      id: activeSemesterId,
      name: 'Fall 2026',
      isActive: true,
      startDateIso: '2026-09-20',
      endDateIso: '2027-01-15',
      weekAAnchorIso: '2026-09-20',
    ),
    const Semester(
      id: 'sem_spring_2026',
      name: 'Spring 2026',
      isActive: false,
      isArchived: true,
      startDateIso: '2026-02-01',
      endDateIso: '2026-06-01',
    ),
    const Semester(
      id: 'sem_fall_2025',
      name: 'Fall 2025',
      isActive: false,
      isArchived: true,
      startDateIso: '2025-09-20',
      endDateIso: '2026-01-15',
    ),
  ];

  static List<Course> buildCourses({
    String semesterId = activeSemesterId,
    int count = 12,
    int idOffset = 0,
  }) {
    const depts = ['CSE', 'MAT', 'PHY', 'ECE', 'HUM', 'SWE'];
    const names = [
      'Operating Systems',
      'Linear Algebra',
      'Electromagnetics',
      'Digital Signal Processing',
      'Technical Writing',
      'Software Architecture',
      'Database Internals',
      'Probability & Statistics',
      'Computer Networks',
      'Algorithms & Complexity',
      'Embedded Systems',
      'Compiler Design',
    ];
    return List<Course>.generate(count, (i) {
      final idx = i + idOffset;
      final dept = depts[idx % depts.length];
      final numCode = 210 + idx * 7;
      final code = '$dept$numCode';
      return Course(
        id: semesterId == activeSemesterId ? code : '${code}_$semesterId',
        name: names[i % names.length],
        semesterId: semesterId,
        moodleId: 1000 + idx,
        aliases: ['$dept $numCode', '$dept-$numCode', 'C$numCode'],
        studentSection: 'G${(i % 4) + 1}',
        colorHex:
            kSubjectColorSwatches[i % kSubjectColorSwatches.length].accentHex,
        credits: 3.0,
        instructorName: 'Dr. Faculty ${idx + 1}',
        syllabusWeights: const [
          SyllabusWeight(id: 'w_mid', label: 'Midterm', weightPercent: 30),
          SyllabusWeight(id: 'w_cw', label: 'Coursework', weightPercent: 20),
          SyllabusWeight(id: 'w_fin', label: 'Final', weightPercent: 50),
        ],
      );
    });
  }

  static List<ScheduleSlot> buildSlots(
    List<Course> courses, {
    int slotsPerCourse = 5,
  }) {
    final slots = <ScheduleSlot>[];
    const startHours = ['08:30', '10:15', '12:00', '14:00', '16:00'];
    const endHours = ['10:00', '11:45', '13:30', '15:30', '17:30'];
    const kinds = ['Lecture', 'Tutorial', 'Lab'];
    for (var cIdx = 0; cIdx < courses.length; cIdx++) {
      final course = courses[cIdx];
      for (var s = 0; s < slotsPerCourse; s++) {
        final slotIdx = (cIdx + s) % startHours.length;
        slots.add(
          ScheduleSlot(
            id: 'slot_${course.id}_$s',
            courseId: course.id,
            dayIndex: (cIdx + s) % 6,
            startTime: startHours[slotIdx],
            endTime: endHours[slotIdx],
            room: 'Hall ${100 + cIdx * 5 + s}',
            slotType: kinds[s % kinds.length],
            group: 'G${(cIdx % 4) + 1}',
            weekParity: s == 4 ? WeekParity.weekA : WeekParity.every,
          ),
        );
      }
    }
    return slots;
  }

  static List<ScheduleException> buildExceptions(
    List<ScheduleSlot> slots, {
    int count = 20,
  }) {
    return List<ScheduleException>.generate(count, (i) {
      final slot = slots[i % slots.length];
      final day = refNow.add(Duration(days: (i % 14) - 3));
      return ScheduleException(
        id: 'ex_$i',
        slotId: slot.id,
        dateIso: _isoDate(day),
        kind: i % 3 == 0
            ? ScheduleExceptionKind.cancelled
            : (i % 3 == 1
                  ? ScheduleExceptionKind.roomChanged
                  : ScheduleExceptionKind.extraSession),
        newRoom: i % 3 == 1 ? 'Lab ${400 + i}' : null,
        newStartTime: i % 3 == 2 ? '18:00' : null,
        newEndTime: i % 3 == 2 ? '19:30' : null,
        reason: 'Benchmark schedule adjustment #$i',
      );
    });
  }

  static List<Assessment> buildAssessments(
    List<Course> courses, {
    int count = 300,
    String idPrefix = 'asm',
  }) {
    const types = AssessmentType.values;
    const sources = [
      AssessmentSource.moodle,
      AssessmentSource.gmail,
      AssessmentSource.ics,
      AssessmentSource.manual,
    ];
    return List<Assessment>.generate(count, (i) {
      final course = courses[i % courses.length];
      final dayOffset = (i % 90) - 20;
      final date = refNow.add(Duration(days: dayOffset));
      final hasDate = i % 15 != 0;
      final hasTime = hasDate && i % 4 != 0;
      final startHour = 8 + (i % 10);
      final isGraded = dayOffset < -5 && i % 2 == 0;
      final isSubmitted = !isGraded && dayOffset < 0 && i % 3 == 0;
      return Assessment(
        id: '${idPrefix}_${course.semesterId}_$i',
        semesterId: course.semesterId,
        courseId: course.id,
        courseName: course.name,
        title: '${types[i % types.length].name.toUpperCase()} ${(i % 12) + 1} — Unit ${(i % 8) + 1}',
        type: types[i % types.length],
        source: sources[i % sources.length],
        dateIso: hasDate ? _isoDate(date) : null,
        startTime: hasTime
            ? '${startHour.toString().padLeft(2, '0')}:30'
            : null,
        endTime: hasTime
            ? '${(startHour + 1).toString().padLeft(2, '0')}:30'
            : null,
        room: hasTime ? 'Hall ${200 + (i % 20)}' : null,
        topics: [
          'Chapter ${(i % 10) + 1}: Core Concepts',
          'Problem Set ${(i % 6) + 1}',
        ],
        moodleAssignId: i % 3 == 0 ? 50000 + i : null,
        moodleCmid: i % 3 == 1 ? 80000 + i : null,
        submissionStatus: isGraded
            ? SubmissionStatus.graded
            : (isSubmitted
                  ? SubmissionStatus.submitted
                  : SubmissionStatus.notSubmitted),
        rawScore: isGraded ? (14.0 + (i % 7)) : null,
        maxScore: isGraded ? 20.0 : null,
        isPinned: i % 25 == 0,
        updatedAtIso: refNow.toIso8601String(),
      );
    });
  }

  static List<AssessmentEvidence> buildEvidence(
    List<Assessment> assessments, {
    int count = 400,
  }) {
    return List<AssessmentEvidence>.generate(count, (i) {
      final a = assessments[i % assessments.length];
      final src = i % 3 == 0
          ? AssessmentSource.moodle
          : (i % 3 == 1 ? AssessmentSource.gmail : AssessmentSource.ics);
      return AssessmentEvidence(
        id: 'ev_${a.semesterId}_$i',
        assessmentId: a.id,
        source: src,
        externalId: 'ext_${src.name}_$i',
        observedAtIso: refNow.subtract(Duration(hours: i % 72)).toIso8601String(),
        extractedDateIso: a.dateIso,
        extractedTime: a.startTime,
        extractedRoom: a.room,
        snippet: 'Observed from ${src.name} feed for ${a.title}',
      );
    });
  }

  static List<GradeItem> buildGradeItems(
    List<Course> courses, {
    int count = 500,
  }) {
    return List<GradeItem>.generate(count, (i) {
      final course = courses[i % courses.length];
      return GradeItem(
        id: 'grd_${course.semesterId}_$i',
        courseId: course.id,
        name: 'Quiz ${(i % 10) + 1} Grade #$i',
        rawScore: 7.5 + (i % 13),
        maxScore: 20.0,
        percentage: (7.5 + (i % 13)) * 5.0,
        updatedAtIso: refNow.toIso8601String(),
      );
    });
  }

  static List<ChecklistItem> buildChecklistItems(
    List<Assessment> assessments, {
    int count = 250,
  }) {
    return List<ChecklistItem>.generate(count, (i) {
      final a = assessments[i % assessments.length];
      return ChecklistItem(
        id: 'chk_${a.semesterId}_$i',
        assessmentId: a.id,
        text: 'Review section ${(i % 8) + 1} notes',
        isDone: i % 3 == 0,
        sortOrder: i % 5,
        topicKey: 'topic_${i % 40}',
      );
    });
  }

  static List<ChangeEvent> buildChangeEvents(
    List<Course> courses, {
    int count = 200,
  }) {
    return List<ChangeEvent>.generate(count, (i) {
      final course = courses[i % courses.length];
      return ChangeEvent(
        id: 'chg_$i',
        kind: ChangeKind.values[i % ChangeKind.values.length],
        courseId: course.id,
        title: 'Update #$i for ${course.name}',
        summary: 'Deadline or room details refreshed on Moodle.',
        entityId: 'asm_${course.semesterId}_${i % 100}',
        detectedAtIso: refNow.subtract(Duration(minutes: i * 17)).toIso8601String(),
        seen: i >= 20,
      );
    });
  }

  static List<RawEmail> buildEmails(List<Course> courses, {int count = 50}) {
    return List<RawEmail>.generate(count, (i) {
      final c = courses[i % courses.length];
      final day = 16 + (i % 12);
      final isArabic = i % 5 == 0;
      return RawEmail(
        id: 'mail_$i',
        subject: isArabic
            ? '${c.id} كويز ${(i % 6) + 1} يوم $day/10 الساعة 10:30'
            : '${c.id} Quiz ${(i % 6) + 1} — 2026-10-${day.toString().padLeft(2, '0')} at 10:30',
        from: 'professor${i % 6}@university.edu',
        date: 'Thu, 15 Oct 2026 09:${(i % 60).toString().padLeft(2, '0')}:00 +0000',
        body: isArabic
            ? '<p>مرحباً طلاب ${c.name} (${c.id}).</p><p>كويز ${(i % 6) + 1} في قاعة B204 يغطي الفصل 1 و 2 و 3.</p>'
            : '<html><body><p>Dear ${c.name} (${c.id}) students,</p>'
                  '<p>Reminder: Quiz ${(i % 6) + 1} is scheduled on 2026-10-${day.toString().padLeft(2, '0')} '
                  'at 10:30 in Room Hall 20${i % 9}. Topics covered:</p>'
                  '<ul><li>Chapter ${(i % 5) + 1} Fundamentals</li>'
                  '<li>Lecture ${(i % 8) + 2} Exercises</li></ul>'
                  '<p>Best regards,<br/>Teaching Team</p></body></html>',
      );
    });
  }

  static String buildStressIcsFeed(List<Course> courses, {int eventCount = 150}) {
    final buf = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//QuizRadar//PerfBench//EN');

    // Add 15 multi-year WEEKLY recurring events starting 3 years ago (2023)
    for (var i = 0; i < 15; i++) {
      final c = courses[i % courses.length];
      buf
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:recur-weekly-$i@uni.edu')
        ..writeln('DTSTART;TZID=Africa/Cairo:20230920T090000')
        ..writeln('DTEND;TZID=Africa/Cairo:20230920T103000')
        ..writeln('RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,WE')
        ..writeln('SUMMARY:${c.id} Weekly Lab Quiz Series $i')
        ..writeln('LOCATION:Lab ${100 + i}')
        ..writeln('END:VEVENT');
    }

    for (var i = 15; i < eventCount; i++) {
      final c = courses[i % courses.length];
      final d = refNow.add(Duration(days: (i % 120) - 30));
      final ymd =
          '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
      buf
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:event-$i@uni.edu')
        ..writeln('DTSTART;TZID=Africa/Cairo:${ymd}T110000')
        ..writeln('DTEND;TZID=Africa/Cairo:${ymd}T123000')
        ..writeln('SUMMARY:${c.id} Assignment ${(i % 12) + 1} Due')
        ..writeln('DESCRIPTION:Submit report on Moodle for ${c.name}.')
        ..writeln('LOCATION:Hall ${200 + (i % 15)}')
        ..writeln('END:VEVENT');
    }
    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  static List<List<String>> buildStressOcrPasses() {
    const basePass = [
      'CSE210 Operating Systems | MAT217 Linear Algebra | PHY224 Electromagnetics',
      'Sunday 08:30 - 10:00 CSE210 Lecture Hall 101 G1',
      'Sunday 10:15 - 11:45 MAT217 Tutorial Room 204 G1',
      'Sunday 12:00 - 13:30 PHY224 Lab Lab 305 G1',
      'Monday 08:30 - 10:00 ECE231 Lecture Hall 102 G2',
      'Monday 10:15 - 11:45 CSE210 Lab Lab 108 G1',
      'Monday 14:00 - 15:30 SWE245 Lecture Hall 210 G1',
      'Tuesday 08:30 - 10:00 MAT217 Lecture Hall 104 G1',
      'Tuesday 10:15 - 11:45 HUM238 Tutorial Room 115 G1',
      'Tuesday 12:00 - 13:30 CSE252 Lecture Hall 301 G1',
      'Wednesday 08:30 - 10:00 PHY224 Lecture Hall 105 G1',
      'Wednesday 10:15 - 11:45 ECE231 Lab Lab 220 G2',
      'Wednesday 14:00 - 15:30 SWE245 Tutorial Room 312 G1',
      'Thursday 08:30 - 10:00 CSE252 Lab Lab 401 G1',
      'Thursday 10:15 - 11:45 MAT259 Lecture Hall 208 G1',
      'Thursday 12:00 - 13:30 CSE266 Lecture Hall 109 G1',
    ];
    return [basePass, basePass.reversed.toList()];
  }

  static BackupPayloadV2 buildBackupPayload() {
    final semesters = buildSemesters();
    final courses = buildCourses(count: 12);
    final slots = buildSlots(courses, slotsPerCourse: 5);
    final exceptions = buildExceptions(slots, count: 20);
    final assessments = buildAssessments(courses, count: 250);
    final checklist = buildChecklistItems(assessments, count: 250);
    return BackupPayloadV2(
      updatedAtIso: refNow.toIso8601String(),
      semesters: semesters,
      courses: courses,
      slots: slots,
      exceptions: exceptions,
      assessments: assessments,
      checklistItems: checklist,
      customEvents: List.generate(
        40,
        (i) => CustomCalendarEvent(
          id: 'ce_$i',
          title: 'Study group #$i',
          dateIso: _isoDate(refNow.add(Duration(days: i % 30))),
          startTime: '17:00',
          endTime: '18:30',
        ),
      ),
      completedTopicKeys: List.generate(40, (i) => 'topic_$i'),
    );
  }
}
