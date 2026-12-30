import 'domain_operations.dart';
import 'semester.dart';
import 'subject_palette.dart';

export 'schedule_slot.dart';

/// Syllabus grading component weight (`UC-02.9`).
class SyllabusWeight {
  const SyllabusWeight({
    required this.id,
    required this.label,
    required this.weightPercent,
    this.linkedGradeItemId,
  });

  final String id;
  final String label;
  final double weightPercent;
  final String? linkedGradeItemId;

  SyllabusWeight copyWith({
    String? label,
    double? weightPercent,
    String? linkedGradeItemId,
    bool clearLinkedGradeItem = false,
  }) => SyllabusWeight(
    id: id,
    label: label ?? this.label,
    weightPercent: weightPercent ?? this.weightPercent,
    linkedGradeItemId: clearLinkedGradeItem
        ? null
        : (linkedGradeItemId ?? this.linkedGradeItemId),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'weightPercent': weightPercent,
    if (linkedGradeItemId != null) 'linkedGradeItemId': linkedGradeItemId,
  };

  factory SyllabusWeight.fromJson(Map<String, dynamic> json) => SyllabusWeight(
    id: (json['id'] as String).trim(),
    label: (json['label'] as String? ?? '').trim(),
    weightPercent: (json['weightPercent'] as num?)?.toDouble() ?? 0,
    linkedGradeItemId: json['linkedGradeItemId'] as String?,
  );
}

class Course {
  const Course({
    required this.id,
    required this.name,
    this.semesterId = kDefaultSemesterId,
    this.moodleId,
    this.aliases = const [],
    this.studentSection,
    this.colorHex = kDefaultCourseColorHex,
    this.credits,
    this.instructorName,
    this.instructorEmail,
    this.nameOverridden = false,
    this.attendanceTargetPercent = 75.0,
    this.syllabusWeights = const [],
  });

  final String id;
  final String name;
  final String semesterId;
  final int? moodleId;
  final List<String> aliases;
  final String? studentSection;
  final String colorHex;
  final double? credits;
  final String? instructorName;
  final String? instructorEmail;
  final bool nameOverridden;
  final double attendanceTargetPercent;
  final List<SyllabusWeight> syllabusWeights;

  /// Subject-Names-First (`INV-05`): always leads with full subject name.
  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return hasDisplayableCode ? id : kUnknownDisplay;
  }

  /// Auto-generated `course_<slug>` IDs are internal and hidden from UI codes.
  bool get hasDisplayableCode => !id.startsWith('course_');

  String? get displayCode => hasDisplayableCode ? id : null;

  bool matchesCode(String candidate) {
    final norm = normalizeCourseCode(candidate);
    if (norm.isEmpty) return false;
    if (normalizeCourseCode(id) == norm) return true;
    return aliases.any((a) => normalizeCourseCode(a) == norm);
  }

  static final _normCodeRe = RegExp(r'[\s\-_]+');

  static String normalizeCourseCode(String s) =>
      s.toUpperCase().replaceAll(_normCodeRe, '');

  Course copyWith({
    String? name,
    String? semesterId,
    int? moodleId,
    bool clearMoodleId = false,
    List<String>? aliases,
    String? studentSection,
    bool clearStudentSection = false,
    String? colorHex,
    double? credits,
    bool clearCredits = false,
    String? instructorName,
    bool clearInstructorName = false,
    String? instructorEmail,
    bool clearInstructorEmail = false,
    bool? nameOverridden,
    double? attendanceTargetPercent,
    List<SyllabusWeight>? syllabusWeights,
  }) => Course(
    id: id,
    name: name ?? this.name,
    semesterId: semesterId ?? this.semesterId,
    moodleId: clearMoodleId ? null : (moodleId ?? this.moodleId),
    aliases: aliases ?? this.aliases,
    studentSection: clearStudentSection
        ? null
        : (studentSection ?? this.studentSection),
    colorHex: colorHex ?? this.colorHex,
    credits: clearCredits ? null : (credits ?? this.credits),
    instructorName: clearInstructorName
        ? null
        : (instructorName ?? this.instructorName),
    instructorEmail: clearInstructorEmail
        ? null
        : (instructorEmail ?? this.instructorEmail),
    nameOverridden: nameOverridden ?? this.nameOverridden,
    attendanceTargetPercent:
        attendanceTargetPercent ?? this.attendanceTargetPercent,
    syllabusWeights: syllabusWeights ?? this.syllabusWeights,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'semesterId': semesterId,
    if (moodleId != null) 'moodleId': moodleId,
    if (aliases.isNotEmpty) 'aliases': aliases,
    if (studentSection != null) 'studentSection': studentSection,
    'colorHex': colorHex,
    if (credits != null) 'credits': credits,
    if (instructorName != null) 'instructorName': instructorName,
    if (instructorEmail != null) 'instructorEmail': instructorEmail,
    if (nameOverridden) 'nameOverridden': true,
    'attendanceTargetPercent': attendanceTargetPercent,
    if (syllabusWeights.isNotEmpty)
      'syllabusWeights': syllabusWeights.map((w) => w.toJson()).toList(),
  };

  factory Course.fromJson(Map<String, dynamic> json) => Course(
    id: (json['id'] as String).trim(),
    name: (json['name'] as String? ?? '').trim(),
    semesterId: _nonEmpty(
          (json['semesterId'] ?? json['semester_id']) as String?,
        ) ??
        kDefaultSemesterId,
    moodleId: (json['moodleId'] ?? json['moodle_id']) as int?,
    aliases: (json['aliases'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const [],
    studentSection:
        _nonEmpty((json['studentSection'] ?? json['student_section']) as String?),
    colorHex: (json['colorHex'] ?? json['color'] ?? kDefaultCourseColorHex) as String,
    credits: (json['credits'] as num?)?.toDouble(),
    instructorName:
        _nonEmpty((json['instructorName'] ?? json['instructor_name']) as String?),
    instructorEmail: _nonEmpty(
      (json['instructorEmail'] ?? json['instructor_email']) as String?,
    ),
    nameOverridden: json['nameOverridden'] == true,
    attendanceTargetPercent:
        (json['attendanceTargetPercent'] as num?)?.toDouble() ?? 75.0,
    syllabusWeights: (json['syllabusWeights'] as List<dynamic>?)
            ?.map((e) => SyllabusWeight.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const [],
  );

  static String? _nonEmpty(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}

final _emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

/// Validates manual course create/edit inputs (`UC-02.1`, `UC-02.2`).
void validateCourseInput({
  required String name,
  String? code,
  List<String> aliases = const [],
  double? credits,
  String? instructorName,
  String? instructorEmail,
  required List<Course> existingInSemester,
  String? editingCourseId,
}) {
  final errors = <String, String>{};
  final trimmedName = name.trim();
  if (trimmedName.length < 2) {
    errors['name'] = 'Enter a subject name (at least 2 characters).';
  } else if (trimmedName.length > 100) {
    errors['name'] = 'Keep the subject name to 100 characters or fewer.';
  }

  final others = existingInSemester.where((c) => c.id != editingCourseId);
  final cleanCode = code?.trim() ?? '';
  if (cleanCode.isNotEmpty) {
    for (final existing in others) {
      if (existing.matchesCode(cleanCode)) {
        errors['code'] =
            '$cleanCode already belongs to "${existing.displayName}". Edit that course or use a different code.';
        break;
      }
    }
  }

  for (final alias in aliases) {
    final cleanAlias = alias.trim();
    if (cleanAlias.isEmpty) continue;
    for (final existing in others) {
      if (existing.matchesCode(cleanAlias)) {
        errors['aliases'] =
            '$cleanAlias already belongs to "${existing.displayName}".';
        break;
      }
    }
    if (errors.containsKey('aliases')) break;
  }

  if (credits != null && (credits < 0.5 || credits > 12.0)) {
    errors['credits'] = 'Credits must be between 0.5 and 12.';
  }

  if (instructorName != null && instructorName.trim().length > 80) {
    errors['instructorName'] =
        'Keep the instructor name to 80 characters or fewer.';
  }

  final cleanEmail = instructorEmail?.trim() ?? '';
  if (cleanEmail.isNotEmpty && !_emailRegex.hasMatch(cleanEmail)) {
    errors['instructorEmail'] =
        'Enter a valid email address, or leave it blank.';
  }

  if (errors.isNotEmpty) {
    throw FieldValidationException(errors);
  }
}

/// Validates course syllabus grading weights & attendance target (`UC-02.9`).
void validateSyllabusWeights({
  required List<SyllabusWeight> weights,
  required double attendanceTargetPercent,
}) {
  final errors = <String, String>{};
  if (attendanceTargetPercent < 0 || attendanceTargetPercent > 100) {
    errors['attendanceTargetPercent'] =
        'Attendance target must be between 0% and 100%.';
  }

  var total = 0.0;
  for (var i = 0; i < weights.length; i++) {
    final w = weights[i];
    if (w.label.trim().isEmpty) {
      errors['weight_$i'] = 'Enter a label for each grading component.';
    } else if (w.weightPercent <= 0 || w.weightPercent > 100) {
      errors['weight_$i'] =
          'Weight for "${w.label.trim()}" must be above 0% and at most 100%.';
    }
    total += w.weightPercent;
  }

  if (total > 100.001) {
    final formatted = total == total.roundToDouble()
        ? total.toInt().toString()
        : total.toStringAsFixed(1);
    errors['totalWeight'] =
        'Total weights are $formatted% — keep the total at or under 100%.';
  }

  if (errors.isNotEmpty) {
    throw FieldValidationException(errors);
  }
}
