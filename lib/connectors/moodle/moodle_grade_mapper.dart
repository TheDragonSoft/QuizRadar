import '../../core/models/models.dart';

/// Pure mapper for Moodle `gradereport_user_get_grade_items` responses:
/// separates attendance from coursework, skips distorted course/category
/// subtotals, hidden/dropped rows, and orphaned deleted-module ghosts.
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
      if (_isHidden(item['gradeishidden'])) continue;
      if ((item['status']?.toString().trim().toLowerCase() ?? '') == 'dropped') {
        continue;
      }

      final itemId = (item['id'] as num?)?.toInt();
      if (itemId == null) continue;

      final cmid = (item['cmid'] as num?)?.toInt();
      final itemInstance = (item['iteminstance'] as num?)?.toInt();
      final module = item['itemmodule']?.toString();
      final rawName = stripHtml(item['itemname']?.toString() ?? '');
      final fallbackName = (module != null && module.isNotEmpty)
          ? '${module[0].toUpperCase()}${module.substring(1)}'
          : 'Grade item';
      final name = rawName.isNotEmpty ? rawName : fallbackName;
      final feedback = truncate(stripHtml(item['feedback']?.toString() ?? ''), 400);
      final rawScore = (item['graderaw'] as num?)?.toDouble();
      final minScore = (item['grademin'] as num?)?.toDouble();
      final maxScore = (item['grademax'] as num?)?.toDouble();
      final formattedGrade = stripHtml(item['gradeformatted']?.toString() ?? '');
      final hasTextGrade = formattedGrade.isNotEmpty &&
          formattedGrade != '-' &&
          formattedGrade != kUnknownDisplay;

      final pctStr = stripHtml(item['percentageformatted']?.toString() ?? '');
      final normalizedPct = pctStr.replaceAll('%', '').trim();
      final pct = double.tryParse(
        normalizedPct.contains('.')
            ? normalizedPct
            : normalizedPct.replaceAll(',', '.'),
      );

      // Skip orphaned deleted-module ghost entries (itemtype=='mod', no cmid,
      // no numeric/percentage/scale grade, and no feedback). Manual items stay intact.
      if (itemType == 'mod' &&
          cmid == null &&
          rawScore == null &&
          pct == null &&
          feedback.isEmpty &&
          !hasTextGrade) {
        continue;
      }

      grades.add(
        GradeItem(
          id: 'moodle:grade:$itemId',
          courseId: course.id,
          moodleItemId: itemId,
          moodleItemInstance: itemInstance,
          name: name,
          itemModule: module,
          isAttendance: GradeItem.detectAttendance(name, module),
          rawScore: rawScore,
          minScore: (minScore != null && minScore != 0) ? minScore : null,
          maxScore: maxScore,
          formattedGrade: formattedGrade,
          percentage: pct,
          feedback: feedback.isNotEmpty ? feedback : null,
          updatedAtIso: nowIso,
        ),
      );
    }
    return grades;
  }

  static final RegExp _brRe = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _closePRe = RegExp(r'</p>', caseSensitive: false);
  static final RegExp _tagRe = RegExp(r'<[^>]+>');
  static final RegExp _spaceRe = RegExp(r'[ \t]+');
  static final RegExp _newlinesRe = RegExp(r'\n{3,}');

  static bool _isHidden(dynamic raw) =>
      raw == true || raw == 1 || raw == '1';

  static String stripHtml(String input) => input
      .replaceAll(_brRe, '\n')
      .replaceAll(_closePRe, '\n')
      .replaceAll(_tagRe, ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(_spaceRe, ' ')
      .replaceAll(_newlinesRe, '\n\n')
      .trim();

  static String truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
