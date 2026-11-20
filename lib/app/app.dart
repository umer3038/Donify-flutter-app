import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _automationTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _runAutomation(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _runAutomation());
  }

  @override
  void dispose() {
    _automationTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _runAutomation();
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
