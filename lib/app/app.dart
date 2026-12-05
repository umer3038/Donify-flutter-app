import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sync/sync_service.dart';
import '../styles/app_styles.dart';
import 'auth_gate.dart';
import 'providers.dart';
import 'splash_screen.dart';
import 'theme_controller.dart';

class DonifyApp extends ConsumerStatefulWidget {
  const DonifyApp({super.key});

  @override
  ConsumerState<DonifyApp> createState() => _DonifyAppState();
}

class _DonifyAppState extends ConsumerState<DonifyApp>
    with WidgetsBindingObserver {
  Timer? _automationTimer;
  Timer? _splashTimer;
  SyncService? _sync;
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    // Resolve once: `ref` cannot be used from `dispose()`.
    _sync = ref.read(syncServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    _automationTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _runAutomation(),
    );
    // Keep the branded splash on screen for a calm, consistent 2.5 seconds.
    _splashTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _showSplash = false);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runAutomation();
      _startSync();
    });
  }

  @override
  void dispose() {
    _automationTimer?.cancel();
    _splashTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sync?.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _runAutomation();
      _startSync();
    }
  }

  Future<void> _startSync() async {
    if (!mounted) return;
    try {
      final sync = ref.read(syncServiceProvider);
      await sync.start();
      await sync.flush();
    } catch (_) {
      // Sync is best-effort; the outbox keeps every change for a later retry.
    }
  }

  Future<void> _runAutomation() async {
    try {
      await ref.read(automationEngineProvider).runDue();
    } catch (_) {
      // Automation must never take the app down; failures are retried on the
      // next tick, launch, or resume.
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeModeProvider).value ?? ThemeMode.system;
    return MaterialApp(
      title: 'Donify',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      themeAnimationDuration: const Duration(milliseconds: 320),
      themeAnimationCurve: Curves.easeOutCubic,
      home: _showSplash ? const SplashScreen() : const AuthGate(),
    );
  }
}
