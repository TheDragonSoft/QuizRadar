import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../core/plan/schedule_resolver.dart';
import '../state/app_controller.dart';

/// Builds and pushes privacy-safe home-screen widget summaries to Android's
/// `WidgetBridge.kt` (`UC-10.5`). Uses `ScheduleResolver.resolveForDate` so
/// Week A/B parity anchors and per-date schedule exceptions are always honored.
class AndroidWidgetService {
  AndroidWidgetService({MethodChannel? channel, bool? supportedOverride})
      : _channel = channel ?? const MethodChannel('com.quizradar.app/widget'),
        _supportedOverride = supportedOverride;

  final MethodChannel _channel;
  final bool? _supportedOverride;
  String? _lastCanonicalJson;
  (
    String,
    String?,
    String?,
    List<Course>,
    List<ScheduleSlot>,
    List<ScheduleException>,
    List<Assessment>,
    bool,
    bool,
    int,
  )? _lastInputSlice;

  static const _dayShort = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  static bool get isSupported =>
      Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  /// Pushes the latest widget summary when visible fields change (3 upcoming items).
  Future<void> sync(AppState state, {DateTime? now}) async {
    if (!(_supportedOverride ?? isSupported)) return;
    final effectiveNow = now ?? DateTime.now();
    final activeSem = state.activeSemester;
    final slice = (
      state.activeSemesterId,
      activeSem?.name,
      activeSem?.weekAAnchorIso,
      state.courses,
      state.slots,
      state.scheduleExceptions,
      state.assessments,
      state.moodleConnected,
      state.gmailConnected,
      effectiveNow.millisecondsSinceEpoch ~/ 60000,
    );
    if (slice == _lastInputSlice) return;

    final payload = buildWidgetPayload(state, effectiveNow, maxAssessments: 3);
    final comparable = Map<String, dynamic>.from(payload)..remove('updatedAt');
    final canonical = jsonEncode(comparable);
    if (canonical == _lastCanonicalJson) {
      _lastInputSlice = slice;
      return;
    }
    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'payload': jsonEncode(payload),
      });
      _lastCanonicalJson = canonical;
      _lastInputSlice = slice;
    } catch (_) {}
  }

  /// Pure deterministic payload builder (tested across states & Honesty Doctrine).
  /// Default [maxAssessments] is 2 for existing unit test compatibility; live
  /// widget sync passes 3 (`UC-10.5`).
  static Map<String, dynamic> buildWidgetPayload(
    AppState state,
    DateTime now, {
    int maxAssessments = 2,
  }) {
    final configured = state.schedule.courses.isNotEmpty ||
        state.schedule.slots.isNotEmpty ||
        state.assessments.isNotEmpty ||
        state.moodleConnected ||
        state.gmailConnected;

    if (!configured) {
      return {
        'state': 'unconfigured',
        'semesterName': state.activeSemester?.name ?? kDefaultSemesterName,
        'emptyMessage': 'Clear sky — nothing upcoming',
        'nextClass': null,
        'nextAssessments': const <Map<String, dynamic>>[],
        'updatedAt': now.toUtc().toIso8601String(),
      };
    }

    final nextClass = _findNextClass(state, now);
    final nextAssessments = _buildNextAssessments(
      state.assessments,
      state.schedule,
      now,
      maxAssessments: maxAssessments,
    );

    final widgetState = (nextClass == null && nextAssessments.isEmpty)
        ? 'empty_day'
        : 'ready';

    return {
      'state': widgetState,
      'semesterName': state.activeSemester?.name ?? kDefaultSemesterName,
      'emptyMessage': 'Clear sky — nothing upcoming',
      'nextClass': nextClass,
      'nextAssessments': nextAssessments,
      'updatedAt': now.toUtc().toIso8601String(),
    };
  }

  static Map<String, dynamic>? _findNextClass(AppState state, DateTime now) {
    if (state.slots.isEmpty && state.scheduleExceptions.isEmpty) return null;
    final nowMins = now.hour * 60 + now.minute;

    for (var offset = 0; offset < 7; offset++) {
      final targetDate = DateTime(now.year, now.month, now.day + offset);
      final sessions = ScheduleResolver.resolveForDate(
        date: targetDate,
        courses: state.courses,
        slots: state.slots,
        exceptions: state.scheduleExceptions,
        semester: state.activeSemester,
      ).where((s) {
        if (s.isCancelled) return false;
        if (offset > 0) return true;
        return s.endMinutes > nowMins;
      }).toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

      if (sessions.isNotEmpty) {
        final s = sessions.first;
        final dayLabel = switch (offset) {
          0 => 'Today',
          1 => 'Tomorrow',
          _ => _dayShort[targetDate.weekday % 7],
        };
        final room = (s.room?.trim().isNotEmpty ?? false) ? s.room!.trim() : kUnknownDisplay;
        return {
          'courseName': s.courseName,
          'timeRange': '${s.startTime}–${s.endTime}',
          'room': room,
          'dayLabel': dayLabel,
          'colorHex': s.colorHex,
        };
      }
    }
    return null;
  }

  static List<Map<String, dynamic>> _buildNextAssessments(
    List<Assessment> assessments,
    ScheduleData schedule,
    DateTime now, {
    required int maxAssessments,
  }) {
    final upcoming = sortForRadar(assessments, now).where((a) {
      if (a.effectiveLifecycleState == AssessmentLifecycleState.dismissed ||
          a.effectiveLifecycleState == AssessmentLifecycleState.archived ||
          a.submissionStatus == SubmissionStatus.submitted ||
          a.submissionStatus == SubmissionStatus.graded) {
        return false;
      }
      final d = a.daysUntil(now);
      return d == null || d >= 0;
    }).take(maxAssessments);

    return upcoming.map((a) {
      final d = a.daysUntil(now);
      final course = schedule.findCourse(a.courseId);
      final subject = course?.displayName ??
          (a.courseName?.trim().isNotEmpty == true ? a.courseName!.trim() : a.type.label);
      final urgency = switch (d) {
        null => 'accent',
        <= 1 => 'critical',
        <= 3 => 'high',
        <= 7 => 'accent',
        _ => 'calm',
      };
      return {
        'id': a.id,
        'courseName': subject,
        'title': a.title,
        'dueLabel': _formatDueLabel(a, d),
        'urgency': urgency,
      };
    }).toList();
  }

  static String _formatDueLabel(Assessment a, int? days) {
    if (days == null) return kUnknownDisplay;
    if (days == 0) return a.startTime != null ? 'Today · ${a.startTime}' : 'Today';
    if (days == 1) return 'Tomorrow';
    final dt = DateTime.tryParse(a.dateIso ?? '');
    final dayPrefix = dt != null ? '${_dayShort[dt.weekday % 7]} · ' : '';
    return '$dayPrefix${days}d';
  }
}
