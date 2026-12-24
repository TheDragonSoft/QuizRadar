import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import 'settings_semester_editor_dialog.dart';

/// Semesters management card (`UC-01.3`–`UC-01.7`): Create, Edit, Switch Active,
/// Inspect Archived, Archive/Unarchive, and Delete with exact impact previews.
class SettingsSemestersCard extends ConsumerWidget {
  const SettingsSemestersCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  Future<void> _confirmArchive(
    BuildContext context,
    WidgetRef ref,
    Semester sem,
  ) async {
    final preview = await ref
        .read(semesterNotifierProvider.notifier)
        .previewArchive(sem.id);
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Archive ${sem.name}?'),
        content: Text(preview.summary()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(semesterNotifierProvider.notifier).archiveSemester(sem.id);
    onStatus('Archived ${sem.name}.');
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Semester sem,
  ) async {
    final preview = await ref
        .read(semesterNotifierProvider.notifier)
        .previewDelete(sem.id);
    if (!context.mounted) return;
    var acknowledged = !preview.requiresExplicitConfirmation;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final c = ctx.obs;
          return AlertDialog(
            title: Text('Delete ${sem.name}?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(preview.summary()),
                if (preview.requiresExplicitConfirmation) ...[
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: acknowledged,
                    onChanged: (v) => setState(() => acknowledged = v ?? false),
                    title: const Text(
                      'I understand this permanently deletes this semester and its assessments.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.critical),
                onPressed: acknowledged ? () => Navigator.pop(ctx, true) : null,
                child: const Text('Delete'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(semesterNotifierProvider.notifier).deleteSemester(sem.id);
      onStatus('Deleted ${sem.name}.');
    } catch (e) {
      onStatus('$e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final activeSemesters = appState.semesters.where((s) => !s.isArchived).toList();
    final archivedSemesters = appState.semesters.where((s) => s.isArchived).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Semesters', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        'Manage academic terms, Week A/B parity anchors, and read-only archives.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () => showSemesterEditorDialog(context, onStatus: onStatus),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('New'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (final sem in [...activeSemesters, ...archivedSemesters])
              _SemesterRow(
                sem: sem,
                isActive: sem.id == appState.activeSemesterId,
                isViewing: sem.id == appState.viewingSemesterId,
                canDelete: appState.semesters.length > 1,
                onSwitchActive: () async {
                  await ref
                      .read(semesterNotifierProvider.notifier)
                      .switchActiveSemester(sem.id);
                  onStatus('Active semester switched to ${sem.name}.');
                },
                onInspect: () {
                  ref.read(semesterNotifierProvider.notifier).inspectSemester(sem.id);
                  onStatus('Viewing archived semester ${sem.name} (read-only).');
                },
                onEdit: () => showSemesterEditorDialog(
                  context,
                  existing: sem,
                  onStatus: onStatus,
                ),
                onArchiveToggle: () async {
                  if (sem.isArchived) {
                    await ref
                        .read(semesterNotifierProvider.notifier)
                        .unarchiveSemester(sem.id);
                    onStatus('Unarchived ${sem.name}.');
                  } else {
                    await _confirmArchive(context, ref, sem);
                  }
                },
                onDelete: () => _confirmDelete(context, ref, sem),
              ),
            if (appState.semesters.isEmpty)
              Text('No semesters configured.', style: TextStyle(fontSize: 13, color: c.inkMuted)),
          ],
        ),
      ),
    );
  }
}

class _SemesterRow extends StatelessWidget {
  const _SemesterRow({
    required this.sem,
    required this.isActive,
    required this.isViewing,
    required this.canDelete,
    required this.onSwitchActive,
    required this.onInspect,
    required this.onEdit,
    required this.onArchiveToggle,
    required this.onDelete,
  });

  final Semester sem;
  final bool isActive, isViewing, canDelete;
  final VoidCallback onSwitchActive, onInspect, onEdit, onArchiveToggle, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final parity = sem.parityFor(DateTime.now()) == WeekParity.weekA ? 'Week A' : 'Week B';
    final dates = (sem.startDateIso != null || sem.endDateIso != null)
        ? '${sem.startDateIso ?? kUnknownDisplay} → ${sem.endDateIso ?? kUnknownDisplay}'
        : 'Dates not set';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: isViewing ? c.accentSoft : c.surfaceElevated,
        borderRadius: ObservatoryRadius.chip,
        border: Border.all(
          color: isViewing ? c.accent.withValues(alpha: 0.5) : c.hairline,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      sem.name,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    if (isActive)
                      _Badge(label: 'Active', color: c.calm),
                    if (sem.isArchived)
                      _Badge(label: 'Archived', color: c.inkMuted),
                    if (!sem.isArchived)
                      _Badge(label: parity, color: c.accent),
                  ],
                ),
                const SizedBox(height: 3),
                Text(dates, style: ObservatoryType.mono(context, size: 11.5)),
              ],
            ),
          ),
          if (!sem.isArchived && !isActive)
            TextButton(onPressed: onSwitchActive, child: const Text('Activate')),
          if (sem.isArchived && !isViewing)
            TextButton(onPressed: onInspect, child: const Text('Inspect')),
          PopupMenuButton<String>(
            tooltip: 'Options for ${sem.name}',
            icon: Icon(Icons.more_vert_rounded, size: 18, color: c.inkMuted),
            onSelected: (v) {
              if (v == 'edit') onEdit();
              if (v == 'archive') onArchiveToggle();
              if (v == 'delete') onDelete();
            },
            itemBuilder: (_) => [
              if (!sem.isArchived) const PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(
                value: 'archive',
                child: Text(sem.isArchived ? 'Unarchive' : 'Archive'),
              ),
              if (canDelete)
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete', style: TextStyle(color: c.critical)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: ObservatoryRadius.pill,
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
