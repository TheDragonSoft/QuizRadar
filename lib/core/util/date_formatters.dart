import '../models/models.dart';

/// Pure-Dart human-friendly date & time formatters (`05-DESIGN-AND-BRAND.md`).
/// Strictly enforces Honesty Doctrine: unknown values render as `—` and times
/// are never fabricated (`00:00` is never invented when `startTime == null`).
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

DateTime? _parseDateOnly(String? iso) {
  if (iso == null || iso.trim().isEmpty) return null;
  final trimmed = iso.trim();
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
  if (match == null) return null;
  final y = int.tryParse(match.group(1)!);
  final m = int.tryParse(match.group(2)!);
  final d = int.tryParse(match.group(3)!);
  if (y == null || m == null || d == null || m < 1 || m > 12 || d < 1 || d > 31) {
    return null;
  }
  final parsed = DateTime(y, m, d);
  if (parsed.year != y || parsed.month != m || parsed.day != d) return null;
  return parsed;
}

/// Formats `YYYY-MM-DD` as `"Mon, Dec 28"` (or `"Today"` / `"Tomorrow"` when
/// [useRelative] is true), returning `—` when unknown or invalid.
String formatHumanDate(
  String? dateIso, {
  DateTime? now,
  bool useRelative = false,
}) {
  final parsed = _parseDateOnly(dateIso);
  if (parsed == null) return kUnknownDisplay;
  final ref = now ?? DateTime.now();
  final refDay = DateTime(ref.year, ref.month, ref.day);
  final diff = parsed.difference(refDay).inDays;
  if (useRelative) {
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return 'Yesterday';
  }
  final wd = _weekdays[parsed.weekday - 1];
  final mo = _months[parsed.month - 1];
  final sameYear = parsed.year == ref.year;
  return sameYear ? '$wd, $mo ${parsed.day}' : '$wd, $mo ${parsed.day}, ${parsed.year}';
}

/// Formats date + optional time as `"Mon, Dec 28 · 10:00"` (or `"Mon, Dec 28"`
/// when [startTime] is null). Never fabricates a missing time.
String formatHumanDateTime(
  String? dateIso,
  String? startTime, {
  DateTime? now,
  bool useRelative = false,
}) {
  final dateLabel = formatHumanDate(dateIso, now: now, useRelative: useRelative);
  if (dateLabel == kUnknownDisplay) return kUnknownDisplay;
  final t = startTime?.trim();
  if (t == null || t.isEmpty) return dateLabel;
  return '$dateLabel · $t';
}

/// Formats a countdown badge (`Today`, `Tomorrow`, `In 3d`, `2d ago`, or `—`).
String formatCountdownLabel(int? daysUntil, {bool compact = false}) {
  if (daysUntil == null) return kUnknownDisplay;
  if (daysUntil == 0) return 'Today';
  if (daysUntil == 1) return 'Tomorrow';
  if (daysUntil > 1) return compact ? '${daysUntil}d' : 'In ${daysUntil}d';
  return '${daysUntil.abs()}d ago';
}

/// Formats an ISO-8601 UTC/local timestamp (e.g., `ChangeEvent.detectedAtIso`)
/// into local human-readable text (`"Dec 24 · 11:30"`) with zero `UTC` jargon.
String formatHumanTimestamp(String? timestampIso, {DateTime? now}) {
  if (timestampIso == null || timestampIso.trim().isEmpty) return kUnknownDisplay;
  final dt = DateTime.tryParse(timestampIso.trim())?.toLocal();
  if (dt == null) return kUnknownDisplay;
  final ref = now ?? DateTime.now();
  final mo = _months[dt.month - 1];
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final sameYear = dt.year == ref.year;
  return sameYear ? '$mo ${dt.day} · $hh:$mm' : '$mo ${dt.day}, ${dt.year} · $hh:$mm';
}

/// Joins present inline card metadata parts with `' · '`, dropping null,
/// empty, or `'—'` (`kUnknownDisplay`) entries so cards never show dangling
/// `'· —'` or `'— · —'`. Labeled fact tables continue using `kUnknownDisplay`.
String formatInlineCardMeta(Iterable<String?> parts) {
  final clean = <String>[];
  for (final raw in parts) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == kUnknownDisplay) continue;
    clean.add(trimmed);
  }
  return clean.join(' · ');
}
