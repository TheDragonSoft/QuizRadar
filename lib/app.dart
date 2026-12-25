import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/models.dart';
import 'state/app_controller.dart';
import 'theme/tokens.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'ui/shared/observatory_ui.dart';
import 'ui/shell/app_shell.dart';

class QuizRadarApp extends ConsumerWidget {
  const QuizRadarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(appControllerProvider);
    final mode = asyncState.value?.themeMode ?? AppThemeMode.obsidianNight;

    return MaterialApp(
      title: 'QuizRadar',
      debugShowCheckedModeBanner: false,
      theme: buildObservatoryTheme(mode),
      themeAnimationDuration: !asyncState.hasValue
          ? Duration.zero
          : ObservatoryMotion.resolve(context, ObservatoryMotion.fast),
      home: asyncState.when(
        loading: () => ObservatoryBootSkeleton(mode: mode),
        error: (err, _) => _DatabaseErrorScreen(error: err),
        data: (state) => state.onboardingDone
            ? const AppShell()
            : const OnboardingScreen(),
      ),
    );
  }
}

class _DatabaseErrorScreen extends StatelessWidget {
  const _DatabaseErrorScreen({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: c.canvas,
      body: Center(
        child: ObservatoryDialogFrame(
          title: 'Unable to open local database',
          subtitle: 'Your saved data has not been cleared.',
          icon: Icons.error_outline_rounded,
          iconColor: c.critical,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Close QuizRadar and check that your device has free storage and permission to access app data, then open the app again.',
                style: tt.bodyMedium?.copyWith(color: c.inkSecondary),
              ),
              const SizedBox(height: ObservatorySpace.md),
              Container(
                padding: const EdgeInsets.all(ObservatorySpace.md),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: ObservatoryRadius.chip,
                  border: Border.all(color: c.hairline),
                ),
                child: SelectableText(
                  '$error',
                  style: ObservatoryType.mono(
                    context,
                    size: 11.5,
                    color: c.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
