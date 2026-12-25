import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Opens the Add / Edit Course modal sheet (`UC-02.1`, `UC-02.2`, `UC-02.5`).
Future<void> showCourseEditorSheet(
  BuildContext context, {
  Course? existing,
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
      child: _CourseEditorBody(existing: existing),
    ),
  ),
);

class _CourseEditorBody extends ConsumerStatefulWidget {
  const _CourseEditorBody({this.existing});
  final Course? existing;

  @override
  ConsumerState<_CourseEditorBody> createState() => _CourseEditorBodyState();
}

class _CourseEditorBodyState extends ConsumerState<_CourseEditorBody> {
  static const _swatchNames = [
    'Sapphire', 'Amber', 'Emerald', 'Coral', 'Violet',
    'Teal', 'Ochre', 'Indigo', 'Rose', 'Cyan',
  ];

  late final TextEditingController _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _codeCtrl = TextEditingController(
    text: widget.existing != null && !widget.existing!.id.startsWith('course_') ? widget.existing!.id : '',
  );
  late final TextEditingController _aliasesCtrl = TextEditingController(
    text: widget.existing?.aliases.join(', ') ?? '',
  );
  late final TextEditingController _sectionCtrl = TextEditingController(text: widget.existing?.studentSection ?? '');
  late final TextEditingController _creditsCtrl = TextEditingController(
    text: widget.existing?.credits?.toString() ?? '',
  );
  late final TextEditingController _instNameCtrl = TextEditingController(text: widget.existing?.instructorName ?? '');
  late final TextEditingController _instEmailCtrl = TextEditingController(text: widget.existing?.instructorEmail ?? '');
  late String _colorHex = widget.existing?.colorHex ?? kCourseColorPalette.first;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _aliasesCtrl.dispose();
    _sectionCtrl.dispose();
    _creditsCtrl.dispose();
    _instNameCtrl.dispose();
    _instEmailCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final aliases = _aliasesCtrl.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final credRaw = _creditsCtrl.text.trim();
    final credits = credRaw.isEmpty ? null : double.tryParse(credRaw);
    if (credRaw.isNotEmpty && credits == null) {
      setState(() => _error = 'Enter a numeric credit value (e.g. 3 or 3.5).');
      return;
    }

    setState(() { _saving = true; _error = null; });
    try {
      final notifier = ref.read(coursesNotifierProvider.notifier);
      if (widget.existing == null) {
        await notifier.addCourse(
          name: _nameCtrl.text,
          code: _codeCtrl.text.trim().isEmpty ? null : _codeCtrl.text.trim(),
          aliases: aliases,
          studentSection: _sectionCtrl.text,
          colorHex: _colorHex,
          credits: credits,
          instructorName: _instNameCtrl.text,
          instructorEmail: _instEmailCtrl.text,
        );
      } else {
        await notifier.editCourse(
          courseId: widget.existing!.id,
          name: _nameCtrl.text,
          aliases: aliases,
          studentSection: _sectionCtrl.text,
          colorHex: _colorHex,
          credits: credits,
          clearCredits: credRaw.isEmpty,
          instructorName: _instNameCtrl.text,
          instructorEmail: _instEmailCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on FieldValidationException catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.fieldErrors.values.first; });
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
          Text(isEdit ? 'Edit course' : 'Add course', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Full subject name', hintText: 'e.g. Software Engineering'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (!isEdit) ...[
                Expanded(
                  child: TextField(
                    controller: _codeCtrl,
                    decoration: const InputDecoration(labelText: 'Course code (optional)', hintText: 'CS312'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: TextField(
                  controller: _sectionCtrl,
                  decoration: const InputDecoration(labelText: 'Your section / group', hintText: 'e.g. Group B'),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _creditsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Credits'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _aliasesCtrl,
            decoration: const InputDecoration(
              labelText: 'Aliases (comma-separated)',
              hintText: 'e.g. SE, SWE, CS-312',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: TextField(controller: _instNameCtrl, decoration: const InputDecoration(labelText: 'Instructor name'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _instEmailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Instructor email'))),
            ],
          ),
          const SizedBox(height: 14),
          Text('Subject color', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < kCourseColorPalette.length; i++)
                _ColorSwatchButton(
                  hex: kCourseColorPalette[i],
                  label: _swatchNames[i % _swatchNames.length],
                  selected: _colorHex.toUpperCase() == kCourseColorPalette[i].toUpperCase(),
                  onTap: () => setState(() => _colorHex = kCourseColorPalette[i]),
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
                child: _saving ? const BusyLabel('Saving…') : Text(isEdit ? 'Save changes' : 'Add course'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ColorSwatchButton extends StatelessWidget {
  const _ColorSwatchButton({
    required this.hex,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String hex;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final col = parseHexColor(hex);
    return Semantics(
      button: true,
      selected: selected,
      label: '$label course color',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: col,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: context.obs.ink, width: 2.5)
                    : null,
              ),
              child: selected
                  ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
