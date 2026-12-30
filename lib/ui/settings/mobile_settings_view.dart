import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'mobile_settings_subpage.dart';
import 'settings_section_group.dart';

/// Mobile Settings Hub (`< 600px`) sharing the exact 5-group taxonomy as Desktop.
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

  void _openSubpage(BuildContext context, SettingsSectionGroup group) {
    Navigator.of(context).push(
      observatoryPageRoute<void>(
        (_) => MobileSettingsSubpage(group: group),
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

    final rows = SettingsSectionGroup.values;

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
          child: Text(
            'Settings',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: ObservatorySkyTokens.headerForeground(appState.themeMode),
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
                  borderRadius: ObservatoryRadius.sheet,
                  border: Border.all(color: c.hairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0) Divider(height: 1, indent: 60, color: c.hairline),
                      _HubRow(
                        icon: rows[i] == SettingsSectionGroup.appearanceAndSemesters
                            ? Icons.calendar_month_rounded
                            : rows[i].icon,
                        title: rows[i] == SettingsSectionGroup.appearanceAndSemesters
                            ? 'Semesters & Week Parity'
                            : rows[i].title,
                        subtitle: rows[i] == SettingsSectionGroup.appearanceAndSemesters
                            ? '$semName · Manage academic terms'
                            : rows[i].subtitle,
                        trailingPill: rows[i] == SettingsSectionGroup.connectedSources && liveCount > 0
                            ? '$liveCount Live'
                            : null,
                        onTap: () => _openSubpage(context, rows[i]),
                      ),
                    ],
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
    return ObservatoryHoverTile(
      onTap: onTap,
      haptic: true,
      borderRadius: BorderRadius.zero,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(ObservatoryRadius.sm),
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
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.inkMuted)),
              ],
            ),
          ),
          if (trailingPill != null) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.calm.withValues(alpha: 0.14),
                borderRadius: ObservatoryRadius.pill,
                border: Border.all(color: c.calm.withValues(alpha: 0.32)),
              ),
              child: Text(trailingPill!, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.calm)),
            ),
          ],
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, size: 20, color: c.inkMuted),
        ],
      ),
    );
  }
}
