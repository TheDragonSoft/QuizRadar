import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Opens the syllabus grading weights & attendance target editor (`UC-02.9`).
Future<void> showCourseWeightsSheet(BuildContext context, Course course) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CourseWeightsSheet(course: course),
  );
}

class _CourseWeightsSheet extends ConsumerStatefulWidget {
  const _CourseWeightsSheet({required this.course});
  final Course course;

  @override
  ConsumerState<_CourseWeightsSheet> createState() => _CourseWeightsSheetState();
}

class _CourseWeightsSheetState extends ConsumerState<_CourseWeightsSheet> {
  late final TextEditingController _targetCtrl;
  late final List<({String id, TextEditingController label, TextEditingController weight})> _rows;
  String? _err;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _targetCtrl = TextEditingController(
      text: widget.course.attendanceTargetPercent.toStringAsFixed(0),
    );
    _rows = [
      for (final w in widget.course.syllabusWeights)
        (
          id: w.id,
          label: TextEditingController(text: w.label),
          weight: TextEditingController(text: w.weightPercent.toString()),
        ),
      if (widget.course.syllabusWeights.isEmpty) ...[
        (
          id: 'sw_midterm',
          label: TextEditingController(text: 'Midterm'),
          weight: TextEditingController(text: '25'),
        ),
        (
          id: 'sw_final',
          label: TextEditingController(text: 'Final'),
          weight: TextEditingController(text: '40'),
        ),
      ],
    ];
  }

  @override
  void dispose() {
    _targetCtrl.dispose();
    for (final r in _rows) {
      r.label.dispose();
      r.weight.dispose();
    }
    super.dispose();
  }

  double get _totalWeight => _rows.fold<double>(
    0,
    (s, r) => s + (double.tryParse(r.weight.text.trim()) ?? 0),
  );

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _err = null;
    });
    try {
      final target = double.tryParse(_targetCtrl.text.trim()) ?? 75;
      final weights = <SyllabusWeight>[];
      for (var i = 0; i < _rows.length; i++) {
        final r = _rows[i];
        final label = r.label.text.trim();
        final pct = double.tryParse(r.weight.text.trim()) ?? 0;
        if (label.isEmpty && pct == 0) continue;
        weights.add(SyllabusWeight(id: r.id, label: label, weightPercent: pct));
      }
      await ref.read(coursesNotifierProvider.notifier).saveSyllabusWeights(
        courseId: widget.course.id,
        weights: weights,
        attendanceTargetPercent: target,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = e is FieldValidationException ? e.firstMessage : e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final total = _totalWeight;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border.all(color: c.hairline),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Syllabus weights & attendance target',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _targetCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Attendance warning target (%)',
                ),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < _rows.length; i++)
                Padding(
                  key: ValueKey(_rows[i].id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _rows[i].label,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 86,
                        child: TextField(
                          controller: _rows[i].weight,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Weight %',
                            isDense: true,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove weight',
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                        onPressed: () {
                          final removed = _rows.removeAt(i);
                          setState(() {});
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            removed.label.dispose();
                            removed.weight.dispose();
                          });
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _rows.add((
                        id: 'sw_${DateTime.now().microsecondsSinceEpoch}',
                        label: TextEditingController(),
                        weight: TextEditingController(),
                      ));
                    }),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Add category'),
                  ),
                  Text(
                    'Total: ${total.toStringAsFixed(0)}%',
                    style: ObservatoryType.mono(
                      context,
                      size: 12.5,
                      weight: FontWeight.w700,
                      color: total > 100 ? c.critical : c.ink,
                    ),
                  ),
                ],
              ),
              if (_err != null) ...[
                const SizedBox(height: 6),
                Text(_err!, style: TextStyle(fontSize: 13, color: c.critical)),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: (_saving || total > 100) ? null : _save,
                    child: _saving ? const BusyLabel('Saving…') : const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
