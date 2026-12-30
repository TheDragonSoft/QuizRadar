import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';

/// Opens a clean bottom sheet to switch between active and archived semesters
/// from the mobile top-bar semester pill (`10-MOBILE-UX-OVERHAUL.md`).
Future<void> showMobileSemesterSwitcherSheet(BuildContext context) {
  return showObservatorySheet<void>(
    context,
    builder: (_) => const _MobileSemesterSwitcherSheet(),
  );
}

class _MobileSemesterSwitcherSheet extends ConsumerWidget {
  const _MobileSemesterSwitcherSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;
    final viewingId = appState.viewingSemester?.id;
    final semesters = appState.semesters;

    return ObservatorySheetFrame(
      title: 'Semesters',
      subtitle: 'Switch active term or inspect an archived semester',
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: semesters.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No semesters configured yet.',
                style: TextStyle(fontSize: 13.5, color: c.inkMuted),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final sem in semesters) ...[
                  _SemesterRow(
                    semester: sem,
                    selected: sem.id == viewingId,
                    onTap: () {
                      ObservatoryHaptics.selection();
                      final notifier = ref.read(semesterNotifierProvider.notifier);
                      if (sem.isArchived) {
                        notifier.inspectSemester(sem.id);
                      } else {
                        notifier.switchActiveSemester(sem.id);
                      }
                      Navigator.of(context).pop();
                    },
                  ),
                  const SizedBox(height: ObservatorySpace.xs),
                ],
              ],
            ),
    );
  }
}

class _SemesterRow extends StatelessWidget {
  const _SemesterRow({
    required this.semester,
    required this.selected,
    required this.onTap,
  });

  final Semester semester;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final subtitle = semester.isArchived
        ? 'Archived · Read-only'
        : semester.isActive
            ? 'Active term'
            : 'Saved term';
    return ObservatoryHoverTile(
      selected: selected,
      onTap: onTap,
      semanticLabel: '${semester.name}, $subtitle',
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: semester.isActive
                    ? ObservatorySkyTokens.goldPillFill
                    : (semester.isArchived ? c.inkMuted : c.accent),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: ObservatorySpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    semester.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: c.inkMuted),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 18, color: c.accent),
          ],
        ),
      ),
    );
  }
}
