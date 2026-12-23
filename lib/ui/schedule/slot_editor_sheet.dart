import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'schedule_screen.dart';
import 'slot_editor_fields.dart';

/// Opens the unified Add / Edit / Delete weekly class editor.
///
/// Renders as a centered dialog (`maxWidth: 460`) on desktop/tablet (`>= 600px`)
/// and as a keyboard-safe modal bottom sheet (`maxHeight: 0.90`) on compact
/// screens (`< 600px`).
Future<void> showSlotEditor(
  BuildContext context, {
  required AppState appState,
  ScheduleSlot? existing,
  required Future<void> Function(ScheduleSlot slot, {String? newCourseName})
      onSave,
  Future<void> Function(ScheduleSlot deleted)? onDelete,
}) {
  final form = _SlotEditorForm(
    appState: appState,
    existing: existing,
    onSave: onSave,
    onDelete: onDelete,
  );
  if (MediaQuery.sizeOf(context).width >= 600) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.obs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: ctx.obs.hairline),
        ),
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: FocusTraversalGroup(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: form,
            ),
          ),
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
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.90,
        ),
        decoration: BoxDecoration(
          color: ctx.obs.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border.all(color: ctx.obs.hairline),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: ctx.obs.hairlineStrong,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: form,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SlotEditorForm extends StatefulWidget {
  const _SlotEditorForm({
    required this.appState,
    required this.existing,
    required this.onSave,
    required this.onDelete,
  });

  final AppState appState;
  final ScheduleSlot? existing;
  final Future<void> Function(ScheduleSlot slot, {String? newCourseName}) onSave;
  final Future<void> Function(ScheduleSlot deleted)? onDelete;

  @override
  State<_SlotEditorForm> createState() => _SlotEditorFormState();
}

class _SlotEditorFormState extends State<_SlotEditorForm> {
  static const _baseTypes = ['Lecture', 'Lab', 'Tutorial', 'Section', 'None'];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _newCourseCtrl;
  late final TextEditingController _startCtrl;
  late final TextEditingController _endCtrl;
  late final TextEditingController _roomCtrl;

  late final List<String> _slotTypes;
  late final bool _orphanedCourse;
  late String _courseId;
  late int _dayIndex;
  late String _slotType;
  late WeekParity _weekParity;
  bool _busy = false;
  bool _validatedOnce = false;
  String? _errorMessage;

  bool get _isEdit => widget.existing != null;
  bool get _creatingCourse =>
      _courseId == kSlotNewCourseSentinel || widget.appState.courses.isEmpty;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final courses = widget.appState.courses;
    final matched =
        ex == null ? null : widget.appState.schedule.findCourse(ex.courseId);
    _orphanedCourse = ex != null && matched == null;
    _courseId = ex != null
        ? (matched?.id ?? kSlotNewCourseSentinel)
        : (courses.isNotEmpty ? courses.first.id : kSlotNewCourseSentinel);
    _newCourseCtrl = TextEditingController(
      text: _orphanedCourse ? ex!.courseId : '',
    );
    _dayIndex = ex?.dayIndex.clamp(0, 6) ?? 0;
    _startCtrl = TextEditingController(text: ex?.startTime ?? '09:00');
    _endCtrl = TextEditingController(text: ex?.endTime ?? '10:30');
    _roomCtrl = TextEditingController(text: ex?.room ?? '');

    final existingType = ex?.slotType?.trim();
    if (existingType != null &&
        existingType.isNotEmpty &&
        !_baseTypes.contains(existingType)) {
      _slotTypes = [existingType, ..._baseTypes];
      _slotType = existingType;
    } else {
      _slotTypes = _baseTypes;
      _slotType = ex == null
          ? 'Lecture'
          : (existingType != null && existingType.isNotEmpty
                ? existingType
                : 'None');
    }
    _weekParity = ex?.weekParity ?? WeekParity.every;
  }

  @override
  void dispose() {
    _newCourseCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _roomCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTime(TextEditingController ctrl) async {
    final mins = parseStrictMinutes(ctrl.text);
    final picked = await showTimePicker(
      context: context,
      initialTime: mins != null
          ? TimeOfDay(hour: mins ~/ 60, minute: mins % 60)
          : const TimeOfDay(hour: 9, minute: 0),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    ctrl.text = _fmt(picked.hour * 60 + picked.minute);
    _formKey.currentState?.validate();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _validatedOnce = true;
      _errorMessage = null;
    });
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final startMin = parseStrictMinutes(_startCtrl.text)!;
    final endMin = parseStrictMinutes(_endCtrl.text)!;
    final newName = _creatingCourse ? _newCourseCtrl.text.trim() : null;
    final cid = _creatingCourse
        ? newName!.replaceAll(RegExp(r'\s+'), ' ').toUpperCase()
        : _courseId;

    final slot = ScheduleSlot(
      id: widget.existing?.id ??
          'slot:${DateTime.now().microsecondsSinceEpoch}',
      courseId: cid,
      dayIndex: _dayIndex,
      startTime: _fmt(startMin),
      endTime: _fmt(endMin),
      room: _roomCtrl.text.trim().isEmpty ? null : _roomCtrl.text.trim(),
      slotType: _slotType == 'None' ? null : _slotType,
      group: widget.existing?.group,
      weekParity: _weekParity,
    );

    setState(() => _busy = true);
    try {
      await widget.onSave(slot, newCourseName: newName);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Could not save class: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (_busy || ex == null || widget.onDelete == null) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await widget.onDelete!(ex);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _errorMessage = 'Could not delete class: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCourse = _creatingCourse
        ? null
        : widget.appState.schedule.findCourse(_courseId);
    final accent =
        parseHexColor(activeCourse?.colorHex ?? kDefaultCourseColorHex);

    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUnfocus,
      child: SlotEditorFields(
        courses: widget.appState.courses,
        selectedCourseId: _courseId,
        creatingCourse: _creatingCourse,
        orphanedCourse: _orphanedCourse,
        dayIndex: _dayIndex,
        slotType: _slotType,
        slotTypes: _slotTypes,
        weekParity: _weekParity,
        newCourseCtrl: _newCourseCtrl,
        startCtrl: _startCtrl,
        endCtrl: _endCtrl,
        roomCtrl: _roomCtrl,
        accentColor: accent,
        isEdit: _isEdit,
        busy: _busy,
        errorMessage: _errorMessage,
        onCourseChanged: (v) => setState(() => _courseId = v),
        onDayChanged: (v) => setState(() => _dayIndex = v),
        onTypeChanged: (v) => setState(() => _slotType = v),
        onParityChanged: (v) => setState(() => _weekParity = v),
        onStartChanged: (_) {
          if (_validatedOnce) _formKey.currentState?.validate();
        },
        onPickTime: _pickTime,
        onSubmit: _submit,
        onCancel: () => Navigator.of(context).pop(),
        onDelete: widget.onDelete == null ? null : _delete,
      ),
    );
  }

  static String _fmt(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
}
