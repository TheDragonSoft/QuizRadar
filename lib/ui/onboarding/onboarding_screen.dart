import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../import/timetable_import_dialog.dart';
import '../shared/inline_error_banner.dart';
import '../shared/moodle_credentials_fields.dart';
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
  final _moodle = MoodleSignInController();
  final _gmailErrorKey = GlobalKey();

  String? _startDateIso;
  String? _endDateIso;
  bool _showMoodleForm = false;
  bool _connecting = false;
  String? _termError;
  String? _gmailError;

  static String _defaultTermName(DateTime now) {
    final season = now.month >= 8 ? 'Fall' : (now.month >= 5 ? 'Summer' : 'Spring');
    return '$season ${now.year}';
  }

  @override
  void dispose() {
    _termCtrl.dispose();
    _moodle.dispose();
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
    final iso =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() {
      if (isStart) {
        _startDateIso = iso;
      } else {
        _endDateIso = iso;
      }
      _termError = null;
    });
  }

  Future<void> _saveTermAndNext() async {
    final name = _termCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _termError = 'Enter a semester name (e.g. Spring 2027).');
      return;
    }
    if (_startDateIso != null &&
        _endDateIso != null &&
        _endDateIso!.compareTo(_startDateIso!) <= 0) {
      setState(() => _termError = 'End date must be after start date.');
      return;
    }
    setState(() => _termError = null);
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
      if (mounted) setState(() => _termError = formatUserError(e));
    }
  }

  Future<void> _connectMoodle() async {
    if (_connecting) return;
    if (!_moodle.validate(useToken: false)) {
      if (_gmailError != null) setState(() => _gmailError = null);
      return;
    }
    setState(() {
      _connecting = true;
      _gmailError = null;
    });
    try {
      await ref.read(authNotifierProvider.notifier).connectMoodle(
        baseUrl: _moodle.urlCtrl.text,
        username: _moodle.userCtrl.text,
        password: _moodle.passCtrl.text,
      );
      if (!mounted) return;
      _moodle.passCtrl.clear();
      _moodle.clearErrors();
      await ref.read(syncNotifierProvider.notifier).syncAllSources();
      if (mounted) setState(() => _showMoodleForm = false);
    } catch (e) {
      if (mounted) _moodle.applyError(context, e);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _connectGoogle() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _gmailError = null;
    });
    try {
      await ref.read(authNotifierProvider.notifier).connectGoogle();
      await ref.read(syncNotifierProvider.notifier).syncAllSources();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gmailError = formatUserError(
          e,
          fallback: "Google sign-in didn't finish. Try again, or choose another source.",
        );
      });
      scrollBannerIntoView(context, _gmailErrorKey);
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
          error: _termError,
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
          moodleController: _moodle,
          gmailError: _gmailError,
          gmailErrorKey: _gmailErrorKey,
          onToggleMoodleForm: () => setState(() {
            _showMoodleForm = !_showMoodleForm;
            if (!_showMoodleForm) _moodle.clearErrors();
          }),
          onConnectMoodle: _connectMoodle,
          onConnectGoogle: _connectGoogle,
          onImportTimetable: () => showTimetableImport(context),
          onBack: () => setState(() {
            _step = 0;
            _moodle.clearErrors();
            _gmailError = null;
          }),
          onContinue: () => setState(() {
            _step = 2;
            _moodle.clearErrors();
            _gmailError = null;
          }),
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
