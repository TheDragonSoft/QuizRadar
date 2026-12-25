import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../settings/google_sign_in_button.dart';
import '../shared/inline_error_banner.dart';
import '../shared/moodle_credentials_fields.dart';

/// Step 2 of Guided Onboarding (`UC-01.1`): 4 equal starting paths, zero login walls.
class OnboardingSourcesStep extends StatelessWidget {
  const OnboardingSourcesStep({
    super.key,
    required this.moodleConnected,
    required this.gmailConnected,
    required this.courseCount,
    required this.showMoodleForm,
    required this.connecting,
    required this.moodleController,
    required this.gmailError,
    required this.gmailErrorKey,
    required this.onToggleMoodleForm,
    required this.onConnectMoodle,
    required this.onConnectGoogle,
    required this.onImportTimetable,
    required this.onBack,
    required this.onContinue,
  });

  final bool moodleConnected, gmailConnected, showMoodleForm, connecting;
  final int courseCount;
  final MoodleSignInController moodleController;
  final String? gmailError;
  final GlobalKey gmailErrorKey;
  final VoidCallback onToggleMoodleForm,
      onConnectMoodle,
      onConnectGoogle,
      onImportTimetable,
      onBack,
      onContinue;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Choose a starting source', style: ObservatoryType.display(context, size: 20)),
        const SizedBox(height: 4),
        Text(
          'Connect a live source or start offline — you can add or remove sources anytime in Settings.',
          style: TextStyle(fontSize: 13, color: c.inkMuted, height: 1.4),
        ),
        const SizedBox(height: 14),
        _SourceOptionTile(
          leading: Icon(
            moodleConnected ? Icons.check_circle_rounded : Icons.school_outlined,
            size: 20,
            color: moodleConnected ? c.calm : c.accent,
          ),
          title: moodleConnected ? 'Moodle connected' : 'Connect Moodle',
          subtitle: 'Courses, assignments, quizzes, grades, and forum updates.',
          done: moodleConnected,
          trailingIcon: moodleConnected
              ? null
              : (showMoodleForm ? Icons.expand_less_rounded : Icons.expand_more_rounded),
          onTap: connecting ? null : onToggleMoodleForm,
        ),
        if (showMoodleForm && !moodleConnected) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MoodleCredentialsFields(
                  controller: moodleController,
                  enabled: !connecting,
                  onSubmit: onConnectMoodle,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: connecting ? null : onConnectMoodle,
                  child: Text(connecting ? 'Connecting…' : 'Sign in to Moodle'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        _SourceOptionTile(
          leading: gmailConnected
              ? Icon(Icons.check_circle_rounded, size: 20, color: c.calm)
              : const GoogleGMark(size: 19),
          title: gmailConnected ? 'Gmail connected' : 'Connect Gmail',
          subtitle: 'Scans academic announcements locally (read-only).',
          done: gmailConnected,
          onTap: connecting ? null : onConnectGoogle,
        ),
        if (gmailError != null) ...[
          const SizedBox(height: 8),
          InlineErrorBanner(key: gmailErrorKey, message: gmailError!),
        ],
        const SizedBox(height: 8),
        _SourceOptionTile(
          leading: Icon(
            courseCount > 0 ? Icons.check_circle_rounded : Icons.document_scanner_outlined,
            size: 20,
            color: courseCount > 0 ? c.calm : c.accent,
          ),
          title: courseCount > 0
              ? 'Timetable imported ($courseCount courses)'
              : 'Import timetable screenshot',
          subtitle: 'Reads weekly classes on your device without uploading.',
          done: courseCount > 0,
          onTap: connecting ? null : onImportTimetable,
        ),
        const SizedBox(height: 8),
        _SourceOptionTile(
          leading: Icon(Icons.edit_calendar_outlined, size: 20, color: c.accent),
          title: 'Start manually (offline)',
          subtitle: 'Add courses, classes, and exams directly with zero accounts.',
          done: false,
          onTap: connecting ? null : onContinue,
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: const StadiumBorder(),
              ),
              onPressed: connecting ? null : onBack,
              child: const Text('Back'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: const StadiumBorder(),
                ),
                onPressed: connecting ? null : onContinue,
                child: const Text('Continue', style: TextStyle(fontWeight: FontWeight.w700)),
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
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.onTap,
    this.trailingIcon = Icons.chevron_right_rounded,
  });

  final Widget leading;
  final String title, subtitle;
  final bool done;
  final VoidCallback? onTap;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Material(
      color: c.surfaceElevated,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: done ? c.calm.withValues(alpha: 0.65) : c.hairline,
            ),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 11.5, color: c.inkMuted),
                    ),
                  ],
                ),
              ),
              if (trailingIcon != null)
                Icon(trailingIcon, size: 18, color: c.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
