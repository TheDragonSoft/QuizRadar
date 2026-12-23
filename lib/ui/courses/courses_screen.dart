import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

class CoursesScreen extends ConsumerWidget {
  const CoursesScreen({super.key, required this.onSelectAssessment});

  final ValueChanged<Assessment> onSelectAssessment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            isCompact ? 16 : 24,
            22,
            isCompact ? 16 : 24,
            40,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Courses',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _showCourseDialog(context, ref),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add course'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (appState.courses.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No courses yet. Connect Moodle to pull your enrolled courses, grades, and attendance automatically — or add a course manually.',
                    style: TextStyle(fontSize: 14, color: c.inkMuted),
                  ),
                ),
              )
            else
              for (final course in appState.courses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _CourseCard(
                    course: course,
                    isCompact: isCompact,
                    grades: appState.grades
                        .where((g) => g.courseId == course.id)
                        .toList(),
                    assessments: appState.assessments
                        .where((a) => a.courseId == course.id)
                        .toList(),
                    onEdit: () => _showCourseDialog(context, ref, existing: course),
                    onSelectAssessment: onSelectAssessment,
                  ),
                ),
          ],
        );
      },
    );
  }

  Future<void> _showCourseDialog(
    BuildContext context,
    WidgetRef ref, {
    Course? existing,
  }) async {
    final codeCtrl = TextEditingController(text: existing?.id ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final aliasesCtrl =
        TextEditingController(text: existing?.aliases.join(', ') ?? '');
    final creditsCtrl =
        TextEditingController(text: existing?.credits?.toString() ?? '');

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(existing == null ? 'Add course' : 'Edit ${existing.id}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Course code (e.g. CSE241)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Course title'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: aliasesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Alternate codes (comma-separated, e.g. CSE452)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: creditsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Credits (optional)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final id = codeCtrl.text.trim().toUpperCase();
                if (id.isEmpty) return;
                final aliases = aliasesCtrl.text
                    .split(',')
                    .map((s) => s.trim().toUpperCase())
                    .where((s) => s.isNotEmpty)
                    .toList();
                final course = Course(
                  id: id,
                  name: nameCtrl.text.trim().isEmpty ? id : nameCtrl.text.trim(),
                  moodleId: existing?.moodleId,
                  aliases: aliases,
                  colorHex: existing?.colorHex ?? '#2563EB',
                  credits: double.tryParse(creditsCtrl.text.trim()),
                  instructorName: existing?.instructorName,
                  instructorEmail: existing?.instructorEmail,
                );
                await ref.read(appControllerProvider.notifier).saveCourse(course);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    } finally {
      codeCtrl.dispose();
      nameCtrl.dispose();
      aliasesCtrl.dispose();
      creditsCtrl.dispose();
    }
  }
}

class _CourseCard extends StatefulWidget {
  const _CourseCard({
    required this.course,
    required this.isCompact,
    required this.grades,
    required this.assessments,
    required this.onEdit,
    required this.onSelectAssessment,
  });

  final Course course;
  final bool isCompact;
  final List<GradeItem> grades;
  final List<Assessment> assessments;
  final VoidCallback onEdit;
  final ValueChanged<Assessment> onSelectAssessment;

  @override
  State<_CourseCard> createState() => _CourseCardState();
}

class _CourseCardState extends State<_CourseCard> {
  bool _expanded = false;
  double _targetFinal = 80;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(widget.course.colorHex);
    final attendanceItems = widget.grades.where((g) => g.isAttendance).toList();
    final scoredItems = widget.grades
        .where((g) => !g.isAttendance && g.rawScore != null)
        .toList();

    final validPercents = scoredItems
        .map((g) => g.computedPercent)
        .whereType<double>()
        .toList();
    final avgPct = validPercents.isEmpty
        ? null
        : validPercents.fold<double>(0, (a, b) => a + b) / validPercents.length;
    final hasAvg = avgPct != null && avgPct.isFinite;
    final isCompact = widget.isCompact;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: color.withValues(alpha: 0.4),
                              ),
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
                                    weight: FontWeight.w600,
                                    color: c.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.course.aliases.isNotEmpty)
                            Text(
                              'aka ${widget.course.aliases.join(', ')}',
                              style: ObservatoryType.mono(context, size: 11.5),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.course.name,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: c.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isCompact && attendanceItems.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _CompactMetric(
                      label: 'Attendance',
                      value: attendanceItems.first.computedPercent != null
                          ? '${attendanceItems.first.computedPercent!.toStringAsFixed(0)}%'
                          : '—',
                    ),
                  ),
                if (!isCompact && hasAvg)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _CompactMetric(
                      label: 'Unweighted avg',
                      value: '${avgPct.toStringAsFixed(1)}%',
                    ),
                  ),
                IconButton(
                  tooltip: 'Edit course',
                  onPressed: widget.onEdit,
                  icon: Icon(Icons.edit_outlined, size: 18, color: c.inkMuted),
                ),
                IconButton(
                  tooltip: _expanded ? 'Collapse' : 'Inspect grades & what-if',
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(
                    _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
            if (isCompact && (attendanceItems.isNotEmpty || hasAvg)) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  if (attendanceItems.isNotEmpty)
                    Text(
                      'Attendance: ${attendanceItems.first.computedPercent != null ? '${attendanceItems.first.computedPercent!.toStringAsFixed(0)}%' : '—'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: c.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  if (hasAvg)
                    Text(
                      'Unweighted avg: ${avgPct.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: c.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ],
            if (_expanded) ...[
              const SizedBox(height: 14),
              Divider(height: 1, color: c.hairline),
              const SizedBox(height: 14),

              // Attendance breakdown from Moodle with clear status progress bar
              if (attendanceItems.isNotEmpty) ...[
                Text('Attendance (Moodle)', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final a in attendanceItems)
                      Builder(
                        builder: (_) {
                          final pct = a.computedPercent;
                          final barColor = pct == null
                              ? c.inkMuted
                              : pct >= 75
                                  ? c.calm
                                  : pct >= 60
                                      ? c.high
                                      : c.critical;
                          return Container(
                            width: 220,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: c.hairline),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        a.name,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: c.ink,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      pct != null
                                          ? '${pct.toStringAsFixed(1)}%'
                                          : (a.formattedGrade ?? '—'),
                                      style: ObservatoryType.mono(
                                        context,
                                        size: 12.5,
                                        weight: FontWeight.w600,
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
                                      minHeight: 5,
                                      value: (pct / 100.0).clamp(0.0, 1.0),
                                      backgroundColor: c.hairline,
                                      valueColor: AlwaysStoppedAnimation(barColor),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              // Moodle gradebook items + TA feedback
              if (scoredItems.isNotEmpty) ...[
                Text('Moodle gradebook', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final g in scoredItems)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(g.name, style: TextStyle(fontSize: 13.5, color: c.ink)),
                            ),
                            Text(
                              '${_fmtNum(g.rawScore!)} / ${g.maxScore != null ? _fmtNum(g.maxScore!) : '—'}',
                              style: ObservatoryType.mono(
                                context,
                                size: 13,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ],
                        ),
                        if (g.feedback != null && g.feedback!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              g.feedback!,
                              style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
              ],

              // Assessments linked to this course
              if (widget.assessments.isNotEmpty) ...[
                Text('Assessments', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                for (final a in widget.assessments)
                  InkWell(
                    onTap: () => widget.onSelectAssessment(a),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              a.title,
                              style: TextStyle(fontSize: 13.5, color: c.ink),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            a.dateIso ?? '—',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.inkMuted,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
              ],

              // Clean What-If Final projector (explicitly states 60/40 coursework/final assumption)
              if (avgPct != null && avgPct.isFinite) ...[
                Text('Final exam target', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  'Estimate assuming 60% coursework / 40% final from your unweighted graded average.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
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
                        Row(
                          children: [
                            Text(
                              'Target ${_targetFinal.toInt()}%',
                              style: TextStyle(
                                fontSize: 13,
                                color: c.inkMuted,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const Spacer(),
                            Text(
                              verdict,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: whatIf.achievable ? c.calm : c.critical,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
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
              if (attendanceItems.isEmpty &&
                  scoredItems.isEmpty &&
                  widget.assessments.isEmpty)
                Text(
                  'No grades, attendance, or assessments synced for this course yet.',
                  style: TextStyle(fontSize: 13, color: c.inkMuted),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CompactMetric extends StatelessWidget {
  const _CompactMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          value,
          style: ObservatoryType.mono(
            context,
            size: 14.5,
            weight: FontWeight.w600,
            color: c.ink,
          ),
        ),
        Text(label, style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
      ],
    );
  }
}

String _fmtNum(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
