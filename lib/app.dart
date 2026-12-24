import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/models.dart';
import 'state/app_controller.dart';
import 'theme/tokens.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'ui/shell/app_shell.dart';

class QuizRadarApp extends ConsumerWidget {
  const QuizRadarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(appControllerProvider);
    final mode = asyncState.value?.themeMode ?? AppThemeMode.obsidianNight;
    final disableAnim =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return MaterialApp(
      title: 'QuizRadar',
      debugShowCheckedModeBanner: false,
      theme: buildObservatoryTheme(mode),
      themeAnimationDuration: (disableAnim || !asyncState.hasValue)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      home: asyncState.when(
        loading: () => Scaffold(
          backgroundColor: ObservatoryColors.forMode(mode).canvas,
          body: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
        error: (err, _) => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Failed to open local database: $err'),
            ),
          ),
        ),
        data: (state) => state.onboardingDone
            ? const AppShell()
            : const OnboardingScreen(),
      ),
    );
  }
}
