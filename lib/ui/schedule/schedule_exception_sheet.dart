import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/schedule_resolver.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import 'schedule_screen.dart';

/// Opens the Per-Date Exception sheet (`UC-03.6` Cancel, `UC-03.7` Move Time/Room)
/// or One-Off Extra Session sheet (`UC-03.8`).
Future<void> showScheduleExceptionSheet(
  BuildContext context, {
  ResolvedClassSession? session,
  String? initialDateIso,
  VoidCallback? onEditRecurringSlot,
}) {
  final body = _ExceptionSheetBody(
    session: session,
    initialDateIso: initialDateIso,
    onEditRecurringSlot: onEditRecurringSlot,
  );
  if (MediaQuery.sizeOf(context).width >= 600) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.obs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: ObservatoryRadius.sheet,
          side: BorderSide(color: ctx.obs.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: body,
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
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
        child: body,
      ),
    ),
  );
}

class _ExceptionSheetBody extends ConsumerStatefulWidget {
  const _ExceptionSheetBody({
    this.session,
    this.initialDateIso,
    this.onEditRecurringSlot,
  });

  final ResolvedClassSession? session;
  final String? initialDateIso;
  final VoidCallback? onEditRecurringSlot;

  @override
  ConsumerState<_ExceptionSheetBody> createState() => _ExceptionSheetBodyState();
}

class _ExceptionSheetBodyState extends ConsumerState<_ExceptionSheetBody> {
  bool get _isExtra => widget.session == null || widget.session!.isExtra;

  late ScheduleExceptionKind _kind = _isExtra
      ? ScheduleExceptionKind.extraSession
      : (widget.session!.exception?.kind ?? ScheduleExceptionKind.rescheduled);
  late final TextEditingController _dateCtrl = TextEditingController(
    text: widget.session?.dateIso ??
        widget.initialDateIso ??
        ScheduleResolver.formatDateIso(DateTime.now()),
  );
  late final TextEditingController _startCtrl = TextEditingController(
    text: widget.session?.startTime ?? '10:00',
  );
  late final TextEditingController _endCtrl = TextEditingController(
    text: widget.session?.endTime ?? '11:30',
  );
  late final TextEditingController _roomCtrl = TextEditingController(
    text: widget.session?.room ?? '',
  );
  late final TextEditingController _reasonCtrl = TextEditingController(
    text: widget.session?.exception?.reason ?? '',
  );
  late String? _courseId =
      widget.session?.isExtra == true ? widget.session!.courseId : null;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _dateCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _roomCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final dateIso = _dateCtrl.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateIso)) {
      setState(() => _error = 'Enter a valid date (YYYY-MM-DD).');
      return;
    }

    String? start;
    String? end;
    if (_kind != ScheduleExceptionKind.cancelled) {
      final sm = parseStrictMinutes(_startCtrl.text);
      final em = parseStrictMinutes(_endCtrl.text);
      if (sm == null || em == null || em <= sm) {
        setState(() => _error = 'End time must be after start time (24-hour HH:MM).');
        return;
      }
      start = _startCtrl.text.trim();
      end = _endCtrl.text.trim();
    }

    final base = widget.session?.baseSlot;
    final slotId = _kind == ScheduleExceptionKind.extraSession
        ? 'extra:${_courseId ?? ''}'
        : (base?.id ?? widget.session?.exception?.slotId ?? '');
    if (_kind == ScheduleExceptionKind.extraSession && (_courseId == null || _courseId!.isEmpty)) {
      setState(() => _error = 'Choose a course for this extra session.');
      return;
    }

    final ex = ScheduleException(
      id: widget.session?.exception?.id ?? 'ex_${DateTime.now().microsecondsSinceEpoch}',
      slotId: slotId,
      dateIso: dateIso,
      kind: _kind,
      newStartTime: start,
      newEndTime: end,
      newRoom: _roomCtrl.text.trim().isEmpty ? null : _roomCtrl.text.trim(),
      reason: _reasonCtrl.text.trim().isEmpty ? null : _reasonCtrl.text.trim(),
    );

    setState(() { _saving = true; _error = null; });
    try {
      await ref.read(coursesNotifierProvider.notifier).saveException(ex);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString(); });
    }
  }

  Future<void> _revert() async {
    final ex = widget.session?.exception;
    if (ex == null || _saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(coursesNotifierProvider.notifier).deleteException(ex.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(coursesNotifierProvider).valueOrNull?.courses ?? const <Course>[];
    _courseId ??= courses.isNotEmpty ? courses.first.id : null;
    final c = context.obs;
    final isExtra = _isExtra;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isExtra
                ? (widget.session == null ? 'Add one-off extra session' : 'Edit extra session (${widget.session!.dateIso})')
                : '${widget.session!.courseName} (${widget.session!.dateIso})',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            isExtra
                ? 'Appears only on this date without changing your weekly template.'
                : 'Changes apply only to this date. Your recurring weekly slot stays intact.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          if (!isExtra) ...[
            SegmentedButton<ScheduleExceptionKind>(
              segments: const [
                ButtonSegment(value: ScheduleExceptionKind.rescheduled, label: Text('Move time / room')),
                ButtonSegment(value: ScheduleExceptionKind.cancelled, label: Text('Cancel date')),
              ],
              selected: {_kind == ScheduleExceptionKind.cancelled ? ScheduleExceptionKind.cancelled : ScheduleExceptionKind.rescheduled},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 12),
          ] else if (courses.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: courses.any((x) => x.id == _courseId) ? _courseId : courses.first.id,
              decoration: const InputDecoration(labelText: 'Course'),
              items: [
                for (final crs in courses)
                  DropdownMenuItem(value: crs.id, child: Text(crs.displayName, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _courseId = v),
            ),
            const SizedBox(height: 10),
            TextField(controller: _dateCtrl, decoration: const InputDecoration(labelText: 'Date (YYYY-MM-DD)')),
            const SizedBox(height: 10),
          ],
          if (_kind != ScheduleExceptionKind.cancelled) ...[
            Row(
              children: [
                Expanded(child: TextField(controller: _startCtrl, decoration: const InputDecoration(labelText: 'Start (HH:MM)'))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _endCtrl, decoration: const InputDecoration(labelText: 'End (HH:MM)'))),
              ],
            ),
            const SizedBox(height: 10),
            TextField(controller: _roomCtrl, decoration: const InputDecoration(labelText: 'Room (optional)')),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _reasonCtrl,
            decoration: const InputDecoration(labelText: 'Reason (optional)', hintText: 'e.g. Midterm review / National holiday'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 13, color: c.critical)),
          ],
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 8,
            spacing: 8,
            children: [
              if (widget.session?.exception != null)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _saving ? null : _revert,
                  child: Text(isExtra ? 'Delete extra session' : 'Reset to weekly'),
                )
              else if (widget.onEditRecurringSlot != null)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onEditRecurringSlot!();
                  },
                  child: const Text('Edit weekly slot'),
                )
              else
                const SizedBox.shrink(),
              Row(
                mainAxisSize: MainAxisSize.min,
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
