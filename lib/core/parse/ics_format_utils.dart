import '../models/models.dart';

class IcsProp {
  const IcsProp(this.value, this.params);
  final String value;
  final Map<String, String> params;
}

/// Low-level RFC 5545 line unfolding, property parsing, escaping, and export.
class IcsFormatUtils {
  static String unfold(String rawIcs) => rawIcs
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'\n[ \t]'), '');

  static ({Map<String, IcsProp> single, List<IcsProp> exDates}) parseProps(
    String body,
  ) {
    final map = <String, IcsProp>{};
    final exDates = <IcsProp>[];
    for (final line in body.split('\n')) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final keyPart = line.substring(0, colon);
      final value = line.substring(colon + 1).trim();
      final segments = keyPart.split(';');
      final key = segments.first.trim().toUpperCase();
      final params = <String, String>{};
      for (var j = 1; j < segments.length; j++) {
        final eq = segments[j].indexOf('=');
        if (eq > 0) {
          params[segments[j].substring(0, eq).trim().toUpperCase()] =
              segments[j].substring(eq + 1).trim();
        }
      }
      final prop = IcsProp(value, params);
      if (key == 'EXDATE') {
        exDates.add(prop);
      } else {
        map[key] = prop;
      }
    }
    return (single: map, exDates: exDates);
  }

  static String exportAssessments(List<Assessment> assessments) {
    final buf = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//QuizRadar//v7//EN');

    for (final a in assessments) {
      if (a.dateIso == null) continue;
      final d = a.dateIso!.replaceAll('-', '');
      buf.writeln('BEGIN:VEVENT');
      buf.writeln('UID:${a.id}@quizradar');
      buf.writeln('SUMMARY:${escape(a.title)}');
      if (a.startTime != null) {
        final st = a.startTime!.replaceAll(':', '');
        final et = (a.endTime ?? a.startTime!).replaceAll(':', '');
        buf.writeln('DTSTART:${d}T${st}00');
        buf.writeln('DTEND:${d}T${et}00');
      } else {
        buf.writeln('DTSTART;VALUE=DATE:$d');
      }
      if (a.room != null) buf.writeln('LOCATION:${escape(a.room!)}');
      if (a.sourceUrl != null) buf.writeln('URL:${a.sourceUrl}');
      buf.writeln('END:VEVENT');
    }
    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  static String isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String unescape(String s) => s
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\\', r'\');

  static String escape(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\n', r'\n');
}
