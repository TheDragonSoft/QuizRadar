import '../models/models.dart';
import '../util/iso_date_fast.dart';

class IcsProp {
  const IcsProp(this.value, this.params);
  final String value;
  final Map<String, String> params;
}

/// Low-level RFC 5545 line unfolding, property parsing, escaping, and export.
class IcsFormatUtils {
  static final RegExp _foldRe = RegExp(r'\n[ \t]');

  static String unfold(String rawIcs) {
    var out = rawIcs;
    if (out.contains('\r')) {
      out = out.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    }
    if (out.contains('\n ') || out.contains('\n\t')) {
      out = out.replaceAll(_foldRe, '');
    }
    return out;
  }

  static ({Map<String, IcsProp> single, List<IcsProp> exDates}) parseProps(
    String body,
  ) {
    final map = <String, IcsProp>{};
    final exDates = <IcsProp>[];
    final len = body.length;
    var lineStart = 0;
    while (lineStart < len) {
      var lineEnd = body.indexOf('\n', lineStart);
      if (lineEnd == -1) lineEnd = len;
      final colon = body.indexOf(':', lineStart);
      if (colon > lineStart && colon < lineEnd) {
        final keyPart = body.substring(lineStart, colon);
        final value = body.substring(colon + 1, lineEnd).trim();
        final semi = keyPart.indexOf(';');
        final String key;
        final Map<String, String> params;
        if (semi == -1) {
          key = keyPart.trim().toUpperCase();
          params = const {};
        } else {
          key = keyPart.substring(0, semi).trim().toUpperCase();
          params = <String, String>{};
          var pStart = semi + 1;
          while (pStart < keyPart.length) {
            var pEnd = keyPart.indexOf(';', pStart);
            if (pEnd == -1) pEnd = keyPart.length;
            final eq = keyPart.indexOf('=', pStart);
            if (eq > pStart && eq < pEnd) {
              params[keyPart.substring(pStart, eq).trim().toUpperCase()] =
                  keyPart.substring(eq + 1, pEnd).trim();
            }
            pStart = pEnd + 1;
          }
        }
        final prop = IcsProp(value, params);
        if (key == 'EXDATE') {
          exDates.add(prop);
        } else {
          map[key] = prop;
        }
      }
      lineStart = lineEnd + 1;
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

  static String isoDate(DateTime d) => formatIsoDateYmd(d.year, d.month, d.day);

  static String hm(DateTime d) => formatClockHm(d.hour, d.minute);

  static String unescape(String s) {
    if (!s.contains(r'\')) return s;
    return s
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\,', ',')
        .replaceAll(r'\;', ';')
        .replaceAll(r'\\', r'\');
  }

  static String escape(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,')
      .replaceAll('\n', r'\n');
}
