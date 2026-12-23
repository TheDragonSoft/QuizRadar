class GradeItem {
  const GradeItem({
    required this.id,
    required this.courseId,
    required this.name,
    this.moodleItemId,
    this.itemModule,
    this.isAttendance = false,
    this.rawScore,
    this.maxScore,
    this.formattedGrade,
    this.percentage,
    this.feedback,
    this.updatedAtIso,
  });

  final String id;
  final String courseId;
  final int? moodleItemId;
  final String name;
  final String? itemModule;
  final bool isAttendance;
  final double? rawScore;
  final double? maxScore;
  final String? formattedGrade;
  final double? percentage;
  final String? feedback;
  final String? updatedAtIso;

  /// Effective percentage (0..100) derived honestly from Moodle's percentage
  /// or `rawScore / maxScore`, or null when ungraded.
  double? get computedPercent {
    if (percentage != null) return percentage;
    if (rawScore != null && maxScore != null && maxScore! > 0) {
      return (rawScore! / maxScore!) * 100.0;
    }
    return null;
  }

  static bool detectAttendance(String name, String? module) {
    if ((module ?? '').toLowerCase() == 'attendance') return true;
    return name.toLowerCase().contains('attendance');
  }

  GradeItem copyWith({
    String? name,
    String? itemModule,
    bool? isAttendance,
    double? rawScore,
    double? maxScore,
    String? formattedGrade,
    double? percentage,
    String? feedback,
    String? updatedAtIso,
  }) => GradeItem(
    id: id,
    courseId: courseId,
    moodleItemId: moodleItemId,
    name: name ?? this.name,
    itemModule: itemModule ?? this.itemModule,
    isAttendance: isAttendance ?? this.isAttendance,
    rawScore: rawScore ?? this.rawScore,
    maxScore: maxScore ?? this.maxScore,
    formattedGrade: formattedGrade ?? this.formattedGrade,
    percentage: percentage ?? this.percentage,
    feedback: feedback ?? this.feedback,
    updatedAtIso: updatedAtIso ?? this.updatedAtIso,
  );
}

class ForumPost {
  const ForumPost({
    required this.id,
    required this.courseId,
    required this.forumName,
    required this.subject,
    required this.modifiedEpoch,
    this.author,
    this.message = '',
    this.replyCount = 0,
    this.url,
  });

  final String id;
  final String courseId;
  final String forumName;
  final String subject;
  final String? author;
  final String message;
  final int modifiedEpoch;
  final int replyCount;
  final String? url;
}
