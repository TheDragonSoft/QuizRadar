import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import 'onboarding_steps.dart';

/// 3-step guided first-run setup (`UC-01.1`) with zero login walls.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  late final TextEditingController _termCtrl = TextEditingController(
    text: _defaultTermName(DateTime.now()),
  );
  final _urlCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  String? _startDateIso;
  String? _endDateIso;
  bool _showMoodleForm = false;
  bool _connecting = false;
  String? _error;

  static String _defaultTermName(DateTime now) {
    final season = now.month >= 8 ? 'Fall' : (now.month >= 5 ? 'Summer' : 'Spring');
    return '$season ${now.year}';
  }

  @override
  void dispose() {
    _termCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null || !mounted) return;
    final iso = '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() {
      if (isStart) {
        _startDateIso = iso;
      } else {
        _endDateIso = iso;
      }
      _error = null;
    });
  }

  Future<void> _saveTermAndNext() async {
    final name = _termCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a semester name (e.g. Spring 2027).');
      return;
    }
    if (_startDateIso != null && _endDateIso != null && _endDateIso!.compareTo(_startDateIso!) <= 0) {
      setState(() => _error = 'End date must be after start date.');
      return;
    }
    setState(() => _error = null);
    try {
      final semNotifier = ref.read(semesterNotifierProvider.notifier);
      final cur = ref.read(semesterNotifierProvider).valueOrNull;
      final active = cur?.activeSemester;
      if (active != null && active.id == kDefaultSemesterId) {
        await semNotifier.editSemester(
          semesterId: active.id,
          name: name,
          startDateIso: _startDateIso,
          endDateIso: _endDateIso,
          weekAAnchorIso: _startDateIso,
        );
      }
      if (mounted) setState(() => _step = 1);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _connectMoodle() async {
    setState(() { _connecting = true; _error = null; });
    try {
      await ref.read(authNotifierProvider.notifier).connectMoodle(
        baseUrl: _urlCtrl.text,
        username: _userCtrl.text,
        password: _passCtrl.text,
      );
      await ref.read(syncNotifierProvider.notifier).syncAllSources();
      if (mounted) setState(() => _showMoodleForm = false);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _connectGoogle() async {
    setState(() { _connecting = true; _error = null; });
    try {
      await ref.read(authNotifierProvider.notifier).connectGoogle();
      await ref.read(syncNotifierProvider.notifier).syncAllSources();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _finish() => ref.read(settingsNotifierProvider.notifier).completeOnboarding();

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CelestialSky(
                    mode: appState.themeMode,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ObservatoryEmblem(mode: appState.themeMode, size: 26, onDarkSky: true),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'QuizRadar',
                                  style: ObservatoryType.display(context, size: 26, color: Colors.white),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: ObservatoryRadius.chip,
                                ),
                                child: Text(
                                  'Step ${_step + 1} of 3',
                                  style: ObservatoryType.mono(context, size: 11.5, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Local-first academic radar for your classes, exams, grades, and live schedule changes.',
                            style: TextStyle(fontSize: 13.5, height: 1.45, color: Colors.white.withValues(alpha: 0.86)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: switch (_step) {
                        0 => OnboardingTermStep(
                          termNameCtrl: _termCtrl,
                          startDateIso: _startDateIso,
                          endDateIso: _endDateIso,
                          themeMode: appState.themeMode,
                          error: _error,
                          onPickStartDate: () => _pickDate(isStart: true),
                          onPickEndDate: () => _pickDate(isStart: false),
                          onSelectTheme: (m) => ref.read(settingsNotifierProvider.notifier).setTheme(m),
                          onContinue: _saveTermAndNext,
                          onSkip: _finish,
                        ),
                        1 => OnboardingSourcesStep(
                          moodleConnected: appState.moodleConnected,
                          gmailConnected: appState.gmailConnected,
                          courseCount: appState.courses.length,
                          showMoodleForm: _showMoodleForm,
                          connecting: _connecting,
                          error: _error,
                          urlCtrl: _urlCtrl,
                          userCtrl: _userCtrl,
                          passCtrl: _passCtrl,
                          onToggleMoodleForm: () => setState(() => _showMoodleForm = !_showMoodleForm),
                          onConnectMoodle: _connectMoodle,
                          onConnectGoogle: _connectGoogle,
                          onImportTimetable: () => showTimetableImport(context),
                          onBack: () => setState(() { _step = 0; _error = null; }),
                          onContinue: () => setState(() { _step = 2; _error = null; }),
                        ),
                        _ => _ReadyStep(
                          termName: _termCtrl.text.trim(),
                          appState: appState,
                          onBack: () => setState(() => _step = 1),
                          onOpenRadar: _finish,
                        ),
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadyStep extends StatelessWidget {
  const _ReadyStep({
    required this.termName,
    required this.appState,
    required this.onBack,
    required this.onOpenRadar,
  });

  final String termName;
  final AppState appState;
  final VoidCallback onBack;
  final VoidCallback onOpenRadar;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final sources = <String>[
      if (appState.moodleConnected) 'Moodle',
      if (appState.gmailConnected) 'Gmail',
      if (appState.icsSubscriptions.isNotEmpty) '${appState.icsSubscriptions.length} calendar feed(s)',
    ];
    final sourceSummary = sources.isEmpty ? 'Local manual mode (offline)' : sources.join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle_rounded, color: c.calm, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Ready for $termName', style: Theme.of(context).textTheme.titleMedium),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Sources: $sourceSummary', style: TextStyle(fontSize: 13.5, color: c.ink)),
        const SizedBox(height: 4),
        Text(
          '${appState.courses.length} courses · ${appState.slots.length} weekly slots · ${appState.assessments.length} assessments',
          style: ObservatoryType.mono(context, size: 12.5),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: onBack,
              child: const Text('Back'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: onOpenRadar,
                child: const Text('Open Radar'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
