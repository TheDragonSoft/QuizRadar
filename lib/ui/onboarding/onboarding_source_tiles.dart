import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../settings/google_sign_in_button.dart';
import '../shared/observatory_ui.dart';

/// Shared source status tile & per-source builders for Onboarding Step 2.
class OnboardingSourceTile extends StatelessWidget {
  const OnboardingSourceTile({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.borderColor,
    required this.showChevron,
    required this.onTap,
    this.trailingIcon = Icons.chevron_right_rounded,
  });

  final Widget leading;
  final String title, subtitle;
  final Color borderColor;
  final bool showChevron;
  final VoidCallback? onTap;
  final IconData trailingIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return ObservatoryInteractiveCard(
      onTap: onTap,
      haptic: true,
      borderRadius: ObservatoryRadius.card,
      backgroundColor: c.surfaceElevated,
      borderColor: borderColor,
      padding: EdgeInsets.zero,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 11.5, color: c.inkMuted)),
                ],
              ),
            ),
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(trailingIcon, size: 18, color: c.inkMuted),
            ],
          ],
        ),
      ),
    );
  }
}

Widget buildOnboardingMoodleTile({
  required ObservatoryColors c,
  required bool signingIn,
  required bool connected,
  required bool syncing,
  required bool queued,
  required bool warning,
  bool partial = false,
  required int courseCount,
  required int assessmentCount,
  required bool showFormExpanded,
  required VoidCallback onToggleForm,
}) {
  if (signingIn) {
    return OnboardingSourceTile(
      leading: ObservatorySpinner(size: 18, color: c.accent),
      title: 'Signing in to Moodle…',
      subtitle: 'Checking your credentials.',
      borderColor: c.accent.withValues(alpha: 0.45),
      showChevron: false,
      onTap: null,
    );
  }
  if (!connected) {
    return OnboardingSourceTile(
      leading: Icon(Icons.school_outlined, size: 20, color: c.accent),
      title: 'Connect Moodle',
      subtitle: 'Courses, assignments, quizzes, grades, and forum updates.',
      borderColor: c.hairline,
      showChevron: true,
      trailingIcon: showFormExpanded
          ? Icons.expand_less_rounded
          : Icons.expand_more_rounded,
      onTap: onToggleForm,
    );
  }
  if (syncing || queued) {
    return OnboardingSourceTile(
      leading: ObservatorySpinner(size: 18, color: c.accent),
      title: 'Moodle connected',
      subtitle: syncing
          ? 'Syncing courses and deadlines in the background…'
          : 'Queued to sync in the background…',
      borderColor: c.accent.withValues(alpha: 0.45),
      showChevron: false,
      onTap: null,
    );
  }
  final hasData = courseCount > 0 || assessmentCount > 0;
  if (warning || (partial && !hasData)) {
    return OnboardingSourceTile(
      leading: Icon(Icons.warning_amber_rounded, size: 20, color: c.high),
      title: 'Moodle connected',
      subtitle: 'Connected, but sync hit an issue — retry in Settings.',
      borderColor: c.solarGold.withValues(alpha: 0.55),
      showChevron: false,
      onTap: null,
    );
  }
  final cWord = courseCount == 1 ? 'course' : 'courses';
  final aWord = assessmentCount == 1 ? 'assessment' : 'assessments';
  final syncedSub = !hasData
      ? 'Connected. No courses found yet.'
      : partial
          ? 'Synced $courseCount $cWord, $assessmentCount $aWord. Minor server note in Settings.'
          : 'Synced $courseCount $cWord, $assessmentCount $aWord.';
  return OnboardingSourceTile(
    leading: Icon(Icons.check_circle_rounded, size: 20, color: c.calm),
    title: 'Moodle connected',
    subtitle: syncedSub,
    borderColor: c.calm.withValues(alpha: 0.65),
    showChevron: false,
    onTap: null,
  );
}

Widget buildOnboardingGmailTile({
  required ObservatoryColors c,
  required bool signingIn,
  required bool connected,
  required bool syncing,
  required bool queued,
  required bool warning,
  bool partial = false,
  required VoidCallback onConnectGoogle,
}) {
  if (signingIn) {
    return OnboardingSourceTile(
      leading: ObservatorySpinner(size: 18, color: c.accent),
      title: 'Waiting for Google…',
      subtitle: 'Complete sign-in in your browser.',
      borderColor: c.accent.withValues(alpha: 0.45),
      showChevron: false,
      onTap: null,
    );
  }
  if (!connected) {
    return OnboardingSourceTile(
      leading: const GoogleGMark(size: 19),
      title: 'Connect Gmail',
      subtitle: 'Scans academic announcements locally (read-only).',
      borderColor: c.hairline,
      showChevron: true,
      onTap: onConnectGoogle,
    );
  }
  if (syncing || queued) {
    return OnboardingSourceTile(
      leading: ObservatorySpinner(size: 18, color: c.accent),
      title: 'Gmail connected',
      subtitle: syncing
          ? 'Scanning academic emails in the background…'
          : 'Queued to scan emails in the background…',
      borderColor: c.accent.withValues(alpha: 0.45),
      showChevron: false,
      onTap: null,
    );
  }
  if (warning) {
    return OnboardingSourceTile(
      leading: Icon(Icons.warning_amber_rounded, size: 20, color: c.high),
      title: 'Gmail connected',
      subtitle: 'Connected, but email sync hit an issue — retry in Settings.',
      borderColor: c.solarGold.withValues(alpha: 0.55),
      showChevron: false,
      onTap: null,
    );
  }
  return OnboardingSourceTile(
    leading: Icon(Icons.check_circle_rounded, size: 20, color: c.calm),
    title: 'Gmail connected',
    subtitle: partial
        ? 'Gmail synced with a minor note — details in Settings.'
        : 'Gmail synced. Academic announcements stay on this device.',
    borderColor: c.calm.withValues(alpha: 0.65),
    showChevron: false,
    onTap: null,
  );
}
