import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

enum _CourseDetailTab { overview, grades, assessments }

/// Full-screen Course Detail page pushed on mobile/compact widths.
class CourseDetailScreen extends ConsumerWidget {
  const CourseDetailScreen({
    super.key,
    required this.courseId,
    required this.onEdit,
    required this.onSelectAssessment,
  });

  final String courseId;
  final ValueChanged<Course> onEdit;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final course = appState.courses.cast<Course?>().firstWhere(
          (c) => c?.id == courseId,
          orElse: () => null,
        );
    final c = context.obs;

    if (course == null) {
      return Scaffold(
        backgroundColor: c.canvas,
        appBar: AppBar(title: const Text('Course')),
        body: const Center(child: Text('Course not found.')),
      );
    }

    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(
        backgroundColor: c.rail,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          course.id,
          style: ObservatoryType.mono(
            context,
            size: 15,
            weight: FontWeight.w700,
            color: c.ink,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Edit course',
            onPressed: () => onEdit(course),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
        ],
      ),
      body: CourseDetailBody(
        course: course,
        grades: appState.grades.where((g) => g.courseId == course.id).toList(),
        assessments: appState.assessments
            .where((a) => a.courseId == course.id)
            .toList(),
        onEdit: () => onEdit(course),
        onSelectAssessment: onSelectAssessment,
        showHeaderActions: false,
      ),
    );
  }
}

/// Reusable tabbed detail view used both inside [CourseDetailScreen] on mobile
/// and in the right detail pane on desktop.
class CourseDetailBody extends StatefulWidget {
  const CourseDetailBody({
    super.key,
    required this.course,
    required this.grades,
    required this.assessments,
    required this.onEdit,
    required this.onSelectAssessment,
    this.showHeaderActions = true,
  });

  final Course course;
  final List<GradeItem> grades;
  final List<Assessment> assessments;
  final VoidCallback onEdit;
  final ValueChanged<Assessment> onSelectAssessment;
  final bool showHeaderActions;

  @override
  State<CourseDetailBody> createState() => _CourseDetailBodyState();
}

class _CourseDetailBodyState extends State<CourseDetailBody> {
  _CourseDetailTab _tab = _CourseDetailTab.overview;
  double _targetFinal = 80;
  bool _showPastAssessments = false;
  final _expandedFeedbackIds = <String>{};

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final now = DateTime.now();
    final color = parseHexColor(widget.course.colorHex);

    final attendanceItems =
        widget.grades.where((g) => g.isAttendance).toList();
    final scoredItems = widget.grades
        .where((g) => !g.isAttendance && g.rawScore != null)
        .toList();
    final validPercents = scoredItems
        .map((g) => g.computedPercent)
        .whereType<double>()
        .where((v) => v.isFinite)
        .toList();
    final avgPct = validPercents.isEmpty
        ? null
        : validPercents.fold<double>(0, (a, b) => a + b) / validPercents.length;

    final upcoming = widget.assessments
        .where((a) => a.isUpcomingAt(now))
        .toList()
      ..sort((a, b) => (a.dateIso ?? '9999').compareTo(b.dateIso ?? '9999'));
    final past = widget.assessments
        .where((a) => !a.isUpcomingAt(now))
        .toList()
      ..sort((a, b) => (b.dateIso ?? '').compareTo(a.dateIso ?? ''));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Course header & 3-tab switcher
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showHeaderActions || widget.course.aliases.isNotEmpty) ...[
                Row(
                  children: [
                    if (widget.showHeaderActions)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: color.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              widget.course.id,
                              style: ObservatoryType.mono(
                                context,
                                size: 11.5,
                                weight: FontWeight.w700,
                                color: c.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (widget.course.aliases.isNotEmpty) ...[
                      if (widget.showHeaderActions) const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'aka ${widget.course.aliases.join(', ')}',
                          style: ObservatoryType.mono(context, size: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (widget.showHeaderActions)
                      IconButton(
                        tooltip: 'Edit course',
                        onPressed: widget.onEdit,
                        icon: Icon(Icons.edit_outlined, size: 18, color: c.inkMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              Text(
                widget.course.name,
                style: ObservatoryType.display(context, size: 20),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<_CourseDetailTab>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(
                      value: _CourseDetailTab.overview,
                      label: Text('Overview'),
                    ),
                    ButtonSegment(
                      value: _CourseDetailTab.grades,
                      label: Text('Grades (${scoredItems.length})'),
                    ),
                    ButtonSegment(
                      value: _CourseDetailTab.assessments,
                      label: Text('Items (${widget.assessments.length})'),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: c.hairline),

        // Focused single-tab body (no giant 3-screen accordion!)
        Expanded(
          child: switch (_tab) {
            _CourseDetailTab.overview => _buildOverviewTab(
              context,
              attendanceItems,
              avgPct,
              scoredItems.length,
              upcoming.length,
            ),
            _CourseDetailTab.grades => _buildGradesTab(context, scoredItems),
            _CourseDetailTab.assessments => _buildAssessmentsTab(
              context,
              upcoming,
              past,
            ),
          },
        ),
      ],
    );
  }

  Widget _buildOverviewTab(
    BuildContext context,
    List<GradeItem> attendanceItems,
    double? avgPct,
    int gradeCount,
    int upcomingCount,
  ) {
    final c = context.obs;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
      children: [
        // Clean full-width Attendance rows
        if (attendanceItems.isNotEmpty) ...[
          Text('Attendance (Moodle)', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              children: [
                for (var i = 0; i < attendanceItems.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.hairline),
                  _FullWidthAttendanceRow(item: attendanceItems[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],

        // Clean Final Exam Target (What-If) card right on Overview
        if (avgPct != null && avgPct.isFinite) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Final exam target',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      'Avg ${avgPct.toStringAsFixed(1)}%',
                      style: ObservatoryType.mono(
                        context,
                        size: 12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Estimate assuming 60% coursework / 40% final from $gradeCount graded Moodle ${gradeCount == 1 ? 'item' : 'items'}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Builder(
                  builder: (_) {
                    final whatIf = calculateWhatIf(
                      gradedParts: [(scorePercent: avgPct, weightPercent: 60)],
                      targetPercent: _targetFinal,
                    );
                    final req = whatIf.requiredScorePercent;
                    final verdict = req == null
                        ? '—'
                        : req <= 0
                            ? 'Already reached'
                            : whatIf.achievable
                                ? 'Need ${req.toStringAsFixed(1)}% on Final'
                                : 'Needs >100%';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Target ${_targetFinal.toInt()}%',
                                style: ObservatoryType.mono(context, size: 12.5),
                              ),
                              Text(
                                verdict,
                                style: ObservatoryType.mono(
                                  context,
                                  size: 13,
                                  weight: FontWeight.w700,
                                  color: whatIf.achievable ? c.calm : c.critical,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Slider(
                          min: 50,
                          max: 95,
                          divisions: 9,
                          value: _targetFinal,
                          onChanged: (v) => setState(() => _targetFinal = v),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        if (attendanceItems.isEmpty && avgPct == null)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.hairline),
            ),
            child: Text(
              upcomingCount > 0
                  ? 'No Moodle attendance or grades synced yet. Check the Items tab for $upcomingCount upcoming ${upcomingCount == 1 ? 'assessment' : 'assessments'}.'
                  : 'No attendance, grades, or assessments synced for this course yet.',
              style: TextStyle(fontSize: 13.5, color: c.inkMuted),
            ),
          ),
      ],
    );
  }

  Widget _buildGradesTab(BuildContext context, List<GradeItem> scoredItems) {
    final c = context.obs;
    if (scoredItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No graded Moodle items synced for this course yet.',
            style: TextStyle(fontSize: 13.5, color: c.inkMuted),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
      children: [
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            children: [
              for (var i = 0; i < scoredItems.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.hairline),
                _GradeRow(
                  item: scoredItems[i],
                  expanded: _expandedFeedbackIds.contains(scoredItems[i].id),
                  onToggleFeedback: () => setState(() {
                    if (_expandedFeedbackIds.contains(scoredItems[i].id)) {
                      _expandedFeedbackIds.remove(scoredItems[i].id);
                    } else {
                      _expandedFeedbackIds.add(scoredItems[i].id);
                    }
                  }),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAssessmentsTab(
    BuildContext context,
    List<Assessment> upcoming,
    List<Assessment> past,
  ) {
    final c = context.obs;
    if (upcoming.isEmpty && past.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No assessments linked to this course yet.',
            style: TextStyle(fontSize: 13.5, color: c.inkMuted),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
      children: [
        if (upcoming.isNotEmpty) ...[
          Text('Upcoming (${upcoming.length})',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              children: [
                for (var i = 0; i < upcoming.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.hairline),
                  _CourseAssessmentTile(
                    assessment: upcoming[i],
                    onTap: () => widget.onSelectAssessment(upcoming[i]),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (past.isNotEmpty) ...[
          InkWell(
            onTap: () =>
                setState(() => _showPastAssessments = !_showPastAssessments),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Past items (${past.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Icon(
                    _showPastAssessments
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: c.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (_showPastAssessments) ...[
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < past.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: c.hairline),
                    _CourseAssessmentTile(
                      assessment: past[i],
                      onTap: () => widget.onSelectAssessment(past[i]),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _FullWidthAttendanceRow extends StatelessWidget {
  const _FullWidthAttendanceRow({required this.item});
  final GradeItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final pct = item.computedPercent;
    final barColor = pct == null
        ? c.inkMuted
        : pct >= 75
            ? c.calm
            : pct >= 60
                ? c.high
                : c.critical;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: c.ink,
                  ),
                ),
              ),
              Text(
                pct != null
                    ? '${pct.toStringAsFixed(1)}%'
                    : (item.formattedGrade ?? '—'),
                style: ObservatoryType.mono(
                  context,
                  size: 13,
                  weight: FontWeight.w700,
                  color: barColor,
                ),
              ),
            ],
          ),
          if (pct != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: (pct / 100.0).clamp(0.0, 1.0),
                backgroundColor: c.hairline,
                valueColor: AlwaysStoppedAnimation(barColor),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GradeRow extends StatelessWidget {
  const _GradeRow({
    required this.item,
    required this.expanded,
    required this.onToggleFeedback,
  });

  final GradeItem item;
  final bool expanded;
  final VoidCallback onToggleFeedback;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasFeedback = item.feedback != null && item.feedback!.trim().isNotEmpty;

    return InkWell(
      onTap: hasFeedback ? onToggleFeedback : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${_fmt(item.rawScore!)} / ${item.maxScore != null ? _fmt(item.maxScore!) : '—'}',
                  style: ObservatoryType.mono(
                    context,
                    size: 13,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ],
            ),
            if (hasFeedback) ...[
              const SizedBox(height: 5),
              Row(
                children: [
                  Icon(Icons.comment_outlined, size: 13, color: c.accent),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      expanded ? 'Hide TA feedback' : item.feedback!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: expanded ? c.accent : c.inkMuted,
                        fontWeight: expanded ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                    color: c.inkMuted,
                  ),
                ],
              ),
              if (expanded) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.hairline),
                  ),
                  child: Text(
                    item.feedback!,
                    style: TextStyle(fontSize: 12.5, height: 1.45, color: c.ink),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

class _CourseAssessmentTile extends StatelessWidget {
  const _CourseAssessmentTile({
    required this.assessment,
    required this.onTap,
  });

  final Assessment assessment;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    assessment.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: c.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      assessment.type.label,
                      if (assessment.submissionStatus != SubmissionStatus.unknown)
                        assessment.submissionStatus.label,
                    ].join(' · '),
                    style: TextStyle(fontSize: 12, color: c.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              assessment.dateIso ?? '—',
              style: ObservatoryType.mono(context, size: 12),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 17, color: c.inkMuted),
          ],
        ),
      ),
    );
  }
}
