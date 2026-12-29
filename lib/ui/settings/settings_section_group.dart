import 'package:flutter/material.dart';

/// Unified 5-group Settings taxonomy shared identically across Desktop & Mobile.
enum SettingsSectionGroup {
  appearanceAndSemesters(
    title: 'Appearance & Semesters',
    subtitle: 'Theme, active term & week parity',
    icon: Icons.palette_rounded,
  ),
  connectedSources(
    title: 'Connected Sources',
    subtitle: 'Moodle LMS, Gmail & ICS feeds',
    icon: Icons.bolt_rounded,
  ),
  notificationsAndSync(
    title: 'Notifications & Sync',
    subtitle: 'Reminders, quiet hours & background sync',
    icon: Icons.notifications_rounded,
  ),
  privacyBackupsDiagnostics(
    title: 'Privacy, Backups & Diagnostics',
    subtitle: 'Drive sync, .qradar archive & health log',
    icon: Icons.lock_rounded,
  ),
  aiAndUpdates(
    title: 'Timetable AI & Updates',
    subtitle: 'Offline OCR, BYOK AI & release channel',
    icon: Icons.auto_awesome_rounded,
  );

  const SettingsSectionGroup({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}
