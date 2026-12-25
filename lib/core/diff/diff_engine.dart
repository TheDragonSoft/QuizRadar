import '../models/models.dart';

/// Computes honest, zero-noise [ChangeEvent] diffs between two snapshots.
///
/// Mirrors the proven rules from the MSA Fall 2026 monitor:
/// - First sync (`isBaseline == true`) records zero diffs so onboarding never
///   floods the user with historical items.
/// - Grades emit `gradeAdded` only if a numeric score or feedback exists, and
///   `gradeChanged` / `attendanceChanged` when score or feedback actually moves.
/// - Assignments emit `assignmentAdded`, `deadlineExtended` (due or cut-off
///   changed), or `submissionChanged` (submission or grading status flipped).
/// - Forum posts emit `forumPost` on new thread or meaningful update.
class DiffEngine {
  const DiffEngine();

  List<ChangeEvent> diffMoodle({
    required bool isBaseline,
    required DateTime nowUtc,
    required List<Assessment> previousAssessments,
    required List<Assessment> nextAssessments,
    required List<GradeItem> previousGrades,
    required List<GradeItem> nextGrades,
    required List<ForumPost> previousPosts,
    required List<ForumPost> nextPosts,
  }) {
    if (isBaseline) return const [];

    final nowIso = nowUtc.toUtc().toIso8601String();
    final events = <ChangeEvent>[];

    final prevGradeById = {for (final g in previousGrades) g.id: g};
    for (final g in nextGrades) {
      final old = prevGradeById[g.id];
      final hasSignal =
          g.rawScore != null ||
          g.percentage != null ||
          (g.feedback?.trim().isNotEmpty ?? false);
      if (old == null) {
        if (!hasSignal) continue;
        events.add(
          ChangeEvent(
            id: 'chg:grade:${g.id}:${nowUtc.millisecondsSinceEpoch}',
            kind: g.isAttendance
                ? ChangeKind.attendanceChanged
                : ChangeKind.gradeAdded,
            courseId: g.courseId,
            title: g.name,
            summary: _formatGrade(g),
            detail: g.feedback,
            newValue: _formatGrade(g),
            entityId: g.id,
            detectedAtIso: nowIso,
          ),
        );
      } else {
        final scoreMoved =
            old.rawScore != g.rawScore || old.percentage != g.percentage;
        final feedbackMoved =
            (old.feedback ?? '').trim() != (g.feedback ?? '').trim();
        if (!scoreMoved && !feedbackMoved) continue;
        events.add(
          ChangeEvent(
            id: 'chg:grade:${g.id}:${nowUtc.millisecondsSinceEpoch}',
            kind: g.isAttendance
                ? ChangeKind.attendanceChanged
                : ChangeKind.gradeChanged,
            courseId: g.courseId,
            title: g.name,
            summary: scoreMoved
                ? '${_formatGrade(old)} → ${_formatGrade(g)}'
                : 'Feedback updated on ${g.name}',
            detail: g.feedback,
            previousValue: _formatGrade(old),
            newValue: _formatGrade(g),
            entityId: g.id,
            detectedAtIso: nowIso,
          ),
        );
      }
    }

    final prevAssessById = {for (final a in previousAssessments) a.id: a};
    for (final a in nextAssessments) {
      final old = prevAssessById[a.id];
      if (old == null) {
        events.add(
          ChangeEvent(
            id: 'chg:assign:add:${a.id}:${nowUtc.millisecondsSinceEpoch}',
            kind: ChangeKind.assignmentAdded,
            courseId: a.courseId,
            title: a.title,
            summary: a.dateIso != null
                ? 'Due ${a.dateIso}${a.startTime != null ? ' at ${a.startTime}' : ''}'
                : 'New item on Moodle',
            entityId: a.id,
            detectedAtIso: nowIso,
          ),
        );
        continue;
      }

      if (old.dateIso != a.dateIso ||
          old.startTime != a.startTime ||
          old.cutoffIso != a.cutoffIso) {
        final cutoffOnly = old.dateIso == a.dateIso && old.startTime == a.startTime;
        final prevStr = cutoffOnly ? (old.cutoffIso ?? '—') : _formatDeadline(old);
        final nextStr = cutoffOnly ? (a.cutoffIso ?? '—') : _formatDeadline(a);
        events.add(
          ChangeEvent(
            id: 'chg:assign:due:${a.id}:${nowUtc.millisecondsSinceEpoch}',
            kind: ChangeKind.deadlineExtended,
            courseId: a.courseId,
            title: a.title,
            summary: cutoffOnly
                ? 'Cut-off changed: $prevStr → $nextStr'
                : 'Deadline changed: $prevStr → $nextStr',
            previousValue: prevStr,
            newValue: nextStr,
            entityId: a.id,
            detectedAtIso: nowIso,
          ),
        );
      }

      if (old.submissionStatus != a.submissionStatus) {
        events.add(
          ChangeEvent(
            id: 'chg:assign:sub:${a.id}:${nowUtc.millisecondsSinceEpoch}',
            kind: ChangeKind.submissionChanged,
            courseId: a.courseId,
            title: a.title,
            summary:
                '${old.submissionStatus.label} → ${a.submissionStatus.label}',
            previousValue: old.submissionStatus.label,
            newValue: a.submissionStatus.label,
            entityId: a.id,
            detectedAtIso: nowIso,
          ),
        );
      }
    }

    final prevPostById = {for (final p in previousPosts) p.id: p};
    for (final p in nextPosts) {
      final old = prevPostById[p.id];
      final changed = old == null ||
          old.modifiedEpoch != p.modifiedEpoch ||
          old.replyCount != p.replyCount;
      if (!changed) continue;
      events.add(
        ChangeEvent(
          id: 'chg:forum:${p.id}:${p.modifiedEpoch}',
          kind: ChangeKind.forumPost,
          courseId: p.courseId,
          title: p.subject,
          summary: old == null
              ? 'New post in ${p.forumName}'
              : 'Updated post (${p.replyCount} replies)',
          detail: p.message.isNotEmpty ? p.message : null,
          entityId: p.id,
          detectedAtIso: nowIso,
        ),
      );
    }

    return events;
  }

  String _formatGrade(GradeItem g) {
    if (g.isAttendance && g.computedPercent != null) {
      return '${g.computedPercent!.toStringAsFixed(1)}%';
    }
    if (g.rawScore != null && g.maxScore != null) {
      final raw = _trimNum(g.rawScore!);
      final max = _trimNum(g.maxScore!);
      return '$raw / $max';
    }
    if (g.formattedGrade != null && g.formattedGrade!.trim().isNotEmpty) {
      return g.formattedGrade!.trim();
    }
    return '—';
  }

  String _formatDeadline(Assessment a) {
    if (a.dateIso != null) {
      return a.startTime != null ? '${a.dateIso} ${a.startTime}' : a.dateIso!;
    }
    return a.cutoffIso ?? '—';
  }

  String _trimNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
}
