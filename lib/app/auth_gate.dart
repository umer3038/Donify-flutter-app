import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/brand.dart';
import '../features/admin/admin_shell.dart';
import '../features/auth/login_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../styles/app_styles.dart';
import 'providers.dart';

/// Routes the signed-in user to the donor/NGO dashboard or the admin panel.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return user.when(
      loading: () => const _LoadingSplash(),
      error: (error, _) => _StartupError(message: error.toString()),
      data: (account) {
        if (account == null) {
          return const LoginScreen(key: ValueKey('login'));
        }
        if (account.isAdmin) {
          return AdminShell(key: const ValueKey('admin'), user: account);
        }
        return DashboardScreen(key: const ValueKey('dashboard'), user: account);
      },
    );
  }
}

class _LoadingSplash extends StatelessWidget {
  const _LoadingSplash();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      key: const ValueKey('loading'),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DonifyMark(size: 64),
            const SizedBox(height: 20),
            SizedBox(
              width: 140,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: palette.primarySoft,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Opening your workspace…',
              style: TextStyle(color: palette.textLight, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      key: const ValueKey('error'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 42, color: palette.danger),
              const SizedBox(height: 12),
              const Text(
                'Donify could not start',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.textLight),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
