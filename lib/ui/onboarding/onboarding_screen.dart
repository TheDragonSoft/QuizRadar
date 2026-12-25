import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../import/timetable_import_dialog.dart';
import 'onboarding_chrome.dart';
import 'onboarding_steps.dart';

/// 3-step guided first-run setup (`UC-01.1`) adapted for Desktop Lunar Split,
/// Tablet Canopy Deck, and Mobile Starry Sky — zero login walls.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  late final TextEditingController _termCtrl = TextEditingController(
    text: _defaultTermName(DateTime.now()),
  )..addListener(() {
      if (mounted) setState(() {});
    });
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
      final active = ref.read(semesterNotifierProvider).valueOrNull?.activeSemester;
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
        baseUrl: _urlCtrl.text, username: _userCtrl.text, password: _passCtrl.text,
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

    return OnboardingScaffold(
      step: _step,
      themeMode: appState.themeMode,
      termPreview: _termCtrl.text,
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
          slotCount: appState.slots.length,
          showMoodleForm: _showMoodleForm,
          connecting: _connecting,
          error: _error,
          urlCtrl: _urlCtrl,
          userCtrl: _userCtrl,
          passCtrl: _passCtrl,
          onToggleMoodleForm: () => setState(() => _showMoodleForm = !_showMoodleForm),
          onConnectMoodle: _connectMoodle,
          onConnectGoogle: _connectGoogle,
          onImportTimetable: () => showTimetableImport(context, completeOnboarding: false),
          onBack: () => setState(() { _step = 0; _error = null; }),
          onContinue: () => setState(() { _step = 2; _error = null; }),
        ),
        _ => OnboardingReadyStep(
          termName: _termCtrl.text.trim(),
          appState: appState,
          onBack: () => setState(() => _step = 1),
          onOpenRadar: _finish,
        ),
      },
    );
  }
}
