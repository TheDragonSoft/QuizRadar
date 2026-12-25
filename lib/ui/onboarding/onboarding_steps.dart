import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

export 'onboarding_sources_step.dart';

/// Step 1 of Guided Onboarding (`UC-01.1`): Term name, optional dates & Observatory theme cards.
class OnboardingTermStep extends StatelessWidget {
  const OnboardingTermStep({
    super.key, required this.termNameCtrl, required this.startDateIso, required this.endDateIso,
    required this.themeMode, required this.error, required this.onPickStartDate,
    required this.onPickEndDate, required this.onSelectTheme, required this.onContinue, required this.onSkip,
  });

  final TextEditingController termNameCtrl;
  final String? startDateIso, endDateIso, error;
  final AppThemeMode themeMode;
  final VoidCallback onPickStartDate, onPickEndDate, onContinue, onSkip;
  final ValueChanged<AppThemeMode> onSelectTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Name your current term', style: ObservatoryType.display(context, size: 20)),
        const SizedBox(height: 4),
        Text(
          'Courses, classes, and deadlines stay cleanly grouped by semester.',
          style: TextStyle(fontSize: 13, color: c.inkMuted, height: 1.4),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: termNameCtrl,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Semester name', hintText: 'e.g. Spring 2027'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _DatePillButton(
                icon: Icons.event_outlined,
                label: startDateIso ?? 'Start date',
                hasValue: startDateIso != null,
                onTap: onPickStartDate,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DatePillButton(
                icon: Icons.event_available_outlined,
                label: endDateIso ?? 'End date',
                hasValue: endDateIso != null,
                onTap: onPickEndDate,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text('Appearance', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _ThemePreviewCard(
                label: 'Dawn',
                subtitle: 'Solar paper',
                selected: themeMode == AppThemeMode.solarDawn,
                previewBg: const Color(0xFFF6F7F4),
                previewBorder: const Color(0xFFCBD5E1),
                previewAccent: const Color(0xFF2563EB),
                onTap: () => onSelectTheme(AppThemeMode.solarDawn),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ThemePreviewCard(
                label: 'Night',
                subtitle: 'Pure black',
                selected: themeMode != AppThemeMode.solarDawn,
                previewBg: const Color(0xFF000000),
                previewBorder: const Color(0xFF1E293B),
                previewAccent: const Color(0xFF60A5FA),
                onTap: () => onSelectTheme(AppThemeMode.obsidianNight),
              ),
            ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: TextStyle(fontSize: 13, color: c.critical)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48), shape: const StadiumBorder()),
          onPressed: onContinue,
          child: const Text('Continue', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 6),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 44), shape: const StadiumBorder()),
          onPressed: onSkip,
          child: const Text('Skip for now'),
        ),
      ],
    );
  }
}

/// Step 3 of Guided Onboarding (`UC-01.1`): Clean Observatory launch summary.
class OnboardingReadyStep extends StatelessWidget {
  const OnboardingReadyStep({
    super.key, required this.termName, required this.appState,
    required this.onBack, required this.onOpenRadar,
  });

  final String termName;
  final AppState appState;
  final VoidCallback onBack, onOpenRadar;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final sources = <String>[
      if (appState.moodleConnected) 'Moodle',
      if (appState.gmailConnected) 'Gmail',
      if (appState.slots.isNotEmpty) 'Timetable',
      if (appState.icsSubscriptions.isNotEmpty) '${appState.icsSubscriptions.length} calendar feed(s)',
    ];
    final sourceSummary = sources.isEmpty ? 'Local manual mode (offline)' : sources.join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle_rounded, color: c.calm, size: 24),
            const SizedBox(width: 10),
            Expanded(child: Text('Ready for $termName', style: ObservatoryType.display(context, size: 20))),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: c.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sources: $sourceSummary', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.ink)),
              const SizedBox(height: 5),
              Text(
                '${appState.courses.length} courses · ${appState.slots.length} weekly slots · ${appState.assessments.length} assessments',
                style: ObservatoryType.mono(context, size: 12, color: c.inkMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: const StadiumBorder()),
              onPressed: onBack,
              child: const Text('Back'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48), shape: const StadiumBorder()),
                onPressed: onOpenRadar,
                child: const Text('Open Radar', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DatePillButton extends StatelessWidget {
  const _DatePillButton({required this.icon, required this.label, required this.hasValue, required this.onTap});
  final IconData icon;
  final String label;
  final bool hasValue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: hasValue ? c.accent : c.hairline),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 16, color: hasValue ? c.accent : c.inkMuted),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: hasValue ? c.ink : c.inkMuted)),
    );
  }
}

class _ThemePreviewCard extends StatelessWidget {
  const _ThemePreviewCard({
    required this.label, required this.subtitle, required this.selected,
    required this.previewBg, required this.previewBorder, required this.previewAccent, required this.onTap,
  });
  final String label, subtitle;
  final bool selected;
  final Color previewBg, previewBorder, previewAccent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: selected ? c.accentSoft : c.surfaceElevated,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: selected ? c.accent : c.hairline, width: selected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 36,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(color: previewBg, borderRadius: BorderRadius.circular(9), border: Border.all(color: previewBorder)),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(width: 8, decoration: BoxDecoration(color: previewAccent, borderRadius: BorderRadius.circular(4))),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? c.accent : c.ink))),
                  if (selected) Icon(Icons.check_circle_rounded, size: 15, color: c.accent),
                ],
              ),
              Text(subtitle, style: TextStyle(fontSize: 11, color: c.inkMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
