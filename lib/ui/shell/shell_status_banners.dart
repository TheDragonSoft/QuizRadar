import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/tokens.dart';

/// Non-obscuring top status banners (`UC-01.2`, `UC-01.5`, `UC-05.5`, `UC-06.3`).
class ShellStatusBanners extends ConsumerWidget {
  const ShellStatusBanners({
    super.key,
    required this.onOpenSettings,
  });

  final VoidCallback onOpenSettings;

  static bool hasVisibleBanner(AppState s) =>
      s.isViewingArchived ||
      s.moodleAuthExpired ||
      s.gmailAuthExpired ||
      s.upgradedFromV6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final semState = ref.watch(semesterNotifierProvider).valueOrNull;
    final syncState = ref.watch(syncNotifierProvider).valueOrNull;
    final settings = ref.watch(settingsNotifierProvider).valueOrNull;

    final isArchived = semState?.isViewingArchived ?? false;
    final viewingName = semState?.viewingSemester.name ?? 'Archived term';
    final moodleExp = syncState?.moodleAuthExpired ?? false;
    final gmailExp = syncState?.gmailAuthExpired ?? false;
    final upgraded = settings?.upgradedFromV6 ?? false;

    if (!isArchived && !moodleExp && !gmailExp && !upgraded) {
      return const SizedBox.shrink();
    }

    final c = context.obs;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isArchived)
          _BannerStrip(
            color: c.surfaceElevated,
            borderColor: c.hairlineStrong,
            icon: Icons.archive_outlined,
            iconColor: c.inkMuted,
            message: 'Viewing archived term ($viewingName) — read-only.',
            actionLabel: 'Return to active term',
            onAction: () => ref
                .read(semesterNotifierProvider.notifier)
                .returnToActiveSemester(),
          ),
        if (moodleExp)
          _BannerStrip(
            color: c.critical.withValues(alpha: 0.10),
            borderColor: c.critical.withValues(alpha: 0.35),
            icon: Icons.warning_amber_rounded,
            iconColor: c.critical,
            message: 'Moodle session expired — reconnect to resume syncing.',
            actionLabel: 'Reconnect',
            onAction: onOpenSettings,
          ),
        if (gmailExp)
          _BannerStrip(
            color: c.solarGold.withValues(alpha: 0.14),
            borderColor: c.solarGold.withValues(alpha: 0.45),
            icon: Icons.mail_lock_outlined,
            iconColor: c.high,
            message: 'Google session expired — reconnect in Settings.',
            actionLabel: 'Reconnect',
            onAction: onOpenSettings,
          ),
        if (upgraded)
          _BannerStrip(
            color: c.accentSoft,
            borderColor: c.accent.withValues(alpha: 0.3),
            icon: Icons.auto_awesome_outlined,
            iconColor: c.accent,
            message: 'Upgraded to QuizRadar 7 — your local courses and schedule are intact.',
            actionLabel: 'Dismiss',
            onAction: () => ref
                .read(settingsNotifierProvider.notifier)
                .dismissV6UpgradeBanner(),
          ),
      ],
    );

    if (!isMobile) return content;
    return ColoredBox(
      color: c.canvas,
      child: SafeArea(bottom: false, child: content),
    );
  }
}

class _BannerStrip extends StatelessWidget {
  const _BannerStrip({
    required this.color,
    required this.borderColor,
    required this.icon,
    required this.iconColor,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final Color color;
  final Color borderColor;
  final IconData icon;
  final Color iconColor;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.ink),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
