import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sync/sync_service.dart';
import '../styles/app_styles.dart';
import 'auth_gate.dart';
import 'providers.dart';

class DonifyApp extends ConsumerStatefulWidget {
  const DonifyApp({super.key});

  @override
  ConsumerState<DonifyApp> createState() => _DonifyAppState();
}

class _DonifyAppState extends ConsumerState<DonifyApp>
    with WidgetsBindingObserver {
  Timer? _automationTimer;
  SyncService? _sync;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runAutomation();
      _startSync();
    });
  }

  @override
  void dispose() {
    _automationTimer?.cancel();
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
    return MaterialApp(
      title: 'Donify',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.bg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.formBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.formBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(
              color: AppColors.primary,
              width: 1.5,
            ),
          ),
        ),
      ),
      home: const AuthGate(),
    );
  }
}
