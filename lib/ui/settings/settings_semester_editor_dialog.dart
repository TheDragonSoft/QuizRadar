import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Opens Create (`existing == null`) or Edit Semester dialog (`UC-01.3`, `UC-01.4`)
/// with live `"This week is Week A / Week B"` preview for the Week A anchor.
Future<void> showSemesterEditorDialog(
  BuildContext context, {
  Semester? existing,
  required ValueChanged<String> onStatus,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _SemesterEditorDialog(existing: existing, onStatus: onStatus),
  );
}

class _SemesterEditorDialog extends ConsumerStatefulWidget {
  const _SemesterEditorDialog({this.existing, required this.onStatus});

  final Semester? existing;
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<_SemesterEditorDialog> createState() =>
      _SemesterEditorDialogState();
}

class _SemesterEditorDialogState extends ConsumerState<_SemesterEditorDialog> {
  late final TextEditingController _nameCtrl;
  String? _startIso;
  String? _endIso;
  String? _anchorIso;
  bool _setActiveNow = true;
  bool _copyCourses = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _startIso = e?.startDateIso;
    _endIso = e?.endDateIso;
    _anchorIso = e?.weekAAnchorIso;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String _fmtIso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate(String? current, ValueChanged<String?> onPicked) async {
    final init = (current != null ? DateTime.tryParse(current) : null) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) setState(() => onPicked(_fmtIso(picked)));
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notifier = ref.read(semesterNotifierProvider.notifier);
      final e = widget.existing;
      if (e == null) {
        await notifier.createSemester(
          name: _nameCtrl.text,
          startDateIso: _startIso,
          endDateIso: _endIso,
          weekAAnchorIso: _anchorIso,
          setActiveNow: _setActiveNow,
          copyCoursesFromPrevious: _copyCourses,
        );
        widget.onStatus('Created semester "${_nameCtrl.text.trim()}".');
      } else {
        await notifier.editSemester(
          semesterId: e.id,
          name: _nameCtrl.text,
          startDateIso: _startIso,
          endDateIso: _endIso,
          weekAAnchorIso: _anchorIso,
          clearStartDate: _startIso == null,
          clearEndDate: _endIso == null,
          clearWeekAAnchor: _anchorIso == null,
        );
        widget.onStatus('Updated semester "${_nameCtrl.text.trim()}".');
      }
      if (mounted) Navigator.pop(context);
    } catch (err) {
      if (mounted) {
        setState(() {
          _error = err is FieldValidationException
              ? err.firstMessage
              : err.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isEdit = widget.existing != null;
    final liveParity = weekParityForSemesterDate(
      DateTime.now(),
      weekAAnchorIso: _anchorIso,
    );
    final parityText = liveParity == WeekParity.weekA ? 'Week A' : 'Week B';

    return AlertDialog(
      title: Text(isEdit ? 'Edit semester' : 'New semester'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameCtrl,
                autofocus: !isEdit,
                decoration: const InputDecoration(
                  labelText: 'Semester name',
                  hintText: 'Spring 2027',
                ),
              ),
              const SizedBox(height: 12),
              _DateRow(
                label: 'Start date (optional)',
                value: _startIso,
                onPick: () => _pickDate(_startIso, (v) => _startIso = v),
                onClear: () => setState(() => _startIso = null),
              ),
              const SizedBox(height: 8),
              _DateRow(
                label: 'End date (optional)',
                value: _endIso,
                onPick: () => _pickDate(_endIso, (v) => _endIso = v),
                onClear: () => setState(() => _endIso = null),
              ),
              const SizedBox(height: 8),
              _DateRow(
                label: 'Week A anchor Monday (optional)',
                value: _anchorIso,
                onPick: () => _pickDate(_anchorIso, (v) => _anchorIso = v),
                onClear: () => setState(() => _anchorIso = null),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: ObservatoryRadius.chip,
                  border: Border.all(color: c.hairline),
                ),
                child: Text(
                  'Live parity preview: This week is $parityText'
                  '${_anchorIso == null ? ' (ISO week default)' : ''}.',
                  style: ObservatoryType.mono(context, size: 11.5, color: c.ink),
                ),
              ),
              if (!isEdit) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _setActiveNow,
                  onChanged: (v) => setState(() => _setActiveNow = v ?? true),
                  title: const Text('Switch to this semester now', style: TextStyle(fontSize: 13.5)),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _copyCourses,
                  onChanged: (v) => setState(() => _copyCourses = v ?? false),
                  title: const Text('Copy courses from current semester', style: TextStyle(fontSize: 13.5)),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(fontSize: 12.8, color: c.critical)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving ? const BusyLabel('Saving…') : Text(isEdit ? 'Save' : 'Create'),
        ),
      ],
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({
    required this.label,
    required this.value,
    required this.onPick,
    required this.onClear,
  });

  final String label;
  final String? value;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: c.inkMuted)),
              Text(
                value ?? kUnknownDisplay,
                style: ObservatoryType.mono(context, size: 13, color: c.ink),
              ),
            ],
          ),
        ),
        TextButton(onPressed: onPick, child: const Text('Pick')),
        if (value != null)
          IconButton(
            tooltip: 'Clear $label',
            onPressed: onClear,
            icon: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
          ),
      ],
    );
  }
}
