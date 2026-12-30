import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/tokens.dart';
import '../import/timetable_import_dialog.dart';
import '../shared/inline_error_banner.dart';
import '../shared/moodle_credentials_fields.dart';
import '../shared/observatory_haptics.dart';
import 'onboarding_chrome.dart';
import 'onboarding_steps.dart';

/// 3-step guided first-run setup (`UC-01.1`) adapted for Desktop Lunar Split,
/// Tablet Canopy Deck, and Mobile Starry Sky — zero login walls, non-blocking sync.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  int _stepDirection = 1;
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
  bool _savingTerm = false;
  bool _signingInMoodle = false;
  bool _signingInGoogle = false;
  bool _finishing = false;
  String? _termError;
  String? _gmailError;

  static String _defaultTermName(DateTime now) {
    final season = now.month >= 8 ? 'Fall' : (now.month >= 5 ? 'Summer' : 'Spring');
    return '$season ${now.year}';
  }

  static bool _hasSyncWarning(AppState s, String source) {
    final latest = s.latestRunFor(source);
    if (latest == null) return false;
    return latest.status == SyncRunStatus.failedTransient ||
        latest.status == SyncRunStatus.authExpired;
  }

  static bool _isPartialSync(AppState s, String source) =>
      s.latestRunFor(source)?.status == SyncRunStatus.partialSuccess;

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
    if (_savingTerm) return;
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
    setState(() { _savingTerm = true; _termError = null; });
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
      if (mounted) {
        ObservatoryHaptics.selection();
        setState(() {
          _stepDirection = 1;
          _step = 1;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _termError = formatUserError(e));
    } finally {
      if (mounted) setState(() => _savingTerm = false);
    }
  }

  Future<void> _connectMoodle() async {
    if (_signingInMoodle) return;
    if (!_moodle.validate(useToken: false)) {
      if (_gmailError != null) setState(() => _gmailError = null);
      return;
    }
    final auth = ref.read(authNotifierProvider.notifier);
    final sync = ref.read(syncNotifierProvider.notifier);
    setState(() { _signingInMoodle = true; _gmailError = null; });
    try {
      await auth.connectMoodle(
        baseUrl: _moodle.urlCtrl.text,
        username: _moodle.userCtrl.text,
        password: _moodle.passCtrl.text,
      );
      unawaited(sync.syncSingleSource('moodle'));
      if (mounted) {
        _moodle.passCtrl.clear();
        _moodle.clearErrors();
        setState(() => _showMoodleForm = false);
      }
    } catch (e) {
      if (mounted) _moodle.applyError(context, e);
    } finally {
      if (mounted) setState(() => _signingInMoodle = false);
    }
  }

  Future<void> _connectGoogle() async {
    if (_signingInGoogle) return;
    final auth = ref.read(authNotifierProvider.notifier);
    final sync = ref.read(syncNotifierProvider.notifier);
    setState(() { _signingInGoogle = true; _gmailError = null; });
    try {
      await auth.connectGoogle();
      unawaited(sync.syncSingleSource('gmail'));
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
      if (mounted) setState(() => _signingInGoogle = false);
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    try {
      await ref.read(settingsNotifierProvider.notifier).completeOnboarding();
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();

    final reduced = ObservatoryMotion.isReduced(context);

    return OnboardingScaffold(
      step: _step,
      themeMode: appState.themeMode,
      termPreview: _termCtrl.text,
      child: AnimatedSwitcher(
        duration: ObservatoryMotion.resolve(context, ObservatoryMotion.standard),
        switchInCurve: ObservatoryMotion.enterCurve,
        switchOutCurve: ObservatoryMotion.exitCurve,
        transitionBuilder: (child, animation) {
          if (reduced) return child;
          final isIncoming = child.key == ValueKey(_step);
          final begin = Offset((isIncoming ? _stepDirection * 0.07 : -_stepDirection * 0.05), 0);
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(begin: begin, end: Offset.zero).animate(animation),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(
          key: ValueKey(_step),
          child: switch (_step) {
            0 => OnboardingTermStep(
              termNameCtrl: _termCtrl,
              startDateIso: _startDateIso,
              endDateIso: _endDateIso,
              themeMode: appState.themeMode,
              error: _termError,
              savingTerm: _savingTerm,
              onPickStartDate: () => _pickDate(isStart: true),
              onPickEndDate: () => _pickDate(isStart: false),
              onSelectTheme: (m) {
                ObservatoryHaptics.selection();
                ref.read(settingsNotifierProvider.notifier).setTheme(m);
              },
              onContinue: _saveTermAndNext,
              onSkip: _finish,
            ),
            1 => OnboardingSourcesStep(
              moodleConnected: appState.moodleConnected,
              gmailConnected: appState.gmailConnected,
              courseCount: appState.courses.length,
              assessmentCount: appState.assessments.length,
              slotCount: appState.slots.length,
              showMoodleForm: _showMoodleForm,
              signingInMoodle: _signingInMoodle,
              signingInGoogle: _signingInGoogle,
              moodleSyncing: appState.isSourceSyncing('moodle'),
              moodleQueued: appState.isSourceQueued('moodle'),
              moodleWarning: _hasSyncWarning(appState, 'moodle'),
              moodlePartial: _isPartialSync(appState, 'moodle'),
              gmailSyncing: appState.isSourceSyncing('gmail'),
              gmailQueued: appState.isSourceQueued('gmail'),
              gmailWarning: _hasSyncWarning(appState, 'gmail'),
              gmailPartial: _isPartialSync(appState, 'gmail'),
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
              onBack: () {
                ObservatoryHaptics.selection();
                setState(() {
                  _stepDirection = -1;
                  _step = 0;
                  _moodle.clearErrors();
                  _gmailError = null;
                });
              },
              onContinue: () {
                ObservatoryHaptics.selection();
                setState(() {
                  _stepDirection = 1;
                  _step = 2;
                  _moodle.clearErrors();
                  _gmailError = null;
                });
              },
            ),
            _ => OnboardingReadyStep(
              termName: _termCtrl.text.trim(),
              appState: appState,
              finishing: _finishing,
              onBack: () {
                ObservatoryHaptics.selection();
                setState(() {
                  _stepDirection = -1;
                  _step = 1;
                });
              },
              onOpenRadar: _finish,
            ),
          },
        ),
      ),
    );
  }
}
