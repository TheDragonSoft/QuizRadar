/// Pure-Dart external URL validator (`UC-04.10`).
/// Permits strictly `http://` or `https://` links with a non-empty host,
/// rejecting `javascript:`, `file:`, `data:`, `intent:`, or malformed URIs.
class ExternalUrlGuard {
  static Uri? parseSafeHttpUri(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    if (uri.host.isEmpty) return null;
    return uri;
  }

  static bool isSafeHttpUrl(String? raw) => parseSafeHttpUri(raw) != null;
}

final _venuePrefixRe = RegExp(
  r'^(room|rm\.?|hall|lab|laboratory|auditorium|building|bldg\.?|online|theater|theatre|amphitheater|studio|workshop|lecture\s+hall)\b',
  caseSensitive: false,
);

/// Formats a room/location honestly without redundant `"Room Hall C"` phrasing.
String formatRoomLabel(String? room, {String unknown = '—'}) {
  final t = room?.trim() ?? '';
  if (t.isEmpty || t == unknown) return unknown;
  if (_venuePrefixRe.hasMatch(t)) return t;
  return 'Room $t';
}
