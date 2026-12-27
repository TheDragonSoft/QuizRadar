import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../shared/busy_label.dart';
import '../shared/inline_error_banner.dart';
import '../shared/moodle_credentials_fields.dart';
import 'onboarding_source_tiles.dart';

/// Step 2 of Guided Onboarding (`UC-01.1`): 4 equal starting paths, zero login
/// walls, inline sign-in errors, and non-blocking background sync feedback.
class OnboardingSourcesStep extends StatelessWidget {
  const OnboardingSourcesStep({
    super.key,
    required this.moodleConnected,
    required this.gmailConnected,
    required this.courseCount,
    required this.assessmentCount,
    required this.slotCount,
    required this.showMoodleForm,
    required this.signingInMoodle,
    required this.signingInGoogle,
    required this.moodleSyncing,
    required this.moodleQueued,
    required this.moodleWarning,
    this.moodlePartial = false,
    required this.gmailSyncing,
    required this.gmailQueued,
    required this.gmailWarning,
    this.gmailPartial = false,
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

  final bool moodleConnected, gmailConnected, showMoodleForm;
  final bool signingInMoodle, signingInGoogle;
  final bool moodleSyncing, moodleQueued, moodleWarning, moodlePartial;
  final bool gmailSyncing, gmailQueued, gmailWarning, gmailPartial;
  final int courseCount, assessmentCount, slotCount;
  final MoodleSignInController moodleController;
  final String? gmailError;
  final GlobalKey gmailErrorKey;
  final VoidCallback onToggleMoodleForm, onConnectMoodle, onConnectGoogle;
  final VoidCallback onImportTimetable, onBack, onContinue;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final hasTimetable = slotCount > 0;
    final classWord = slotCount == 1 ? 'weekly class' : 'weekly classes';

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
        buildOnboardingMoodleTile(
          c: c,
          signingIn: signingInMoodle,
          connected: moodleConnected,
          syncing: moodleSyncing,
          queued: moodleQueued,
          warning: moodleWarning,
          partial: moodlePartial,
          courseCount: courseCount,
          assessmentCount: assessmentCount,
          showFormExpanded: showMoodleForm,
          onToggleForm: onToggleMoodleForm,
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
                  enabled: !signingInMoodle,
                  onSubmit: onConnectMoodle,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: signingInMoodle ? null : onConnectMoodle,
                  child: signingInMoodle
                      ? const BusyLabel('Signing in…')
                      : const Text('Sign in to Moodle'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        buildOnboardingGmailTile(
          c: c,
          signingIn: signingInGoogle,
          connected: gmailConnected,
          syncing: gmailSyncing,
          queued: gmailQueued,
          warning: gmailWarning,
          partial: gmailPartial,
          onConnectGoogle: onConnectGoogle,
        ),
        if (gmailError != null) ...[
          const SizedBox(height: 8),
          InlineErrorBanner(key: gmailErrorKey, message: gmailError!),
        ],
        const SizedBox(height: 8),
        OnboardingSourceTile(
          leading: Icon(
            hasTimetable ? Icons.check_circle_rounded : Icons.document_scanner_outlined,
            size: 20,
            color: hasTimetable ? c.calm : c.accent,
          ),
          title: hasTimetable
              ? 'Timetable imported ($slotCount $classWord)'
              : 'Import timetable screenshot',
          subtitle: hasTimetable
              ? 'Tap to import another schedule page.'
              : 'Reads weekly classes on your device without uploading.',
          borderColor: hasTimetable ? c.calm.withValues(alpha: 0.65) : c.hairline,
          showChevron: true,
          onTap: onImportTimetable,
        ),
        const SizedBox(height: 8),
        OnboardingSourceTile(
          leading: Icon(Icons.edit_calendar_outlined, size: 20, color: c.accent),
          title: 'Start manually (offline)',
          subtitle: 'Add courses, classes, and exams directly with zero accounts.',
          borderColor: c.hairline,
          showChevron: true,
          onTap: onContinue,
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: const StadiumBorder(),
              ),
              onPressed: onBack,
              child: const Text('Back'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: const StadiumBorder(),
                ),
                onPressed: onContinue,
                child: const Text('Continue', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
