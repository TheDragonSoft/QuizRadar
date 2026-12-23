import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_controller.dart';
import '../../theme/celestial_sky.dart';
import '../../theme/tokens.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _urlCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _connecting = false;
  String? _error;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _connectMoodle() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await ref.read(appControllerProvider.notifier).connectMoodle(
            baseUrl: _urlCtrl.text,
            username: _userCtrl.text,
            password: _passCtrl.text,
          );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appControllerProvider).value ?? const AppState();
    final c = context.obs;

    return Scaffold(
      backgroundColor: c.canvas,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CelestialSky(
                  mode: appState.themeMode,
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ObservatoryEmblem(
                              mode: appState.themeMode,
                              size: 26,
                              onDarkSky: true,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'QuizRadar',
                                style: ObservatoryType.display(
                                  context,
                                  size: 28,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Connect your university Moodle to pull courses, deadlines, grades, attendance, and live updates straight to your device.',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: Colors.white.withValues(alpha: 0.84),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Sign in to Moodle',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Your password is exchanged directly with your university server for a local access token and is never saved.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _urlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Moodle URL',
                            hintText: 'https://e-learning.youruni.edu',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _userCtrl,
                          decoration: const InputDecoration(labelText: 'Username'),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _passCtrl,
                          obscureText: true,
                          onSubmitted: (_) => _connectMoodle(),
                          decoration: const InputDecoration(labelText: 'Password'),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(fontSize: 13, color: c.critical),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed: _connecting ? null : _connectMoodle,
                          child: Text(
                            _connecting ? 'Connecting & syncing…' : 'Connect Moodle',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _connecting
                              ? null
                              : () => ref
                                  .read(appControllerProvider.notifier)
                                  .completeOnboarding(),
                          child: const Text('Start blank without Moodle'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
