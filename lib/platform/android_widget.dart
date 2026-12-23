import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/models/models.dart';
import '../core/plan/planner.dart';
import '../state/app_controller.dart';

/// Builds and pushes privacy-safe home-screen widget summaries to Android's
/// `WidgetBridge.kt`. Never includes grades, email bodies, URLs, or tokens.
class AndroidWidgetService {
  AndroidWidgetService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.quizradar.app/widget');

  final MethodChannel _channel;
  String? _lastCanonicalJson;

  static const _dayShort = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  static bool get isSupported =>
      Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  /// Pushes the latest widget summary when its visible fields changed.
  Future<void> sync(AppState state, {DateTime? now}) async {
    if (!isSupported) return;
    final payload = buildWidgetPayload(state, now ?? DateTime.now());
    final comparable = Map<String, dynamic>.from(payload)..remove('updatedAt');
    final canonical = jsonEncode(comparable);
    if (canonical == _lastCanonicalJson) return;
    try {
      await _channel.invokeMethod<void>('updateWidget', {
        'payload': jsonEncode(payload),
      });
      _lastCanonicalJson = canonical;
    } catch (_) {}
  }

  /// Pure deterministic payload builder (tested across states & Honesty Doctrine).
  static Map<String, dynamic> buildWidgetPayload(
    AppState state,
    DateTime now,
  ) {
    final configured = state.schedule.courses.isNotEmpty ||
        state.schedule.slots.isNotEmpty ||
        state.assessments.isNotEmpty ||
        state.moodleConnected ||
        state.gmailConnected;

    if (!configured) {
      return {
        'state': 'unconfigured',
        'nextClass': null,
        'nextAssessments': const <Map<String, dynamic>>[],
        'updatedAt': now.toUtc().toIso8601String(),
      };
    }

    final nextClass = _findNextClass(state.schedule, now);
    final nextAssessments = _buildNextAssessments(state.assessments, now);

    final widgetState = (nextClass == null && nextAssessments.isEmpty)
        ? 'empty_day'
        : 'ready';

    return {
      'state': widgetState,
      'nextClass': nextClass,
      'nextAssessments': nextAssessments,
      'updatedAt': now.toUtc().toIso8601String(),
    };
  }

  static Map<String, dynamic>? _findNextClass(
    ScheduleData schedule,
    DateTime now,
  ) {
    if (schedule.slots.isEmpty) return null;
    final nowMins = now.hour * 60 + now.minute;

    for (var offset = 0; offset < 7; offset++) {
      final targetDate = DateTime(now.year, now.month, now.day + offset);
      final dayIdx = targetDate.weekday % 7;
      final parity = weekParityForDate(targetDate);
      final daySlots = schedule.slots
          .where(
            (s) =>
                s.dayIndex == dayIdx &&
                (s.weekParity == WeekParity.every || s.weekParity == parity),
          )
          .where((s) {
            if (offset > 0) return true;
            final endMins = _parseMinutes(s.endTime) ?? _parseMinutes(s.startTime);
            return endMins != null && endMins > nowMins;
          })
          .toList()
        ..sort((a, b) {
          final ma = _parseMinutes(a.startTime) ?? 0;
          final mb = _parseMinutes(b.startTime) ?? 0;
          return ma.compareTo(mb);
        });

      if (daySlots.isNotEmpty) {
        final slot = daySlots.first;
        final course = schedule.findCourse(slot.courseId);
        final dayLabel = switch (offset) {
          0 => 'Today',
          1 => 'Tomorrow',
          _ => _dayShort[dayIdx],
        };
        final room = (slot.room?.trim().isNotEmpty ?? false)
            ? slot.room!.trim()
            : '—';
        return {
          'courseName': course?.name ?? slot.courseId,
          'timeRange': '${slot.startTime}–${slot.endTime}',
          'room': room,
          'dayLabel': dayLabel,
          'colorHex': course?.colorHex ?? '#1D4ED8',
        };
      }
    }
    return null;
  }

  static List<Map<String, dynamic>> _buildNextAssessments(
    List<Assessment> assessments,
    DateTime now,
  ) {
    final upcoming = sortForRadar(assessments, now).where((a) {
      final d = a.daysUntil(now);
      return d == null || d >= 0;
    }).take(2);

    return upcoming.map((a) {
      final d = a.daysUntil(now);
      final dueLabel = _formatDueLabel(a, d);
      final urgency = switch (d) {
        null => 'accent',
        <= 1 => 'critical',
        <= 3 => 'high',
        <= 7 => 'accent',
        _ => 'calm',
      };
      return {
        'title': a.title,
        'dueLabel': dueLabel,
        'urgency': urgency,
      };
    }).toList();
  }

  static String _formatDueLabel(Assessment a, int? days) {
    if (days == null) return '—';
    if (days == 0) {
      return a.startTime != null ? 'Today · ${a.startTime}' : 'Today';
    }
    if (days == 1) return 'Tomorrow';
    final dt = DateTime.tryParse(a.dateIso ?? '');
    final dayPrefix = dt != null ? '${_dayShort[dt.weekday % 7]} · ' : '';
    return '$dayPrefix${days}d';
  }

  static int? _parseMinutes(String hhmm) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return h * 60 + min;
  }
}
