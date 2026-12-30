import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/plan/planner.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Honest Prep Checklist + Auto-Saved Personal Study Notes (`UC-04.9`).
/// When 0 checklist items exist, displays `"No prep items yet"` + add input
/// — NEVER a fake `"100% ready"` badge (`INV-01`).
class DetailChecklistAndNotes extends ConsumerStatefulWidget {
  const DetailChecklistAndNotes({
    super.key,
    required this.assessment,
    required this.isReadOnly,
  });

  final Assessment assessment;
  final bool isReadOnly;

  @override
  ConsumerState<DetailChecklistAndNotes> createState() =>
      _DetailChecklistAndNotesState();
}

class _DetailChecklistAndNotesState
    extends ConsumerState<DetailChecklistAndNotes> {
  final _addCtrl = TextEditingController();
  late final TextEditingController _notesCtrl = TextEditingController();
  Timer? _debounce;
  String? _loadedAssessmentId;

  @override
  void initState() {
    super.initState();
    _loadedAssessmentId = widget.assessment.id;
    _notesCtrl.text = ref.read(radarNotifierProvider).valueOrNull?.overrides[widget.assessment.id]?.userNotes ?? '';
  }

  @override
  void didUpdateWidget(covariant DetailChecklistAndNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.assessment.id != oldWidget.assessment.id) {
      if (_debounce?.isActive ?? false) {
        _debounce!.cancel();
        final pendingText = _notesCtrl.text.trim();
        final prevId = oldWidget.assessment.id;
        if (!oldWidget.isReadOnly) {
          ref.read(radarNotifierProvider.notifier).saveNotes(
            prevId,
            pendingText.isEmpty ? null : pendingText,
          );
        }
      }
      _loadedAssessmentId = widget.assessment.id;
      _notesCtrl.text = ref.read(radarNotifierProvider).valueOrNull?.overrides[widget.assessment.id]?.userNotes ?? '';
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _addCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _onNotesChanged(String value) {
    if (widget.isReadOnly) return;
    final targetId = widget.assessment.id;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      ref.read(radarNotifierProvider.notifier).saveNotes(
        targetId,
        value.trim().isEmpty ? null : value.trim(),
      );
    });
  }

  Future<void> _addCustomItem() async {
    final text = _addCtrl.text.trim();
    if (text.isEmpty || widget.isReadOnly) return;
    _addCtrl.clear();
    await ref.read(radarNotifierProvider.notifier).addCustomChecklistItem(
      widget.assessment.id,
      text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final radarState = ref.watch(radarNotifierProvider).valueOrNull;
    final completed = radarState?.completedTopics ?? const <String>{};
    final customItems = (radarState?.checklistItems ?? const <ChecklistItem>[])
        .where((i) => i.assessmentId == widget.assessment.id)
        .toList();
    if (_loadedAssessmentId != widget.assessment.id) {
      _loadedAssessmentId = widget.assessment.id;
    }

    final topicKeys = {
      for (final t in widget.assessment.topics)
        topicKeyFor(widget.assessment.id, t): t,
    };
    final customOnly = customItems
        .where((i) => !topicKeys.containsKey(i.topicKey))
        .toList();

    final totalCount = topicKeys.length + customOnly.length;
    final doneCount =
        topicKeys.keys.where(completed.contains).length +
        customOnly.where((i) => i.isDone || completed.contains(i.topicKey)).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Prep checklist',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (totalCount > 0)
              AnimatedSwitcher(
                duration: ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
                child: Text(
                  '$doneCount / $totalCount checked',
                  key: ValueKey('$doneCount/$totalCount'),
                  style: ObservatoryType.mono(
                    context,
                    size: 12,
                    weight: FontWeight.w600,
                    color: doneCount == totalCount ? c.calm : c.inkMuted,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (totalCount == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'No prep items yet.',
              style: TextStyle(fontSize: 13, color: c.inkMuted),
            ),
          )
        else ...[
          for (final topic in widget.assessment.topics)
            _ChecklistTile(
              label: topic,
              checked: completed.contains(topicKeyFor(widget.assessment.id, topic)),
              onChanged: widget.isReadOnly
                  ? null
                  : (_) => ref.read(radarNotifierProvider.notifier).toggleTopic(widget.assessment.id, topic),
            ),
          for (final item in customOnly)
            Row(
              children: [
                Expanded(
                  child: _ChecklistTile(
                    label: item.text,
                    checked: item.isDone || completed.contains(item.topicKey),
                    onChanged: widget.isReadOnly
                        ? null
                        : (_) => ref.read(radarNotifierProvider.notifier).toggleTopic(widget.assessment.id, item.text),
                  ),
                ),
                if (!widget.isReadOnly)
                  IconButton(
                    tooltip: 'Delete prep item',
                    constraints: const BoxConstraints(
                      minWidth: ObservatoryTouch.mobileMin,
                      minHeight: ObservatoryTouch.mobileMin,
                    ),
                    icon: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
                    onPressed: () => ref.read(radarNotifierProvider.notifier).deleteChecklistItem(item.id),
                  ),
              ],
            ),
        ],
        if (!widget.isReadOnly) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addCtrl,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addCustomItem(),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Add prep item…',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, ObservatoryTouch.mobileMin)),
                onPressed: _addCustomItem,
                child: const Text('Add'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Text('Personal notes', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        TextField(
          controller: _notesCtrl,
          enabled: !widget.isReadOnly,
          maxLines: 3,
          minLines: 2,
          onChanged: _onNotesChanged,
          decoration: const InputDecoration(
            hintText: 'Notes saved locally on this device (never overwritten by sync)…',
          ),
        ),
      ],
    );
  }
}

class _ChecklistTile extends StatelessWidget {
  const _ChecklistTile({required this.label, required this.checked, required this.onChanged});
  final String label;
  final bool checked;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final duration = ObservatoryMotion.resolve(context, ObservatoryMotion.fast);
    return Semantics(
      button: true,
      checked: checked,
      enabled: onChanged != null,
      child: InkWell(
        borderRadius: ObservatoryRadius.chip,
        onTap: onChanged == null
            ? null
            : () {
                if (!checked) {
                  ObservatoryHaptics.success();
                } else {
                  ObservatoryHaptics.selection();
                }
                onChanged!(!checked);
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: ObservatoryTouch.mobileMin),
          child: Row(
            children: [
              AnimatedContainer(
                duration: duration,
                curve: ObservatoryMotion.springFast,
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: checked ? c.calm : Colors.transparent,
                  border: Border.all(color: checked ? c.calm : c.hairlineStrong, width: 1.6),
                ),
                child: AnimatedSwitcher(
                  duration: duration,
                  child: checked
                      ? const Icon(Icons.check_rounded, key: ValueKey('on'), size: 13, color: Colors.white)
                      : const SizedBox.shrink(key: ValueKey('off')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: duration,
                  curve: ObservatoryMotion.enterCurve,
                  style: TextStyle(
                    fontFamily: ObservatoryType.sansFamily,
                    fontSize: 13.5,
                    color: checked ? c.inkMuted : c.ink,
                    decoration: checked ? TextDecoration.lineThrough : TextDecoration.none,
                  ),
                  child: Text(label),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
