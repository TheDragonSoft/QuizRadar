import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';

/// Step 1 of Guided Onboarding (`UC-01.1`): Term name, optional dates & live theme.
class OnboardingTermStep extends StatelessWidget {
  const OnboardingTermStep({
    super.key,
    required this.termNameCtrl,
    required this.startDateIso,
    required this.endDateIso,
    required this.themeMode,
    required this.error,
    required this.onPickStartDate,
    required this.onPickEndDate,
    required this.onSelectTheme,
    required this.onContinue,
    required this.onSkip,
  });

  final TextEditingController termNameCtrl;
  final String? startDateIso;
  final String? endDateIso;
  final AppThemeMode themeMode;
  final String? error;
  final VoidCallback onPickStartDate, onPickEndDate, onContinue, onSkip;
  final ValueChanged<AppThemeMode> onSelectTheme;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Name your current term', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Courses, classes, and deadlines stay cleanly grouped by semester.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: termNameCtrl,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Semester name',
            hintText: 'e.g. Spring 2027',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: onPickStartDate,
                icon: const Icon(Icons.event_outlined, size: 17),
                label: Text(startDateIso ?? 'Start date (optional)'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: onPickEndDate,
                icon: const Icon(Icons.event_available_outlined, size: 17),
                label: Text(endDateIso ?? 'End date (optional)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Appearance', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<AppThemeMode>(
          style: ButtonStyle(minimumSize: WidgetStateProperty.all(const Size(0, 48))),
          segments: const [
            ButtonSegment(value: AppThemeMode.solarDawn, label: Text('Dawn')),
            ButtonSegment(value: AppThemeMode.obsidianNight, label: Text('Night')),
            ButtonSegment(value: AppThemeMode.pitchBlack, label: Text('Black')),
          ],
          selected: {themeMode},
          onSelectionChanged: (s) => onSelectTheme(s.first),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: TextStyle(fontSize: 13, color: c.critical)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: onContinue,
          child: const Text('Continue'),
        ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: onSkip,
          child: const Text('Skip for now'),
        ),
      ],
    );
  }
}

/// Step 2 of Guided Onboarding (`UC-01.1`): 4 equal starting paths, zero login walls.
class OnboardingSourcesStep extends StatelessWidget {
  const OnboardingSourcesStep({
    super.key,
    required this.moodleConnected,
    required this.gmailConnected,
    required this.courseCount,
    required this.showMoodleForm,
    required this.connecting,
    required this.error,
    required this.urlCtrl,
    required this.userCtrl,
    required this.passCtrl,
    required this.onToggleMoodleForm,
    required this.onConnectMoodle,
    required this.onConnectGoogle,
    required this.onImportTimetable,
    required this.onBack,
    required this.onContinue,
  });

  final bool moodleConnected;
  final bool gmailConnected;
  final int courseCount;
  final bool showMoodleForm;
  final bool connecting;
  final String? error;
  final TextEditingController urlCtrl, userCtrl, passCtrl;
  final VoidCallback onToggleMoodleForm, onConnectMoodle, onConnectGoogle, onImportTimetable, onBack, onContinue;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Choose a starting source', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Connect a live source or start offline — you can add or remove sources anytime in Settings.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        _SourceOptionTile(
          icon: Icons.school_outlined,
          title: moodleConnected ? 'Moodle connected' : 'Connect Moodle',
          subtitle: 'Pulls courses, assignments, quizzes, grades, and forum updates.',
          done: moodleConnected,
          onTap: onToggleMoodleForm,
        ),
        if (showMoodleForm && !moodleConnected) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: ObservatoryRadius.card,
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Moodle URL',
                    hintText: 'https://e-learning.youruni.edu',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  onSubmitted: (_) => onConnectMoodle(),
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: connecting ? null : onConnectMoodle,
                  child: Text(connecting ? 'Connecting…' : 'Sign in to Moodle'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        _SourceOptionTile(
          icon: Icons.mail_outline_rounded,
          title: gmailConnected ? 'Gmail connected' : 'Connect Gmail',
          subtitle: 'Scans academic announcements locally (read-only).',
          done: gmailConnected,
          onTap: connecting ? null : onConnectGoogle,
        ),
        const SizedBox(height: 8),
        _SourceOptionTile(
          icon: Icons.document_scanner_outlined,
          title: courseCount > 0 ? 'Timetable imported ($courseCount courses)' : 'Import timetable screenshot',
          subtitle: 'Reads weekly classes on your device without uploading.',
          done: courseCount > 0,
          onTap: connecting ? null : onImportTimetable,
        ),
        const SizedBox(height: 8),
        _SourceOptionTile(
          icon: Icons.edit_calendar_outlined,
          title: 'Start manually (offline)',
          subtitle: 'Add courses, classes, and exams directly with zero accounts.',
          done: false,
          onTap: connecting ? null : onContinue,
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: TextStyle(fontSize: 13, color: c.critical)),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: connecting ? null : onBack,
              child: const Text('Back'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: connecting ? null : onContinue,
                child: const Text('Continue'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SourceOptionTile extends StatelessWidget {
  const _SourceOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: c.surfaceElevated,
      borderRadius: ObservatoryRadius.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: ObservatoryRadius.card,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: ObservatoryRadius.card,
            border: Border.all(color: done ? c.calm.withValues(alpha: 0.6) : c.hairline),
          ),
          child: Row(
            children: [
              Icon(done ? Icons.check_circle_rounded : icon, size: 20, color: done ? c.calm : c.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: c.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
