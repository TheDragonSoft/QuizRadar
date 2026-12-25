import 'package:flutter/material.dart';

import '../shared/observatory_ui.dart';

/// Shared disconnect confirmation dialog with optional source-only item cleanup
/// used by `SettingsMoodleCard` (`UC-05.2`) and `SettingsGoogleAndBackupCard`
/// (`UC-06.2`). Returns `null` on cancel, or `removeOnly` bool on confirm.
Future<bool?> showDisconnectSourceDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String checkboxLabel,
  required String confirmLabel,
}) {
  var removeOnly = false;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => ObservatoryDialogFrame(
        title: title,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, removeOnly),
            child: Text(confirmLabel),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(body, style: Theme.of(ctx).textTheme.bodyMedium),
            const SizedBox(height: 10),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: removeOnly,
              onChanged: (v) => setState(() => removeOnly = v ?? false),
              title: Text(checkboxLabel, style: const TextStyle(fontSize: 13.5)),
            ),
          ],
        ),
      ),
    ),
  );
}
