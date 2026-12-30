import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connectors/ics/ics_client.dart';
import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/busy_label.dart';

/// Calendar Feeds (.ics) subscription management card (`UC-06.4`, `UC-06.5`)
/// with `webcal://` normalization, query-stripped `safeDisplayUrl` display,
/// per-feed enable & recurring-slot toggles, and last sync status.
class SettingsIcsFeedsCard extends ConsumerStatefulWidget {
  const SettingsIcsFeedsCard({super.key, required this.onStatus});
  final ValueChanged<String> onStatus;

  @override
  ConsumerState<SettingsIcsFeedsCard> createState() =>
      _SettingsIcsFeedsCardState();
}

class _SettingsIcsFeedsCardState extends ConsumerState<SettingsIcsFeedsCard> {
  final _urlCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  bool _importRecurring = false;
  bool _adding = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  Future<void> _addFeed() async {
    if (_adding) return;
    final settings = ref.read(settingsNotifierProvider.notifier);
    final sync = ref.read(syncNotifierProvider.notifier);
    setState(() => _adding = true);
    try {
      await settings.addIcsSubscription(
        url: _urlCtrl.text,
        label: _labelCtrl.text,
        importRecurringSlots: _importRecurring,
      );
      unawaited(sync.syncSingleSource('ics'));
      if (!mounted) return;
      _urlCtrl.clear();
      _labelCtrl.clear();
      setState(() => _importRecurring = false);
      widget.onStatus('Calendar feed added. Syncing in the background…');
    } catch (e) {
      final raw = e is ArgumentError
          ? (e.message?.toString() ?? e.toString())
          : e is StateError
              ? e.message
              : e.toString();
      final safe = SyncRun.sanitizeErrorMessage(raw) ?? 'Check the URL and try again.';
      if (mounted) widget.onStatus('Could not add calendar feed: $safe');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final icsSubscriptions = ref.watch(
      settingsNotifierProvider.select((s) => s.valueOrNull?.icsSubscriptions ?? const <IcsFeedSubscription>[]),
    );
    final c = context.obs;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Calendar feeds (.ics)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Add up to ${IcsFeedClient.maxFeeds} HTTPS or webcal:// links. Secret query tokens stay private on this device and are hidden from display.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlCtrl,
              enabled: !_adding,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.url],
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              decoration: const InputDecoration(
                labelText: 'Feed URL',
                hintText: 'https://…/export.ics or webcal://…',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _labelCtrl,
                    enabled: !_adding,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) { if (!_adding) _addFeed(); },
                    decoration: const InputDecoration(
                      labelText: 'Label (optional)',
                      hintText: 'University Calendar',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _adding ? null : _addFeed,
                  child: _adding ? const BusyLabel('Adding…') : const Text('Add'),
                ),
              ],
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              value: _importRecurring,
              onChanged: (v) => setState(() => _importRecurring = v ?? false),
              title: const Text(
                'Import recurring weekly classes from this feed',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
            if (icsSubscriptions.isNotEmpty) const SizedBox(height: 6),
            for (final sub in icsSubscriptions)
              _IcsSubscriptionTile(
                sub: sub,
                onToggleEnabled: (enabled) => ref
                    .read(settingsNotifierProvider.notifier)
                    .updateIcsSubscription(sub.copyWith(enabled: enabled)),
                onToggleRecurring: (rec) => ref
                    .read(settingsNotifierProvider.notifier)
                    .updateIcsSubscription(sub.copyWith(importRecurringSlots: rec)),
                onRemove: () => ref
                    .read(settingsNotifierProvider.notifier)
                    .removeIcsFeed(sub.id),
              ),
            if (icsSubscriptions.isEmpty)
              Text(
                'No calendar feeds subscribed yet.',
                style: TextStyle(fontSize: 12.5, color: c.inkMuted),
              ),
          ],
        ),
      ),
    );
  }
}

class _IcsSubscriptionTile extends StatelessWidget {
  const _IcsSubscriptionTile({
    required this.sub,
    required this.onToggleEnabled,
    required this.onToggleRecurring,
    required this.onRemove,
  });

  final IcsFeedSubscription sub;
  final ValueChanged<bool> onToggleEnabled;
  final ValueChanged<bool> onToggleRecurring;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final meta = sub.lastError != null
        ? 'Error: ${sub.lastError}'
        : (sub.lastSyncedIso != null
              ? 'Synced · ${sub.lastItemCount} ${sub.lastItemCount == 1 ? 'event' : 'events'}'
              : 'Not synced yet');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: ObservatoryRadius.chip,
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        children: [
          Switch.adaptive(
            value: sub.enabled,
            onChanged: onToggleEnabled,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sub.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                Text(
                  sub.safeDisplayUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ObservatoryType.mono(context, size: 11),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      meta,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: sub.lastError != null ? c.critical : c.inkMuted,
                      ),
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        sub.importRecurringSlots ? 'Classes: On' : 'Classes: Off',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onPressed: () =>
                          onToggleRecurring(!sub.importRecurringSlots),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove ${sub.label}',
            onPressed: onRemove,
            icon: Icon(Icons.close_rounded, size: 17, color: c.inkMuted),
          ),
        ],
      ),
    );
  }
}
