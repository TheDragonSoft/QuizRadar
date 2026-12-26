import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';

/// Honest OCR failure banner + optional collapsible raw detected-text
/// diagnostics drawer + crop/re-pick recovery actions (`UC-07.1`).
class TimetableImportDiagnostics extends StatefulWidget {
  const TimetableImportDiagnostics({
    super.key,
    required this.errorMessage,
    required this.detectedLines,
    required this.canAdjustCrop,
    required this.onAdjustCrop,
    required this.onChangeImage,
  });

  final String errorMessage;
  final List<String> detectedLines;
  final bool canAdjustCrop;
  final VoidCallback onAdjustCrop;
  final VoidCallback onChangeImage;

  @override
  State<TimetableImportDiagnostics> createState() =>
      _TimetableImportDiagnosticsState();
}

class _TimetableImportDiagnosticsState
    extends State<TimetableImportDiagnostics> {
  bool _expanded = false;
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyText() async {
    await Clipboard.setData(ClipboardData(text: widget.detectedLines.join('\n')));
    if (!mounted) return;
    _copiedResetTimer?.cancel();
    setState(() => _copied = true);
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final count = widget.detectedLines.length;
    final lineLabel = '$count ${count == 1 ? 'line' : 'lines'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.critical.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.critical.withValues(alpha: 0.45)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, size: 18, color: c.critical),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.errorMessage,
                    style: TextStyle(fontSize: 13, color: c.ink, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.canAdjustCrop) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: widget.onAdjustCrop,
                icon: const Icon(Icons.crop_rotate_rounded, size: 18),
                label: const Text('Adjust crop'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: widget.onChangeImage,
                icon: const Icon(Icons.upload_file_rounded, size: 17),
                label: const Text('Change image'),
              ),
            ] else
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: widget.onChangeImage,
                icon: const Icon(Icons.upload_file_rounded, size: 17),
                label: const Text('Change image'),
              ),
          ],
        ),
        if (count > 0) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(
                _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 18,
              ),
              label: Text(
                _expanded ? 'Hide detected text' : 'Show detected text ($lineLabel)',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (_expanded) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 160),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        widget.detectedLines.join('\n'),
                        style: ObservatoryType.mono(context, size: 11.5, color: c.ink),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                      onPressed: _copyText,
                      icon: Icon(
                        _copied ? Icons.check_rounded : Icons.copy_rounded,
                        size: 16,
                      ),
                      label: Text(_copied ? 'Copied' : 'Copy text'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}
