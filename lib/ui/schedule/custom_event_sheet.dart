import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'schedule_screen.dart';

/// Add / Edit / Delete personal calendar event sheet (`UC-03.9`).
Future<void> showCustomEventSheet(
  BuildContext context, {
  CustomCalendarEvent? existing,
  String? initialDateIso,
}) => showObservatorySheet<void>(
  context,
  builder: (_) => ObservatorySheetFrame(
    title: existing != null ? 'Edit personal event' : 'Add personal event',
    showCloseButton: true,
    contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
    child: _CustomEventBody(existing: existing, initialDateIso: initialDateIso),
  ),
);

class _CustomEventBody extends ConsumerStatefulWidget {
  const _CustomEventBody({this.existing, this.initialDateIso});
  final CustomCalendarEvent? existing;
  final String? initialDateIso;

  @override
  ConsumerState<_CustomEventBody> createState() => _CustomEventBodyState();
}

class _CustomEventBodyState extends ConsumerState<_CustomEventBody> {
  late final TextEditingController _titleCtrl, _dateCtrl, _startCtrl, _endCtrl, _roomCtrl, _notesCtrl;
  String? _error;
  bool _saving = false;
  bool _isDirty = false;

  void _markDirty() { if (!_isDirty) setState(() => _isDirty = true); }

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '')..addListener(_markDirty);
    _dateCtrl = TextEditingController(
      text: widget.existing?.dateIso ?? widget.initialDateIso ?? ScheduleResolver.formatDateIso(DateTime.now()),
    )..addListener(_markDirty);
    _startCtrl = TextEditingController(text: widget.existing?.startTime ?? '');
    _endCtrl = TextEditingController(text: widget.existing?.endTime ?? '');
    _roomCtrl = TextEditingController(text: widget.existing?.room ?? '')..addListener(_markDirty);
    _notesCtrl = TextEditingController(text: widget.existing?.notes ?? '')..addListener(_markDirty);
  }

  @override
  void dispose() {
    for (final c in [_titleCtrl, _dateCtrl, _startCtrl, _endCtrl, _roomCtrl, _notesCtrl]) { c.dispose(); }
    super.dispose();
  }

  Future<void> _pickDate() async {
    ObservatoryHaptics.selection();
    final parsed = DateTime.tryParse(_dateCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context, initialDate: parsed, firstDate: DateTime(2020), lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() { _dateCtrl.text = ScheduleResolver.formatDateIso(picked); _isDirty = true; });
  }

  Future<void> _pickTime(TextEditingController ctrl, int fallbackHour) async {
    ObservatoryHaptics.selection();
    final mins = parseStrictMinutes(ctrl.text);
    final picked = await showTimePicker(
      context: context,
      initialTime: mins != null ? TimeOfDay(hour: mins ~/ 60, minute: mins % 60) : TimeOfDay(hour: fallbackHour, minute: 0),
      builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !mounted) return;
    setState(() {
      ctrl.text = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      _isDirty = true; _error = null;
    });
  }

  void _clearTime(TextEditingController ctrl) {
    ObservatoryHaptics.selection();
    setState(() { ctrl.clear(); _isDirty = true; _error = null; });
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text('Your edits to this personal event have not been saved yet.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Discard')),
        ],
      ),
    );
    if (discard == true && mounted) { setState(() => _isDirty = false); Navigator.of(context).pop(); }
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim(), dateIso = _dateCtrl.text.trim();
    final start = _startCtrl.text.trim(), end = _endCtrl.text.trim();
    if (title.isEmpty || title.length > 100) { setState(() => _error = 'Enter a title (1–100 characters).'); return; }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateIso)) { setState(() => _error = 'Enter a valid date (YYYY-MM-DD).'); return; }
    if (start.isNotEmpty || end.isNotEmpty) {
      final sm = parseStrictMinutes(start), em = parseStrictMinutes(end);
      if (sm == null || em == null || em <= sm) {
        setState(() => _error = 'Set both start and end times (end after start), or clear both for an all-day event.');
        return;
      }
    }
    final ev = CustomCalendarEvent(
      id: widget.existing?.id ?? 'ev_${DateTime.now().microsecondsSinceEpoch}',
      title: title, dateIso: dateIso,
      startTime: start.isEmpty ? null : start, endTime: end.isEmpty ? null : end,
      room: _roomCtrl.text.trim().isEmpty ? null : _roomCtrl.text.trim(),
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
    );
    setState(() { _saving = true; _error = null; });
    try {
      await ref.read(radarNotifierProvider.notifier).saveCustomEvent(ev);
      ObservatoryHaptics.confirm();
      if (mounted) { _isDirty = false; Navigator.of(context).pop(); }
    } catch (_) {
      if (mounted) setState(() { _saving = false; _error = 'Could not save this event. Try again.'; });
    }
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (ex == null || _saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(radarNotifierProvider.notifier).deleteCustomEvent(ex.id);
      ObservatoryHaptics.destructive();
      if (mounted) { _isDirty = false; Navigator.of(context).pop(); }
    } catch (_) {
      if (mounted) setState(() { _saving = false; _error = 'Could not delete this event. Try again.'; });
    }
  }

  Widget _timeField(BuildContext context, String label, TextEditingController ctrl, int fallbackHour) {
    final hasVal = ctrl.text.trim().isNotEmpty;
    const minHit = BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin);
    return Semantics(
      button: true, label: 'Pick ${label.toLowerCase()} time, current ${hasVal ? ctrl.text : "not set"}',
      child: TextField(
        controller: ctrl, readOnly: true, onTap: () => _pickTime(ctrl, fallbackHour),
        style: ObservatoryType.mono(context, size: 13.5, color: context.obs.ink),
        decoration: InputDecoration(
          labelText: '$label (optional)', hintText: '—',
          suffixIcon: hasVal
              ? IconButton(tooltip: 'Clear ${label.toLowerCase()} time', constraints: minHit, onPressed: () => _clearTime(ctrl), icon: const Icon(Icons.close_rounded, size: 18))
              : IconButton(tooltip: 'Pick ${label.toLowerCase()} time', constraints: minHit, onPressed: () => _pickTime(ctrl, fallbackHour), icon: const Icon(Icons.schedule_rounded, size: 18)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    const minHit = BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin);
    return PopScope(
      canPop: !_isDirty && !_saving,
      onPopInvokedWithResult: (didPop, _) { if (!didPop && !_saving) _confirmDiscard(); },
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Study group at library')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Semantics(
                button: true,
                label: 'Pick date, current ${_dateCtrl.text}',
                child: TextField(
                  controller: _dateCtrl, readOnly: true, onTap: _pickDate,
                  style: ObservatoryType.mono(context, size: 13.5, color: c.ink),
                  decoration: InputDecoration(
                    labelText: 'Date',
                    suffixIcon: IconButton(tooltip: 'Pick date', constraints: minHit, onPressed: _pickDate, icon: const Icon(Icons.calendar_today_rounded, size: 16)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: _roomCtrl, decoration: const InputDecoration(labelText: 'Location (optional)'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _timeField(context, 'Start', _startCtrl, 14)),
            const SizedBox(width: 10),
            Expanded(child: _timeField(context, 'End', _endCtrl, 16)),
          ]),
          const SizedBox(height: 10),
          TextField(controller: _notesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: TextStyle(fontSize: 13, color: c.critical))],
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            if (widget.existing != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.critical, minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                onPressed: _saving ? null : _delete, child: const Text('Delete'),
              )
            else const SizedBox.shrink(),
            Row(children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                onPressed: _saving ? null : () => Navigator.of(context).maybePop(), child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                onPressed: _saving ? null : _save, child: _saving ? const BusyLabel('Saving…') : const Text('Save'),
              ),
            ]),
          ]),
        ]),
      ),
    );
  }
}
