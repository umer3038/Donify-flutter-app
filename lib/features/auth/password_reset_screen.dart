import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_exception.dart';
import '../../styles/app_styles.dart';
import 'auth_widgets.dart';

/// Recover a local account through the security question set at registration.
class PasswordResetScreen extends ConsumerStatefulWidget {
  const PasswordResetScreen({super.key});

  @override
  ConsumerState<PasswordResetScreen> createState() =>
      _PasswordResetScreenState();
}

class _PasswordResetScreenState extends ConsumerState<PasswordResetScreen> {
  final _emailCtrl = TextEditingController();
  final _answerCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  String? _question;
  String? _email;
  String? _error;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _answerCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _findQuestion() async {
    final email = _emailCtrl.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final question = await ref
          .read(authRepositoryProvider)
          .recoveryQuestionFor(email);
      if (!mounted) return;
      if (question == null) {
        setState(() {
          _question = null;
          _error =
              'No recovery question is available for this email. Ask an '
              'administrator to reset the password.';
        });
      } else {
        setState(() {
          _question = question;
          _email = email;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Lookup failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_email == null) return;
    if (_newCtrl.text.length < 6) {
      setState(() => _error = 'Use a password with at least 6 characters.');
      return;
    }
    if (_newCtrl.text != _confirmCtrl.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    if (_answerCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Enter your recovery answer.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .resetPassword(
            email: _email!,
            recoveryAnswer: _answerCtrl.text,
            newPassword: _newCtrl.text,
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Password reset. Sign in with your new password.'),
        ),
      );
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Reset failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Reset password',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          children: [
            const DonifyLogo(),
            const SizedBox(height: 20),
            const Text(
              'Recover your account',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Enter the email you registered with. If a security question was '
              'set, you can choose a new password right away.',
              style: TextStyle(color: context.palette.textLight, height: 1.4),
            ),
            const SizedBox(height: 8),
            Text(
              'The new password works on this device. On another device, use '
              'the same security question to set it there too.',
              style: TextStyle(
                fontSize: 11,
                color: context.palette.textLight,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 22),
            const FieldLabel(text: 'Email address'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              enabled: _question == null,
              decoration: const InputDecoration(
                hintText: 'you@example.com',
                prefixIcon: Icon(Icons.mail_outline),
              ),
              onFieldSubmitted: (_) => _findQuestion(),
            ),
            if (_question == null) ...[
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: _busy ? null : _findQuestion,
                  child: _busy
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.scheme.onPrimary,
                          ),
                        )
                      : const Text('Find my security question'),
                ),
              ),
            ],
            if (_question != null) ...[
              const SizedBox(height: 20),
              Container(
                padding: EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.palette.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _question!,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 16),
              const FieldLabel(text: 'Your answer'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _answerCtrl,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: 'Security answer',
                  prefixIcon: Icon(Icons.help_outline),
                ),
              ),
              const SizedBox(height: 16),
              const FieldLabel(text: 'New password'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _newCtrl,
                obscureText: _obscure,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  hintText: 'At least 6 characters',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const FieldLabel(text: 'Confirm new password'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _confirmCtrl,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _reset(),
                decoration: const InputDecoration(
                  hintText: 'Repeat the new password',
                  prefixIcon: Icon(Icons.lock_reset_outlined),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: _busy ? null : _reset,
                  child: _busy
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.scheme.onPrimary,
                          ),
                        )
                      : const Text('Reset password'),
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _question = null;
                        _email = null;
                        _answerCtrl.clear();
                        _newCtrl.clear();
                        _confirmCtrl.clear();
                        _error = null;
                      }),
                child: const Text('Use a different email'),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
