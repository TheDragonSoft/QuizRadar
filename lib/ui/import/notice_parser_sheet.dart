import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ai/local_parser_service.dart';
import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../shared/observatory_ui.dart';
import 'notice_parser_preview.dart';

bool _isNoticeParserOpen = false;

/// Adaptive offline academic notice / WhatsApp / Moodle text parser sheet
/// powered by the downloaded on-device GGUF model (`LocalParserService`).
Future<void> showNoticeParserSheet(BuildContext context) async {
  if (_isNoticeParserOpen) return;
  _isNoticeParserOpen = true;
  try {
    if (MediaQuery.sizeOf(context).width < 600) {
      await showObservatorySheet<void>(
        context,
        builder: (_) => DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, sc) => ObservatorySheetFrame(
            title: 'Parse text offline',
            showCloseButton: true,
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: _NoticeParserBody(scrollController: sc),
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: context.obs.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(24),
          shape: RoundedRectangleBorder(
            borderRadius: ObservatoryRadius.sheet,
            side: BorderSide(color: context.obs.hairlineStrong),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(540.0, MediaQuery.sizeOf(context).width - 48),
              maxHeight: 680,
            ),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: _NoticeParserBody(),
            ),
          ),
        ),
      );
    }
  } finally {
    _isNoticeParserOpen = false;
  }
}

class _NoticeParserBody extends ConsumerStatefulWidget {
  const _NoticeParserBody({this.scrollController});
  final ScrollController? scrollController;

  @override
  ConsumerState<_NoticeParserBody> createState() => _NoticeParserBodyState();
}

class _NoticeParserBodyState extends ConsumerState<_NoticeParserBody> {
  final _ctrl = TextEditingController();
  bool _parsing = false;
  bool _saving = false;
  String? _error;
  ParsedEventPayload? _result;
  Duration? _elapsed;

  static const _samples = [
    (
      'Quiz notice (EN/AR)',
      'يا شباب Quiz 2 for CSE252 will be on Thursday 18/05/2027 at 10:30 AM in Hall 3. Covers Ch 4 & 5.',
    ),
    (
      'Moved lecture',
      'Reminder: Tuesday CS312 lecture on 2027-05-11 is moved from Hall 1 to Room B204 at 12:00-13:30.',
    ),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _todayIso() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  Future<void> _parse() async {
    if (_parsing || _saving) return;
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Paste an announcement or message first.');
      return;
    }
    final appState = ref.read(appControllerProvider).value ?? const AppState();
    setState(() {
      _parsing = true;
      _error = null;
      _result = null;
      _elapsed = null;
    });
    final sw = Stopwatch()..start();
    try {
      final res = await ref.read(localParserServiceProvider).parseText(
        rawText: text,
        referenceDateIso: _todayIso(),
        knownSchedule: appState.schedule,
        preferOnDevice: appState.aiBackendMode != AiBackendMode.localOpenAi,
        baseUrl: appState.localAiUrl,
        modelId: appState.localParserModelId,
      );
      sw.stop();
      if (!mounted) return;
      setState(() {
        _result = res;
        _elapsed = sw.elapsed;
        if (!res.hasActionableItems) {
          _error = 'No exams, deadlines, or schedule changes found in this text.';
        }
      });
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not parse this message offline. Check that a parser model is downloaded in Settings.',
        );
      }
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  Future<void> _applyParsed() async {
    final res = _result;
    if (res == null || !res.hasActionableItems || _saving) return;
    final appState = ref.read(appControllerProvider).value ?? const AppState();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final radar = ref.read(radarNotifierProvider.notifier);
      final courses = ref.read(coursesNotifierProvider.notifier);
      for (final a in res.assessments) {
        await radar.upsertManualAssessment(
          a,
          examRemindersEnabled: appState.examRemindersEnabled,
        );
      }
      for (final p in res.proposals) {
        await courses.saveException(p.toScheduleException());
      }
      if (res.slots.isNotEmpty) {
        await courses.applyExtractedSchedule(res.toScheduleData());
      }
      if (!mounted) return;
      final total = res.assessments.length + res.proposals.length + res.slots.length;
      showObservatoryToast(
        context,
        'Added $total parsed item${total == 1 ? '' : 's'} to QuizRadar.',
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save parsed items. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final activeTier = LocalParserService.modelById(appState.localParserModelId);
    final res = _result;

    return ListView(
      controller: widget.scrollController,
      shrinkWrap: widget.scrollController == null,
      children: [
        if (widget.scrollController == null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Parse text offline',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Close',
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        Text(
          'Paste a WhatsApp, Moodle, or syllabus message. Runs locally with ${activeTier.name}.',
          style: TextStyle(fontSize: 12.2, color: c.inkMuted, height: 1.35),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final sample in _samples)
              ActionChip(
                label: Text(sample.$1, style: const TextStyle(fontSize: 11.8)),
                onPressed: (_parsing || _saving)
                    ? null
                    : () => setState(() {
                          _ctrl.text = sample.$2;
                          _error = null;
                        }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _ctrl,
          minLines: 4,
          maxLines: 7,
          enabled: !_parsing && !_saving,
          decoration: const InputDecoration(
            hintText: 'Paste announcement, quiz date, or moved lecture notice...',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: (_parsing || _saving) ? null : _parse,
              icon: _parsing
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_outlined, size: 16),
              label: Text(_parsing ? 'Parsing offline...' : 'Parse offline'),
            ),
            if (res != null && res.hasActionableItems)
              FilledButton.tonalIcon(
                onPressed: _saving ? null : _applyParsed,
                icon: const Icon(Icons.check_rounded, size: 16),
                label: Text(_saving ? 'Saving...' : 'Add to Radar'),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(fontSize: 12.2, color: c.critical)),
        ],
        if (res != null && res.hasActionableItems)
          NoticeParserPreview(result: res, elapsed: _elapsed),
      ],
    );
  }
}
