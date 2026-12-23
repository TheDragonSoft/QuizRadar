import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'course_detail_screen.dart';

/// Clean master-detail Courses screen:
/// - Compact uniform course cards (never explodes inline across 3 screens!)
/// - Mobile pushes [CourseDetailScreen] with Overview / Grades / Items tabs
/// - Desktop shows side-by-side course list + [CourseDetailBody]
class CoursesScreen extends ConsumerStatefulWidget {
  const CoursesScreen({
    super.key,
    required this.onSelectAssessment,
    this.focusedCourseId,
    this.focusNonce = 0,
  });

  final ValueChanged<Assessment> onSelectAssessment;
  final String? focusedCourseId;
  final int focusNonce;

  @override
  ConsumerState<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends ConsumerState<CoursesScreen> {
  String? _selectedCourseId;

  @override
  void initState() {
    super.initState();
    _selectedCourseId = widget.focusedCourseId;
  }

  @override
  void didUpdateWidget(covariant CoursesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusedCourseId != null &&
        widget.focusNonce != oldWidget.focusNonce) {
      _selectedCourseId = widget.focusedCourseId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = constraints.maxWidth >= 600 && appState.courses.isNotEmpty;
        final isCompact = constraints.maxWidth < 600;
        final masterWidth = constraints.maxWidth >= 960 ? 330.0 : 268.0;
        final isNarrowMaster = isSplit && masterWidth < 290;

        Course? activeCourse;
        if (isSplit) {
          activeCourse = appState.courses.cast<Course?>().firstWhere(
                (item) => item?.id == _selectedCourseId,
                orElse: () => appState.courses.first,
              );
        }

        final listView = ListView(
          padding: EdgeInsets.fromLTRB(
            isCompact ? 16 : 22,
            20,
            isCompact ? 16 : 22,
            40,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Courses',
                    style: Theme.of(context).textTheme.headlineSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (isNarrowMaster)
                  FilledButton.icon(
                    onPressed: () => _showCourseDialog(context, ref),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Add'),
                  )
                else
                  FilledButton.icon(
                    onPressed: () => _showCourseDialog(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add course'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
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
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CourseSummaryCard(
                    course: course,
                    selected: isSplit && activeCourse?.id == course.id,
                    grades: appState.grades
                        .where((g) => g.courseId == course.id)
                        .toList(),
                    assessmentCount: appState.assessments
                        .where((a) => a.courseId == course.id)
                        .length,
                    onTap: () {
                      if (isSplit) {
                        setState(() => _selectedCourseId = course.id);
                      } else {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CourseDetailScreen(
                              courseId: course.id,
                              onEdit: (edited) => _showCourseDialog(
                                context,
                                ref,
                                existing: edited,
                              ),
                              onSelectAssessment: widget.onSelectAssessment,
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ),
          ],
        );

        if (!isSplit || activeCourse == null) return listView;

        return Row(
          children: [
            SizedBox(width: masterWidth, child: listView),
            VerticalDivider(width: 1, thickness: 1, color: c.hairline),
            Expanded(
              child: CourseDetailBody(
                key: ValueKey(activeCourse.id),
                course: activeCourse,
                grades: appState.grades
                    .where((g) => g.courseId == activeCourse!.id)
                    .toList(),
                assessments: appState.assessments
                    .where((a) => a.courseId == activeCourse!.id)
                    .toList(),
                onEdit: () =>
                    _showCourseDialog(context, ref, existing: activeCourse),
                onSelectAssessment: widget.onSelectAssessment,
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
    var selectedColorHex = existing?.colorHex ??
        kCourseColorPalette[
            (ref.read(appControllerProvider).value?.courses.length ?? 0) %
                kCourseColorPalette.length];

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              existing == null ? 'Add course' : 'Edit ${existing.name}',
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                    const SizedBox(height: 14),
                    Text(
                      'Subject color',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hex in kCourseColorPalette)
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () => setDialogState(
                              () => selectedColorHex = hex,
                            ),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: parseHexColor(hex),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selectedColorHex.toUpperCase() ==
                                          hex.toUpperCase()
                                      ? ctx.obs.ink
                                      : Colors.transparent,
                                  width: 2.2,
                                ),
                              ),
                              child: selectedColorHex.toUpperCase() ==
                                      hex.toUpperCase()
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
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
                    colorHex: selectedColorHex,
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

class _CourseSummaryCard extends StatelessWidget {
  const _CourseSummaryCard({
    required this.course,
    required this.selected,
    required this.grades,
    required this.assessmentCount,
    required this.onTap,
  });

  final Course course;
  final bool selected;
  final List<GradeItem> grades;
  final int assessmentCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final color = parseHexColor(course.colorHex);
    final attendancePcts = grades
        .where((g) => g.isAttendance)
        .map((g) => g.computedPercent)
        .whereType<double>()
        .where((v) => v.isFinite)
        .toList();
    final minAttendance = attendancePcts.isEmpty
        ? null
        : attendancePcts.reduce((a, b) => a < b ? a : b);

    final scoredPcts = grades
        .where((g) => !g.isAttendance && g.rawScore != null)
        .map((g) => g.computedPercent)
        .whereType<double>()
        .where((v) => v.isFinite)
        .toList();
    final avgPct = scoredPcts.isEmpty
        ? null
        : scoredPcts.fold<double>(0, (a, b) => a + b) / scoredPcts.length;

    final attColor = minAttendance == null
        ? c.inkMuted
        : minAttendance >= 75
            ? c.calm
            : minAttendance >= 60
                ? c.high
                : c.critical;

    return Material(
      color: selected ? c.accentSoft : c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? c.accent : c.hairline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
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
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: color.withValues(alpha: 0.38),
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
                              const SizedBox(width: 5),
                              Text(
                                course.id,
                                style: ObservatoryType.mono(
                                  context,
                                  size: 11,
                                  weight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (assessmentCount > 0)
                          Text(
                            '$assessmentCount ${assessmentCount == 1 ? 'item' : 'items'}',
                            style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      course.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: c.ink,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (minAttendance != null || avgPct != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          if (minAttendance != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: attColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    'Att. ${minAttendance.toStringAsFixed(0)}%',
                                    style: ObservatoryType.mono(
                                      context,
                                      size: 11.5,
                                      weight: FontWeight.w600,
                                      color: attColor,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          if (avgPct != null)
                            Text(
                              'Avg ${avgPct.toStringAsFixed(1)}%',
                              style: ObservatoryType.mono(context, size: 11.5),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
