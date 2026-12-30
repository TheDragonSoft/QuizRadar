import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import '../shell/mobile_chrome.dart';
import 'mobile_settings_subpage.dart';
import 'settings_section_group.dart';

/// Mobile Settings Hub (`< 600px`) sharing the exact 5-group taxonomy as Desktop,
/// with collapsing celestial sky header, interactive semester switcher,
/// honest live status pills, and active-tab scroll-to-top support.
class MobileSettingsHub extends StatefulWidget {
  const MobileSettingsHub({
    super.key,
    required this.appState,
    required this.appearanceCard,
    this.statusBanner,
    this.scrollToTopNonce = 0,
    this.onSync,
  });

  final AppState appState;
  final Widget appearanceCard;
  final Widget? statusBanner;
  final int scrollToTopNonce;
  final VoidCallback? onSync;

  @override
  State<MobileSettingsHub> createState() => _MobileSettingsHubState();
}

class _MobileSettingsHubState extends State<MobileSettingsHub> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant MobileSettingsHub oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollToTopNonce != oldWidget.scrollToTopNonce &&
        _scrollController.hasClients &&
        _scrollController.offset > 0) {
      if (ObservatoryMotion.isReduced(context)) {
        _scrollController.jumpTo(0);
      } else {
        _scrollController.animateTo(
          0,
          duration: ObservatoryMotion.standard,
          curve: ObservatoryMotion.springCurve,
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _openSubpage(BuildContext context, SettingsSectionGroup group) {
    Navigator.of(context).push(
      observatoryPageRoute<void>((_) => MobileSettingsSubpage(group: group)),
    );
  }

  static String _syncIntervalLabel(AppState s) =>
      s.autoSyncMinutes > 0 ? 'Every ${s.autoSyncMinutes}m' : 'Manual';

  static String _notificationsSubtitle(AppState s) {
    if (s.quietHours.enabled) return 'Quiet hours on';
    if (!s.examRemindersEnabled && !s.changeAlertsEnabled) return 'Alerts paused';
    return 'Reminders & alerts';
  }

  static String _lastSyncFreshness(AppState s, int liveCount, [DateTime? now]) {
    DateTime? latest;
    for (final run in s.recentSyncRuns) {
      if (run.status != SyncRunStatus.succeeded && run.status != SyncRunStatus.partialSuccess) continue;
      final parsed = DateTime.tryParse(run.finishedAtIso ?? run.startedAtIso)?.toLocal();
      if (parsed != null && (latest == null || parsed.isAfter(latest))) latest = parsed;
    }
    if (latest == null) return liveCount > 0 ? 'Not synced yet' : 'Local-only';
    final diff = (now ?? DateTime.now()).difference(latest);
    if (diff.inMinutes < 1) return 'Synced just now';
    if (diff.inMinutes < 60) return 'Synced ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Synced ${diff.inHours}h ago';
    return 'Synced ${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final appState = widget.appState;
    final semName = appState.viewingSemester?.name ?? kDefaultSemesterName;
    final liveCount = (appState.moodleConnected ? 1 : 0) +
        (appState.gmailConnected ? 1 : 0) +
        (appState.icsFeedUrls.isNotEmpty ? 1 : 0);
    final authExpired = appState.moodleAuthExpired || appState.gmailAuthExpired;
    final freshness = _lastSyncFreshness(appState, liveCount);
    final bottomPad = 104 + MediaQuery.paddingOf(context).bottom;
    final rows = SettingsSectionGroup.values;

    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        MobileCelestialSliverHeader(
          themeMode: appState.themeMode,
          semesterName: semName,
          isSyncing: appState.isSyncing,
          title: 'Settings',
          expandedHeight: 132,
          showSync: !appState.isViewingArchived && liveCount > 0,
          onTapSemester: () => showMobileSemesterSwitcherSheet(context),
          onSync: widget.onSync,
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
          sliver: SliverList.list(
            children: [
              if (widget.statusBanner != null) widget.statusBanner!,
              widget.appearanceCard,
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
                      _buildRow(context, rows[i], semName, liveCount, authExpired, freshness),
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

  Widget _buildRow(
    BuildContext context,
    SettingsSectionGroup group,
    String semName,
    int liveCount,
    bool authExpired,
    String freshness,
  ) {
    final c = context.obs;
    final s = widget.appState;
    return switch (group) {
      SettingsSectionGroup.appearanceAndSemesters => _HubRow(
        icon: Icons.calendar_month_rounded,
        title: 'Semesters & Week Parity',
        subtitle: s.isViewingArchived
            ? '$semName (archived) · Switch term'
            : '$semName · Manage academic terms',
        onTap: () => _openSubpage(context, group),
      ),
      SettingsSectionGroup.connectedSources => _HubRow(
        icon: group.icon,
        title: group.title,
        subtitle: 'Moodle, Gmail & ICS',
        statusLabel: authExpired ? 'Reconnect' : (liveCount > 0 ? '$liveCount connected' : 'Not connected'),
        statusColor: authExpired ? c.high : (liveCount > 0 ? c.calm : c.inkMuted),
        showWarningDot: authExpired,
        onTap: () => _openSubpage(context, group),
      ),
      SettingsSectionGroup.notificationsAndSync => _HubRow(
        icon: group.icon,
        title: group.title,
        subtitle: _notificationsSubtitle(s),
        statusLabel: _syncIntervalLabel(s),
        statusColor: s.autoSyncMinutes > 0 ? c.accent : c.inkMuted,
        onTap: () => _openSubpage(context, group),
      ),
      SettingsSectionGroup.privacyBackupsDiagnostics => _HubRow(
        icon: group.icon,
        title: group.title,
        subtitle: 'Drive sync & .qradar backup',
        statusLabel: freshness,
        statusColor: (freshness == 'Local-only' || freshness == 'Not synced yet')
            ? c.inkMuted
            : c.calm,
        onTap: () => _openSubpage(context, group),
      ),
      SettingsSectionGroup.aiAndUpdates => _HubRow(
        icon: group.icon,
        title: group.title,
        subtitle: group.subtitle,
        onTap: () => _openSubpage(context, group),
      ),
    };
  }
}

class _HubRow extends StatelessWidget {
  const _HubRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.statusLabel,
    this.statusColor,
    this.showWarningDot = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? statusLabel;
  final Color? statusColor;
  final bool showWarningDot;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final chipColor = statusColor ?? c.calm;

    return Semantics(
      button: true,
      child: ObservatoryHoverTile(
        onTap: onTap,
        haptic: true,
        borderRadius: BorderRadius.zero,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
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
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.inkMuted)),
                  ],
                ),
              ),
              if (statusLabel != null) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: chipColor.withValues(alpha: 0.12),
                      borderRadius: ObservatoryRadius.pill,
                      border: Border.all(color: chipColor.withValues(alpha: 0.30)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (showWarningDot) ...[
                        Container(width: 6, height: 6, decoration: BoxDecoration(color: chipColor, shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          statusLabel!, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: chipColor, fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ),
                    ]),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 20, color: c.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
