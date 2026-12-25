import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'schedule_screen.dart';

/// Add / Edit / Delete personal calendar event sheet (`UC-03.9`).
Future<void> showCustomEventSheet(
  BuildContext context, {
  CustomCalendarEvent? existing,
  String? initialDateIso,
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
      child: _CustomEventBody(existing: existing, initialDateIso: initialDateIso),
    ),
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
  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.existing?.title ?? '',
  );
  late final TextEditingController _dateCtrl = TextEditingController(
    text: widget.existing?.dateIso ??
        widget.initialDateIso ??
        ScheduleResolver.formatDateIso(DateTime.now()),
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
  late final TextEditingController _notesCtrl = TextEditingController(
    text: widget.existing?.notes ?? '',
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _dateCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _roomCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    final dateIso = _dateCtrl.text.trim();
    final start = _startCtrl.text.trim();
    final end = _endCtrl.text.trim();

    if (title.isEmpty || title.length > 100) {
      setState(() => _error = 'Enter a title (1–100 characters).');
      return;
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateIso)) {
      setState(() => _error = 'Enter a valid date (YYYY-MM-DD).');
      return;
    }
    if (start.isNotEmpty || end.isNotEmpty) {
      final sm = parseStrictMinutes(start);
      final em = parseStrictMinutes(end);
      if (sm == null || em == null || em <= sm) {
        setState(() => _error = 'Set both start and end times (24-hour HH:MM, end after start), or leave both blank for All-Day.');
        return;
      }
    }

    final ev = CustomCalendarEvent(
      id: widget.existing?.id ?? 'ev_${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      dateIso: dateIso,
      startTime: start.isEmpty ? null : start,
      endTime: end.isEmpty ? null : end,
      room: _roomCtrl.text.trim().isEmpty ? null : _roomCtrl.text.trim(),
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
    );

    setState(() { _saving = true; _error = null; });
    try {
      await ref.read(radarNotifierProvider.notifier).saveCustomEvent(ev);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString(); });
    }
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (ex == null || _saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(radarNotifierProvider.notifier).deleteCustomEvent(ex.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isEdit = widget.existing != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isEdit ? 'Edit personal event' : 'Add personal event', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Study group at library'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _roomCtrl, decoration: const InputDecoration(labelText: 'Location (optional)'))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _startCtrl, decoration: const InputDecoration(labelText: 'Start (optional)', hintText: '14:00'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _endCtrl, decoration: const InputDecoration(labelText: 'End (optional)', hintText: '16:00'))),
            ],
          ),
          const SizedBox(height: 10),
          TextField(controller: _notesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 13, color: c.critical)),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (isEdit)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: c.critical, minimumSize: const Size(0, 44)),
                  onPressed: _saving ? null : _delete,
                  child: const Text('Delete'),
                )
              else
                const SizedBox.shrink(),
              Row(
                children: [
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: _saving ? null : _save,
                    child: _saving ? const BusyLabel('Saving…') : const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
