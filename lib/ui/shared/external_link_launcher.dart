import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/util/external_url_guard.dart';

/// Opens a validated `http://`/`https://` link in the system browser with
/// `context.mounted`-guarded clipboard fallback (`UC-04.10`).
Future<bool> launchSafeExternalUrl(
  BuildContext context,
  String? rawUrl,
) async {
  final uri = ExternalUrlGuard.parseSafeHttpUri(rawUrl);
  if (uri == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Unsupported link — only http/https links can be opened.',
            ),
          ),
        );
    }
    return false;
  }

  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }

  if (!opened) {
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Could not open link — copied to clipboard.'),
          ),
        );
    }
  }
  return opened;
}
