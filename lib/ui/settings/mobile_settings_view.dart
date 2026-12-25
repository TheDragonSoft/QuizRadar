import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shell/mobile_chrome.dart';
import 'mobile_settings_subpage.dart';

/// Mobile Settings Hub (`< 600px`) with constellation sky header, direct
/// 2-theme visual cards, and categorized submenu rows pushing live reactive pages.
class MobileSettingsHub extends StatelessWidget {
  const MobileSettingsHub({
    super.key,
    required this.appState,
    required this.appearanceCard,
    this.statusBanner,
    this.onSync,
  });

  final AppState appState;
  final Widget appearanceCard;
  final Widget? statusBanner;
  final VoidCallback? onSync;

  void _openSubpage(BuildContext context, MobileSettingsSubpageKind kind) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MobileSettingsSubpage(kind: kind),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final semName = appState.viewingSemester?.name ?? kDefaultSemesterName;
    final liveCount = (appState.moodleConnected ? 1 : 0) +
        (appState.gmailConnected ? 1 : 0) +
        (appState.icsFeedUrls.isNotEmpty ? 1 : 0);

    return ListView(
      padding: const EdgeInsets.only(bottom: 104),
      children: [
        MobileStarryTopBar(
          themeMode: appState.themeMode,
          semesterName: semName,
          isSyncing: appState.isSyncing,
          showSync: !appState.isViewingArchived && liveCount > 0,
          onSync: onSync,
          bottomPadding: 34,
          child: const Text(
            'Settings',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: Colors.white,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (statusBanner != null) statusBanner!,
              appearanceCard,
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.hairline),
                ),
                child: Column(
                  children: [
                    _HubRow(
                      icon: Icons.calendar_month_outlined,
                      title: 'Semesters & Week Parity',
                      subtitle: '$semName · Manage academic terms',
                      onTap: () => _openSubpage(context, MobileSettingsSubpageKind.semesters),
                    ),
                    Divider(height: 1, indent: 60, color: c.hairline),
                    _HubRow(
                      icon: Icons.bolt_rounded,
                      title: 'Connected Sources',
                      subtitle: 'Moodle LMS, Gmail & ICS feeds',
                      trailingPill: liveCount > 0 ? '$liveCount Live' : null,
                      onTap: () => _openSubpage(context, MobileSettingsSubpageKind.sources),
                    ),
                    Divider(height: 1, indent: 60, color: c.hairline),
                    _HubRow(
                      icon: Icons.notifications_none_rounded,
                      title: 'Notifications & Quiet Hours',
                      subtitle: 'Reminders, overnight quiet hours & sync',
                      onTap: () => _openSubpage(context, MobileSettingsSubpageKind.notifications),
                    ),
                    Divider(height: 1, indent: 60, color: c.hairline),
                    _HubRow(
                      icon: Icons.lock_outline_rounded,
                      title: 'Backups & Sync Diagnostics',
                      subtitle: 'Encrypted .qradar archive & health log',
                      onTap: () => _openSubpage(context, MobileSettingsSubpageKind.backupsDiagnostics),
                    ),
                    Divider(height: 1, indent: 60, color: c.hairline),
                    _HubRow(
                      icon: Icons.auto_awesome_outlined,
                      title: 'Timetable AI & App Updates',
                      subtitle: 'Offline OCR, BYOK AI & release channel',
                      onTap: () => _openSubpage(context, MobileSettingsSubpageKind.aiUpdates),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HubRow extends StatelessWidget {
  const _HubRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingPill,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingPill;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.hairline),
              ),
              child: Icon(icon, size: 18, color: c.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
                  const SizedBox(height: 1.5),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.inkMuted),
                  ),
                ],
              ),
            ),
            if (trailingPill != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.calm.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.calm.withValues(alpha: 0.32)),
                ),
                child: Text(trailingPill!, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.calm)),
              ),
            ],
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 20, color: c.inkMuted),
          ],
        ),
      ),
    );
  }
}
