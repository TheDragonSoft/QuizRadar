import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'schedule_screen.dart';

const String kSlotNewCourseSentinel = '__new_course__';

/// Clean static-labeled form fields & action bar for the unified class editor.
class SlotEditorFields extends StatelessWidget {
  const SlotEditorFields({
    super.key,
    required this.courses,
    required this.selectedCourseId,
    required this.creatingCourse,
    required this.orphanedCourse,
    required this.dayIndex,
    required this.slotType,
    required this.slotTypes,
    required this.weekParity,
    required this.newCourseCtrl,
    required this.startCtrl,
    required this.endCtrl,
    required this.roomCtrl,
    required this.accentColor,
    required this.isEdit,
    required this.busy,
    required this.errorMessage,
    required this.onCourseChanged,
    required this.onDayChanged,
    required this.onTypeChanged,
    required this.onParityChanged,
    required this.onStartChanged,
    required this.onPickTime,
    required this.onSubmit,
    required this.onCancel,
    this.onDelete,
  });

  static const dayNames = [
    'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
  ];

  final List<Course> courses;
  final String selectedCourseId, slotType;
  final bool creatingCourse, orphanedCourse, isEdit, busy;
  final int dayIndex;
  final List<String> slotTypes;
  final WeekParity weekParity;
  final TextEditingController newCourseCtrl, startCtrl, endCtrl, roomCtrl;
  final Color accentColor;
  final String? errorMessage;
  final ValueChanged<String> onCourseChanged, onTypeChanged, onStartChanged;
  final ValueChanged<int> onDayChanged;
  final ValueChanged<WeekParity> onParityChanged;
  final ValueChanged<TextEditingController> onPickTime;
  final VoidCallback onSubmit, onCancel;
  final VoidCallback? onDelete;

  Widget _fieldLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(text, style: Theme.of(context).textTheme.labelMedium),
  );

  Widget _timeInput(
    BuildContext context, {
    required String label, required String hint, required TextEditingController controller,
    required String? Function(String?) validator, ValueChanged<String>? onChanged,
  }) {
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    const minHit = BoxConstraints(minWidth: ObservatoryTouch.mobileMin, minHeight: ObservatoryTouch.mobileMin);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _fieldLabel(context, label),
      Semantics(
        button: isCompact,
        label: isCompact ? 'Pick ${label.toLowerCase()} time, current ${controller.text.isEmpty ? "not set" : controller.text}' : null,
        child: TextFormField(
          controller: controller, readOnly: isCompact,
          keyboardType: isCompact ? null : TextInputType.datetime,
          textInputAction: isCompact ? null : TextInputAction.next,
          onTap: isCompact ? () => onPickTime(controller) : null, onChanged: onChanged,
          style: ObservatoryType.mono(context, size: 13.5, color: context.obs.ink),
          decoration: InputDecoration(
            hintText: hint, errorMaxLines: 3,
            suffixIcon: IconButton(
              tooltip: 'Pick ${label.toLowerCase()} time', constraints: minHit,
              onPressed: () => onPickTime(controller), icon: const Icon(Icons.schedule_rounded, size: 18),
            ),
          ),
          validator: validator,
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Container(
            width: 3,
            height: 20,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isEdit ? 'Edit class' : 'Add class',
              style: ObservatoryType.display(context, size: 19),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        if (courses.isNotEmpty) ...[
          _fieldLabel(context, 'Course'),
          ObservatoryDropdown<String>(
            value: selectedCourseId,
            isExpanded: true,
            semanticLabel: 'Course',
            items: [
              for (final course in courses)
                DropdownMenuItem(
                  value: course.id,
                  child: Text(
                    course.name.trim().isNotEmpty ? course.name.trim() : course.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              DropdownMenuItem(
                value: kSlotNewCourseSentinel,
                child: Text(orphanedCourse ? 'Custom course…' : 'New course…'),
              ),
            ],
            onChanged: (v) => v != null ? onCourseChanged(v) : null,
          ),
          const SizedBox(height: 12),
        ],
        if (creatingCourse) ...[
          _fieldLabel(context, 'Course name'),
          TextFormField(
            controller: newCourseCtrl,
            autofocus: !isEdit,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'e.g. Digital Signal Processing'),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Choose or enter a course.' : null,
          ),
          const SizedBox(height: 12),
        ],
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _fieldLabel(context, 'Day'),
              ObservatoryDropdown<int>(
                value: dayIndex,
                isExpanded: true,
                semanticLabel: 'Day',
                items: List.generate(
                  7,
                  (i) => DropdownMenuItem(value: i, child: Text(dayNames[i])),
                ),
                onChanged: (v) => v != null ? onDayChanged(v) : null,
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _fieldLabel(context, 'Type'),
              ObservatoryDropdown<String>(
                value: slotType,
                isExpanded: true,
                semanticLabel: 'Type',
                items: slotTypes
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => v != null ? onTypeChanged(v) : null,
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: _timeInput(
              context,
              label: 'Start',
              hint: '09:00',
              controller: startCtrl,
              onChanged: onStartChanged,
              validator: (v) => parseStrictMinutes(v ?? '') == null
                  ? 'Use 24-hour time, like 09:00.'
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _timeInput(
              context,
              label: 'End',
              hint: '10:30',
              controller: endCtrl,
              validator: (v) {
                final endMin = parseStrictMinutes(v ?? '');
                if (endMin == null) return 'Use 24-hour time, like 09:00.';
                final startMin = parseStrictMinutes(startCtrl.text);
                if (startMin != null && endMin <= startMin) {
                  return 'End time must be after start time.';
                }
                return null;
              },
            ),
          ),
        ]),
        const SizedBox(height: 12),
        _fieldLabel(context, 'Room'),
        TextFormField(
          controller: roomCtrl,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => onSubmit(),
          decoration: const InputDecoration(hintText: 'Optional, e.g. B-204'),
        ),
        const SizedBox(height: 14),
        ExcludeSemantics(child: _fieldLabel(context, 'Repeats')),
        Semantics(
          label: 'Repeats',
          container: true,
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<WeekParity>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: WeekParity.every, label: Text('Every week')),
                ButtonSegment(value: WeekParity.weekA, label: Text('Week A')),
                ButtonSegment(value: WeekParity.weekB, label: Text('Week B')),
              ],
              selected: {weekParity},
              onSelectionChanged: (s) => onParityChanged(s.first),
            ),
          ),
        ),
        if (errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(errorMessage!, style: TextStyle(fontSize: 12.5, color: c.critical)),
        ],
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (isEdit && onDelete != null)
                TextButton(
                  onPressed: busy ? null : onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: c.critical,
                    minimumSize: const Size(0, ObservatoryTouch.mobileMin),
                  ),
                  child: const Text('Delete class'),
                )
              else
                const SizedBox.shrink(),
              Wrap(spacing: 8, runSpacing: 8, children: [
                TextButton(
                  onPressed: busy ? null : onCancel,
                  style: TextButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: busy ? null : onSubmit,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                  child: busy ? const BusyLabel('Saving…') : Text(isEdit ? 'Save changes' : 'Add class'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}
