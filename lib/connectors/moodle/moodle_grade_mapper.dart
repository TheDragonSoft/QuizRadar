import '../../core/models/models.dart';

/// Pure mapper for Moodle `gradereport_user_get_grade_items` responses
/// (separating attendance from coursework and skipping distorted course/category subtotals).
class MoodleGradeMapper {
  static List<GradeItem> mapGrades({
    required Map<String, dynamic> rawGrades,
    required Course course,
    required String nowIso,
    int? userId,
  }) {
    final userGrades = (rawGrades['usergrades'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (userGrades.isEmpty) return const [];

    final chosen = userId == null
        ? userGrades.first
        : userGrades.firstWhere(
            (u) => (u['userid'] as num?)?.toInt() == userId,
            orElse: () => userGrades.first,
          );
    final items = (chosen['gradeitems'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();
    final grades = <GradeItem>[];

    for (final item in items) {
      final itemType = item['itemtype']?.toString() ?? '';
      if (itemType == 'course' || itemType == 'category') continue;
      final itemId = (item['id'] as num?)?.toInt();
      if (itemId == null) continue;

      final module = item['itemmodule']?.toString();
      final rawName = stripHtml(item['itemname']?.toString() ?? '');
      final fallbackName = (module != null && module.isNotEmpty)
          ? '${module[0].toUpperCase()}${module.substring(1)}'
          : 'Grade item';
      final name = rawName.isNotEmpty ? rawName : fallbackName;
      final feedback = truncate(stripHtml(item['feedback']?.toString() ?? ''), 400);
      final rawScore = (item['graderaw'] as num?)?.toDouble();
      final maxScore = (item['grademax'] as num?)?.toDouble();
      final pctStr = stripHtml(item['percentageformatted']?.toString() ?? '');
      final normalizedPct = pctStr.replaceAll('%', '').trim();
      final pct = double.tryParse(
        normalizedPct.contains('.') ? normalizedPct : normalizedPct.replaceAll(',', '.'),
      );

      grades.add(
        GradeItem(
          id: 'moodle:grade:$itemId',
          courseId: course.id,
          moodleItemId: itemId,
          name: name,
          itemModule: module,
          isAttendance: GradeItem.detectAttendance(name, module),
          rawScore: rawScore,
          maxScore: maxScore,
          formattedGrade: stripHtml(item['gradeformatted']?.toString() ?? ''),
          percentage: pct,
          feedback: feedback.isNotEmpty ? feedback : null,
          updatedAtIso: nowIso,
        ),
      );
    }
    return grades;
  }

  static String stripHtml(String input) => input
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  static String truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
