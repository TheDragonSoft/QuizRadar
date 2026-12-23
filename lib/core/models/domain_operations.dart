import 'course.dart';

/// Field-keyed validation error for inline form feedback.
class FieldValidationException implements Exception {
  const FieldValidationException(this.fieldErrors);

  final Map<String, String> fieldErrors;

  String get firstMessage =>
      fieldErrors.values.isEmpty ? 'Invalid input.' : fieldErrors.values.first;

  @override
  String toString() => 'FieldValidationException: $fieldErrors';
}

/// Thrown when a mutation targets a semester currently being viewed read-only.
class ReadOnlyArchivedTermError implements Exception {
  const ReadOnlyArchivedTermError([
    this.message =
        'This semester is archived and read-only. Unarchive it in Settings to make changes.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Dry-run impact summary before deleting a course (`UC-02.3`).
class CourseDeletePreview {
  const CourseDeletePreview({
    required this.course,
    required this.slotCount,
    required this.exceptionCount,
    required this.assessmentCount,
    required this.gradeCount,
    required this.forumPostCount,
    required this.changeEventCount,
  });

  final Course course;
  final int slotCount;
  final int exceptionCount;
  final int assessmentCount;
  final int gradeCount;
  final int forumPostCount;
  final int changeEventCount;

  String get dialogTitle => course.hasDisplayableCode
      ? 'Delete ${course.displayName} (${course.id})?'
      : 'Delete ${course.displayName}?';

  String summary() {
    final parts = <String>[
      if (slotCount > 0) _plural(slotCount, 'schedule slot', 'schedule slots'),
      if (exceptionCount > 0)
        _plural(exceptionCount, 'schedule exception', 'schedule exceptions'),
      if (assessmentCount > 0)
        _plural(assessmentCount, 'assessment', 'assessments'),
      if (gradeCount > 0) _plural(gradeCount, 'grade', 'grades'),
      if (forumPostCount > 0)
        _plural(forumPostCount, 'forum post', 'forum posts'),
    ];
    if (parts.isEmpty) {
      return 'This removes the course from this device. No slots, assessments, or grades are attached.';
    }
    return 'This will remove ${_joinList(parts)}.';
  }
}

/// Dry-run impact summary before archiving a semester (`UC-01.6`).
class SemesterArchivePreview {
  const SemesterArchivePreview({
    required this.semesterId,
    required this.semesterName,
    required this.courseCount,
    required this.assessmentCount,
  });

  final String semesterId;
  final String semesterName;
  final int courseCount;
  final int assessmentCount;

  String summary() {
    final parts = <String>[
      if (courseCount > 0) _plural(courseCount, 'course', 'courses'),
      if (assessmentCount > 0)
        _plural(assessmentCount, 'assessment', 'assessments'),
    ];
    if (parts.isEmpty) {
      return 'Archive $semesterName? It will become read-only.';
    }
    return 'Archive $semesterName? ${_joinList(parts)} will become read-only and pending reminders for this term will be cancelled.';
  }
}

/// Dry-run impact summary before permanently deleting a semester (`UC-01.7`).
class SemesterDeletePreview {
  const SemesterDeletePreview({
    required this.semesterId,
    required this.semesterName,
    required this.courseCount,
    required this.slotCount,
    required this.assessmentCount,
    required this.gradeCount,
    required this.forumPostCount,
  });

  final String semesterId;
  final String semesterName;
  final int courseCount;
  final int slotCount;
  final int assessmentCount;
  final int gradeCount;
  final int forumPostCount;

  bool get requiresExplicitConfirmation => assessmentCount > 0;

  String summary() {
    final parts = <String>[
      if (courseCount > 0) _plural(courseCount, 'course', 'courses'),
      if (slotCount > 0) _plural(slotCount, 'schedule slot', 'schedule slots'),
      if (assessmentCount > 0)
        _plural(assessmentCount, 'assessment', 'assessments'),
      if (gradeCount > 0) _plural(gradeCount, 'grade', 'grades'),
      if (forumPostCount > 0)
        _plural(forumPostCount, 'forum post', 'forum posts'),
    ];
    if (parts.isEmpty) {
      return 'Delete $semesterName? This semester has no courses or assessments attached.';
    }
    return 'Delete $semesterName? This permanently removes ${_joinList(parts)} from this device.';
  }
}

/// Dry-run preview before merging a duplicate course into a primary course (`UC-02.4`).
class CourseMergePreview {
  const CourseMergePreview({
    required this.primary,
    required this.duplicate,
    required this.mergedAliases,
    required this.retainedMoodleId,
    required this.retainedSection,
    required this.totalSlotsAfterDedupe,
    required this.deduplicatedSlotCount,
    required this.assessmentCount,
    required this.gradeCount,
    required this.forumPostCount,
  });

  final Course primary;
  final Course duplicate;
  final List<String> mergedAliases;
  final int? retainedMoodleId;
  final String? retainedSection;
  final int totalSlotsAfterDedupe;
  final int deduplicatedSlotCount;
  final int assessmentCount;
  final int gradeCount;
  final int forumPostCount;

  String summary() {
    final parts = <String>[
      if (totalSlotsAfterDedupe > 0)
        _plural(totalSlotsAfterDedupe, 'schedule slot', 'schedule slots'),
      if (assessmentCount > 0)
        _plural(assessmentCount, 'assessment', 'assessments'),
      if (gradeCount > 0) _plural(gradeCount, 'grade', 'grades'),
      if (forumPostCount > 0)
        _plural(forumPostCount, 'forum post', 'forum posts'),
    ];
    final base = parts.isEmpty
        ? 'Merge ${duplicate.displayName} into ${primary.displayName}.'
        : 'Merge ${duplicate.displayName} into ${primary.displayName}, keeping ${_joinList(parts)}.';
    if (deduplicatedSlotCount > 0) {
      return '$base ${_plural(deduplicatedSlotCount, 'duplicate schedule slot', 'duplicate schedule slots')} will be removed.';
    }
    return base;
  }
}

/// Result returned by destructive/archive operations so notifiers can cancel
/// scheduled OS notifications for affected assessments immediately.
class CascadeOperationResult {
  const CascadeOperationResult({
    this.affectedAssessmentIds = const [],
    this.replacementActiveSemesterId,
  });

  final List<String> affectedAssessmentIds;
  final String? replacementActiveSemesterId;
}

String _plural(int count, String singular, String plural) =>
    '$count ${count == 1 ? singular : plural}';

String _joinList(List<String> parts) {
  if (parts.length == 1) return parts.first;
  if (parts.length == 2) return '${parts[0]} and ${parts[1]}';
  return '${parts.sublist(0, parts.length - 1).join(', ')}, and ${parts.last}';
}
