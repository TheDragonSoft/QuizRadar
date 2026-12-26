class GradeItem {
  const GradeItem({
    required this.id,
    required this.courseId,
    required this.name,
    this.moodleItemId,
    this.moodleItemInstance,
    this.itemModule,
    this.isAttendance = false,
    this.rawScore,
    this.minScore,
    this.maxScore,
    this.formattedGrade,
    this.percentage,
    this.feedback,
    this.updatedAtIso,
  });

  final String id;
  final String courseId;
  final int? moodleItemId;
  final int? moodleItemInstance;
  final String name;
  final String? itemModule;
  final bool isAttendance;
  final double? rawScore;
  final double? minScore;
  final double? maxScore;
  final String? formattedGrade;
  final double? percentage;
  final String? feedback;
  final String? updatedAtIso;

  /// Effective percentage (0..100) derived honestly from Moodle's percentage
  /// or `(rawScore - minScore) / (maxScore - minScore)`, or null when ungraded.
  double? get computedPercent {
    if (percentage != null) return percentage;
    if (rawScore != null && maxScore != null) {
      final min = minScore ?? 0.0;
      final range = maxScore! - min;
      if (range > 0) return ((rawScore! - min) / range) * 100.0;
    }
    return null;
  }

  static bool detectAttendance(String name, String? module) {
    if ((module ?? '').toLowerCase() == 'attendance') return true;
    return name.toLowerCase().contains('attendance');
  }

  GradeItem copyWith({
    String? courseId,
    String? name,
    String? itemModule,
    bool? isAttendance,
    double? rawScore,
    double? minScore,
    double? maxScore,
    String? formattedGrade,
    double? percentage,
    String? feedback,
    String? updatedAtIso,
  }) => GradeItem(
    id: id,
    courseId: courseId ?? this.courseId,
    moodleItemId: moodleItemId,
    moodleItemInstance: moodleItemInstance,
    name: name ?? this.name,
    itemModule: itemModule ?? this.itemModule,
    isAttendance: isAttendance ?? this.isAttendance,
    rawScore: rawScore ?? this.rawScore,
    minScore: minScore ?? this.minScore,
    maxScore: maxScore ?? this.maxScore,
    formattedGrade: formattedGrade ?? this.formattedGrade,
    percentage: percentage ?? this.percentage,
    feedback: feedback ?? this.feedback,
    updatedAtIso: updatedAtIso ?? this.updatedAtIso,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseId': courseId,
    'moodleItemId': moodleItemId,
    if (moodleItemInstance != null) 'moodleItemInstance': moodleItemInstance,
    'name': name,
    'itemModule': itemModule,
    'isAttendance': isAttendance,
    'rawScore': rawScore,
    if (minScore != null) 'minScore': minScore,
    'maxScore': maxScore,
    'formattedGrade': formattedGrade,
    'percentage': percentage,
    'feedback': feedback,
    'updatedAtIso': updatedAtIso,
  };

  factory GradeItem.fromJson(Map<String, dynamic> m) => GradeItem(
    id: m['id'] as String,
    courseId: m['courseId'] as String,
    moodleItemId: (m['moodleItemId'] as num?)?.toInt(),
    moodleItemInstance: (m['moodleItemInstance'] as num?)?.toInt(),
    name: m['name'] as String,
    itemModule: m['itemModule'] as String?,
    isAttendance: m['isAttendance'] == true || m['isAttendance'] == 1,
    rawScore: (m['rawScore'] as num?)?.toDouble(),
    minScore: (m['minScore'] as num?)?.toDouble(),
    maxScore: (m['maxScore'] as num?)?.toDouble(),
    formattedGrade: m['formattedGrade'] as String?,
    percentage: (m['percentage'] as num?)?.toDouble(),
    feedback: m['feedback'] as String?,
    updatedAtIso: m['updatedAtIso'] as String?,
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

  ForumPost copyWith({String? courseId}) => ForumPost(
    id: id,
    courseId: courseId ?? this.courseId,
    forumName: forumName,
    subject: subject,
    modifiedEpoch: modifiedEpoch,
    author: author,
    message: message,
    replyCount: replyCount,
    url: url,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'courseId': courseId,
    'forumName': forumName,
    'subject': subject,
    'author': author,
    'message': message,
    'modifiedEpoch': modifiedEpoch,
    'replyCount': replyCount,
    'url': url,
  };

  factory ForumPost.fromJson(Map<String, dynamic> m) => ForumPost(
    id: m['id'] as String,
    courseId: m['courseId'] as String,
    forumName: m['forumName'] as String,
    subject: m['subject'] as String,
    author: m['author'] as String?,
    message: m['message'] as String? ?? '',
    modifiedEpoch: (m['modifiedEpoch'] as num?)?.toInt() ?? 0,
    replyCount: (m['replyCount'] as num?)?.toInt() ?? 0,
    url: m['url'] as String?,
  );
}
