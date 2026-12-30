import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'assessment_form_pickers.dart';

/// Opens the Add / Edit Assessment modal sheet (`UC-04.3`, `UC-04.4`).
Future<void> showAssessmentFormSheet(
  BuildContext context, {
  Assessment? existing,
  String? preselectedCourseId,
}) {
  final isEdit = existing != null;
  final isSynced = isEdit && existing.source != AssessmentSource.manual;
  return showObservatorySheet<void>(
    context,
    builder: (ctx) => ObservatorySheetFrame(
      title: isEdit ? 'Edit assessment' : 'Add assessment',
      subtitle: isSynced
          ? 'Edited fields are saved as your personal override and will not be overwritten by future syncs.'
          : null,
      showCloseButton: true,
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: _AssessmentFormBody(
        existing: existing,
        preselectedCourseId: preselectedCourseId,
      ),
    ),
  );
}

class _AssessmentFormBody extends ConsumerStatefulWidget {
  const _AssessmentFormBody({this.existing, this.preselectedCourseId});

  final Assessment? existing;
  final String? preselectedCourseId;

  @override
  ConsumerState<_AssessmentFormBody> createState() => _AssessmentFormBodyState();
}

class _AssessmentFormBodyState extends ConsumerState<_AssessmentFormBody> {
  late final TextEditingController _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
  late final TextEditingController _roomCtrl = TextEditingController(text: widget.existing?.room ?? '');
  late final TextEditingController _weightCtrl = TextEditingController(text: widget.existing?.weightPercent?.toString() ?? '');
  late String? _dateIso = widget.existing?.dateIso;
  late String? _startTime = widget.existing?.startTime;
  late String? _endTime = widget.existing?.endTime;
  late String? _courseId = widget.existing?.courseId ?? widget.preselectedCourseId;
  late AssessmentType _type = widget.existing?.type ?? AssessmentType.classQuiz;
  String? _error;
  bool _saving = false;
  bool _allowPop = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl.addListener(_onFieldChanged);
    _roomCtrl.addListener(_onFieldChanged);
    _weightCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _titleCtrl..removeListener(_onFieldChanged)..dispose();
    _roomCtrl..removeListener(_onFieldChanged)..dispose();
    _weightCtrl..removeListener(_onFieldChanged)..dispose();
    super.dispose();
  }

  bool get _isDirty {
    if (_allowPop) return false;
    final e = widget.existing;
    final initCourse = e?.courseId ?? widget.preselectedCourseId;
    final initType = e?.type ?? AssessmentType.classQuiz;
    return _titleCtrl.text.trim() != (e?.title ?? '').trim() ||
        _opt(_roomCtrl.text) != _opt(e?.room ?? '') ||
        _opt(_weightCtrl.text) != _opt(e?.weightPercent?.toString() ?? '') ||
        _dateIso != e?.dateIso ||
        _startTime != e?.startTime ||
        _endTime != e?.endTime ||
        _courseId != initCourse ||
        _type != initType;
  }

  Future<void> _handlePopInvoked(bool didPop, Object? _) async {
    if (didPop || !_isDirty) return;
    final discard = await showObservatoryConfirmDialog(
      context,
      title: 'Discard changes?',
      body: 'Your edits to this assessment have not been saved yet.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    if (discard && mounted) {
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
    }
  }

  Future<void> _pickDate() async {
    final init = (_dateIso != null ? DateTime.tryParse(_dateIso!) : null) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context, initialDate: init, firstDate: DateTime(init.year - 2), lastDate: DateTime(init.year + 3),
    );
    if (picked == null || !mounted) return;
    setState(() { _dateIso = AssessmentDatePickerField.toIsoDate(picked); _error = null; });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final init = AssessmentTimePickerField.parseTimeOfDay(isStart ? _startTime : _endTime) ?? const TimeOfDay(hour: 10, minute: 0);
    final picked = await showTimePicker(context: context, initialTime: init);
    if (picked == null || !mounted) return;
    setState(() {
      final formatted = AssessmentTimePickerField.formatTimeOfDay(picked);
      if (isStart) { _startTime = formatted; } else { _endTime = formatted; }
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    final room = _opt(_roomCtrl.text);
    final weightRaw = _opt(_weightCtrl.text);
    final weight = weightRaw == null ? null : double.tryParse(weightRaw);

    if (title.length < 2) {
      setState(() => _error = 'Enter a title (at least 2 characters).');
      return;
    }
    if (_startTime != null && _dateIso == null) {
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
      final courseName = courses
          .cast<Course?>()
          .firstWhere((c) => c?.id == _courseId, orElse: () => null)
          ?.displayName;

      if (widget.existing == null) {
        await radar.createManualAssessment(
          courseId: _courseId, courseName: courseName, title: title, type: _type,
          dateIso: _dateIso, startTime: _startTime, endTime: _endTime, room: room, weightPercent: weight,
        );
      } else {
        await radar.editAssessment(
          assessmentId: widget.existing!.id, title: title, type: _type,
          dateIso: _dateIso, clearDateIso: _dateIso == null,
          startTime: _startTime, clearStartTime: _startTime == null,
          endTime: _endTime, clearEndTime: _endTime == null,
          room: room, clearRoom: room == null, weightPercent: weight,
        );
      }
      ObservatoryHaptics.confirm();
      if (mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save assessment. Check your inputs and try again.';
        });
      }
    }
  }

  static String? _opt(String raw) {
    final t = raw.trim();
    return t.isEmpty ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(coursesNotifierProvider).valueOrNull?.courses ?? const <Course>[];
    final c = context.obs;

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: _handlePopInvoked,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                hintText: 'e.g. Quiz 2 — Normalization',
              ),
            ),
            const SizedBox(height: 12),
            AssessmentTypeCourseRow(
              type: _type,
              courseId: _courseId,
              courses: courses,
              onTypeChanged: (v) => setState(() => _type = v),
              onCourseChanged: (v) => setState(() => _courseId = v),
            ),
            const SizedBox(height: 12),
            AssessmentDatePickerField(
              dateIso: _dateIso,
              onPickDate: _pickDate,
              onQuickSelect: (iso) => setState(() { _dateIso = iso; _error = null; }),
              onClear: () => setState(() { _dateIso = null; _error = null; }),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AssessmentTimePickerField(
                    label: 'Start time',
                    time24h: _startTime,
                    onPickTime: () => _pickTime(isStart: true),
                    onClear: () => setState(() { _startTime = null; _error = null; }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AssessmentTimePickerField(
                    label: 'End time',
                    time24h: _endTime,
                    onPickTime: () => _pickTime(isStart: false),
                    onClear: () => setState(() { _endTime = null; _error = null; }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _roomCtrl,
                    decoration: const InputDecoration(labelText: 'Room (optional)', hintText: 'e.g. B204'),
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
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                  onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                  onPressed: _saving ? null : _save,
                  child: _saving ? const BusyLabel('Saving…') : const Text('Save assessment'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
