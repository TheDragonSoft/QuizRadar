import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Opens the Add / Edit Assessment modal sheet (`UC-04.3`, `UC-04.4`).
Future<void> showAssessmentFormSheet(
  BuildContext context, {
  Assessment? existing,
  String? preselectedCourseId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (ctx) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
    child: Container(
      decoration: BoxDecoration(
        color: ctx.obs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border.all(color: ctx.obs.hairline),
      ),
      child: _AssessmentFormBody(
        existing: existing,
        preselectedCourseId: preselectedCourseId,
      ),
    ),
  ),
);

class _AssessmentFormBody extends ConsumerStatefulWidget {
  const _AssessmentFormBody({this.existing, this.preselectedCourseId});

  final Assessment? existing;
  final String? preselectedCourseId;

  @override
  ConsumerState<_AssessmentFormBody> createState() => _AssessmentFormBodyState();
}

class _AssessmentFormBodyState extends ConsumerState<_AssessmentFormBody> {
  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.existing?.title ?? '',
  );
  late final TextEditingController _dateCtrl = TextEditingController(
    text: widget.existing?.dateIso ?? '',
  );
  late final TextEditingController _startCtrl = TextEditingController(
    text: widget.existing?.startTime ?? '',
  );
  late final TextEditingController _endCtrl = TextEditingController(
    text: widget.existing?.endTime ?? '',
  );
  late final TextEditingController _roomCtrl = TextEditingController(
    text: widget.existing?.room ?? '',
  );
  late final TextEditingController _weightCtrl = TextEditingController(
    text: widget.existing?.weightPercent?.toString() ?? '',
  );
  late String? _courseId = widget.existing?.courseId ?? widget.preselectedCourseId;
  late AssessmentType _type = widget.existing?.type ?? AssessmentType.classQuiz;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _dateCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _roomCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final init = DateTime.tryParse(_dateCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(init.year - 2),
      lastDate: DateTime(init.year + 3),
    );
    if (picked == null || !mounted) return;
    _dateCtrl.text =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() => _error = null);
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    final dateIso = _opt(_dateCtrl.text);
    final startTime = _opt(_startCtrl.text);
    final endTime = _opt(_endCtrl.text);
    final room = _opt(_roomCtrl.text);
    final weightRaw = _opt(_weightCtrl.text);
    final weight = weightRaw == null ? null : double.tryParse(weightRaw);

    if (title.length < 2) {
      setState(() => _error = 'Enter a title (at least 2 characters).');
      return;
    }
    if (startTime != null && dateIso == null) {
      setState(() => _error = 'Pick a date before setting a start time.');
      return;
    }
    if (weightRaw != null && (weight == null || weight < 0 || weight > 100)) {
      setState(() => _error = 'Weight must be a number between 0 and 100.');
      return;
    }

    setState(() { _saving = true; _error = null; });
    try {
      final radar = ref.read(radarNotifierProvider.notifier);
      final courses = ref.read(coursesNotifierProvider).valueOrNull?.courses ?? const <Course>[];
      final courseName = courses.cast<Course?>().firstWhere((c) => c?.id == _courseId, orElse: () => null)?.displayName;

      if (widget.existing == null) {
        await radar.createManualAssessment(
          courseId: _courseId,
          courseName: courseName,
          title: title,
          type: _type,
          dateIso: dateIso,
          startTime: startTime,
          endTime: endTime,
          room: room,
          weightPercent: weight,
        );
      } else {
        await radar.editAssessment(
          assessmentId: widget.existing!.id,
          title: title,
          type: _type,
          dateIso: dateIso,
          clearDateIso: dateIso == null,
          startTime: startTime,
          clearStartTime: startTime == null,
          endTime: endTime,
          clearEndTime: endTime == null,
          room: room,
          clearRoom: room == null,
          weightPercent: weight,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString(); });
    }
  }

  static String? _opt(String raw) { final t = raw.trim(); return t.isEmpty ? null : t; }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(coursesNotifierProvider).valueOrNull?.courses ?? const <Course>[];
    final c = context.obs;
    final isEdit = widget.existing != null;
    final isSynced = isEdit && widget.existing!.source != AssessmentSource.manual;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isEdit ? 'Edit assessment' : 'Add assessment', style: Theme.of(context).textTheme.titleLarge),
          if (isSynced) ...[
            const SizedBox(height: 4),
            Text(
              'Edited fields are saved as your personal override and will not be overwritten by future syncs.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Quiz 2 — Normalization'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<AssessmentType>(
                  isExpanded: true,
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: [
                    for (final t in AssessmentType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) { if (v != null) setState(() => _type = v); },
                ),
              ),
              if (courses.isNotEmpty) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue: courses.any((x) => x.id == _courseId) ? _courseId : null,
                    decoration: const InputDecoration(labelText: 'Course'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('None')),
                      for (final crs in courses)
                        DropdownMenuItem<String?>(
                          value: crs.id,
                          child: Text(crs.displayName, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _courseId = v),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _dateCtrl,
                  decoration: InputDecoration(
                    labelText: 'Date (optional)',
                    hintText: 'YYYY-MM-DD',
                    suffixIcon: IconButton(
                      tooltip: 'Pick date',
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _roomCtrl,
                  decoration: const InputDecoration(labelText: 'Room (optional)', hintText: 'e.g. B204'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _startCtrl,
                  decoration: const InputDecoration(labelText: 'Start (HH:MM)', hintText: '10:00'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _endCtrl,
                  decoration: const InputDecoration(labelText: 'End (HH:MM)', hintText: '11:30'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _weightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Weight %'),
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 13, color: c.critical)),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: _saving ? null : _save,
                child: _saving ? const BusyLabel('Saving…') : const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
