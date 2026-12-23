import '../models/models.dart';

/// Clean RFC 5545 `.ics` parser & exporter with honest provenance.
class IcsParser {
  const IcsParser();

  static final _academicKeywords = RegExp(
    r'\b(quiz|exam|midterm|final|test|assignment|lab|project|homework|submission|deadline|due|viva|presentation)\b',
    caseSensitive: false,
  );

  static final _courseCodeRe = RegExp(r'\b([A-Z]{2,5})\s?-?\s?(\d{3,4}[A-Z]?)\b');

  List<Assessment> parse(
    String rawIcs, {
    required ScheduleData schedule,
    AssessmentSource source = AssessmentSource.ics,
    String? fallbackUrl,
  }) {
    final unfolded = rawIcs
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'\n[ \t]'), '');

    final results = <Assessment>[];
    final blocks = unfolded.split('BEGIN:VEVENT');
    for (var i = 1; i < blocks.length; i++) {
      final endIdx = blocks[i].indexOf('END:VEVENT');
      final body = endIdx == -1 ? blocks[i] : blocks[i].substring(0, endIdx);
      final props = _parseProps(body);

      final summary = _unescape(props['SUMMARY'] ?? '').trim();
      final description = _unescape(props['DESCRIPTION'] ?? '').trim();
      final location = _unescape(props['LOCATION'] ?? '').trim();
      final uid = (props['UID'] ?? 'ics-$i').trim();
      final url = (props['URL'] ?? '').trim();

      if (summary.isEmpty) continue;
      final combined = '$summary $description';
      if (!_academicKeywords.hasMatch(combined)) continue;

      final start = _parseDt(props['DTSTART']);
      final end = _parseDt(props['DTEND']);
      if (start == null) continue;

      final matchedCourse = _matchCourse(combined, schedule);
      final type = _classifyType(summary, description);

      results.add(
        Assessment(
          id: '${source.name}:$uid',
          courseId: matchedCourse?.id ?? _extractRawCode(combined),
          courseName: matchedCourse?.name,
          title: summary,
          type: type,
          source: source,
          dateIso: _isoDate(start.dt),
          startTime: start.isDateOnly ? null : _hm(start.dt),
          endTime: (end == null || end.isDateOnly) ? null : _hm(end.dt),
          room: location.isNotEmpty ? location : null,
          sourceUrl: url.isNotEmpty ? url : fallbackUrl,
          sourceSnippet: description.isNotEmpty ? description : null,
          provenanceNote: 'Imported from calendar feed (.ics).',
        ),
      );
    }
    return results;
  }

  /// Exports assessments into a standards-compliant `.ics` string.
  String export(List<Assessment> assessments) {
    final buf = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//QuizRadar//v6//EN');

    for (final a in assessments) {
      if (a.dateIso == null) continue;
      final d = a.dateIso!.replaceAll('-', '');
      buf.writeln('BEGIN:VEVENT');
      buf.writeln('UID:${a.id}@quizradar');
      buf.writeln('SUMMARY:${_escape(a.title)}');
      if (a.startTime != null) {
        final st = a.startTime!.replaceAll(':', '');
        final et = (a.endTime ?? a.startTime!).replaceAll(':', '');
        buf.writeln('DTSTART:${d}T${st}00');
        buf.writeln('DTEND:${d}T${et}00');
      } else {
        buf.writeln('DTSTART;VALUE=DATE:$d');
      }
      if (a.room != null) buf.writeln('LOCATION:${_escape(a.room!)}');
      if (a.sourceUrl != null) buf.writeln('URL:${a.sourceUrl}');
      buf.writeln('END:VEVENT');
    }
    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  Map<String, String> _parseProps(String body) {
    final map = <String, String>{};
    for (final line in body.split('\n')) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final keyPart = line.substring(0, colon);
      final key = keyPart.split(';').first.trim().toUpperCase();
      map[key] = line.substring(colon + 1).trim();
    }
    return map;
  }

  ({DateTime dt, bool isDateOnly})? _parseDt(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final clean = raw.trim();
    final dateOnly = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(clean);
    if (dateOnly != null) {
      return (
        dt: DateTime.utc(
          int.parse(dateOnly.group(1)!),
          int.parse(dateOnly.group(2)!),
          int.parse(dateOnly.group(3)!),
        ),
        isDateOnly: true,
      );
    }
    final dtMatch = RegExp(
      r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?(Z)?$',
    ).firstMatch(clean);
    if (dtMatch != null) {
      final isUtc = dtMatch.group(7) == 'Z';
      final dt = isUtc
          ? DateTime.utc(
              int.parse(dtMatch.group(1)!),
              int.parse(dtMatch.group(2)!),
              int.parse(dtMatch.group(3)!),
              int.parse(dtMatch.group(4)!),
              int.parse(dtMatch.group(5)!),
            ).toLocal()
          : DateTime(
              int.parse(dtMatch.group(1)!),
              int.parse(dtMatch.group(2)!),
              int.parse(dtMatch.group(3)!),
              int.parse(dtMatch.group(4)!),
              int.parse(dtMatch.group(5)!),
            );
      return (dt: dt, isDateOnly: false);
    }
    return null;
  }

  Course? _matchCourse(String text, ScheduleData schedule) {
    for (final m in _courseCodeRe.allMatches(text.toUpperCase())) {
      final code = '${m.group(1)}${m.group(2)}';
      final found = schedule.findCourse(code);
      if (found != null) return found;
    }
    return null;
  }

  String? _extractRawCode(String text) {
    final m = _courseCodeRe.firstMatch(text.toUpperCase());
    return m == null ? null : '${m.group(1)}${m.group(2)}';
  }

  AssessmentType _classifyType(String summary, String desc) {
    final s = summary.toLowerCase();
    if (s.contains('final')) return AssessmentType.finalExam;
    if (s.contains('midterm')) return AssessmentType.midtermExam;
    if (s.contains('online') && s.contains('quiz')) return AssessmentType.onlineQuiz;
    if (s.contains('quiz')) return AssessmentType.classQuiz;
    if (s.contains('lab')) return AssessmentType.labAssessment;
    if (s.contains('assignment') || s.contains('homework') || s.contains('project')) {
      return AssessmentType.assignment;
    }
    final d = desc.toLowerCase();
    if (d.contains('quiz')) return AssessmentType.classQuiz;
    return AssessmentType.assignment;
  }

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _unescape(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', r'\');

  String _escape(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\n', r'\n');
}
