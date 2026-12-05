import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_exception.dart';
import '../../core/enums.dart';
import '../../core/widgets/app_widgets.dart';
import '../../styles/app_styles.dart';
import 'auth_widgets.dart';

class RegistrationScreen extends ConsumerStatefulWidget {
  const RegistrationScreen({super.key});

  @override
  ConsumerState<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends ConsumerState<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _ngoNameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _recoveryAnswerCtrl = TextEditingController();
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmPasswordFocus = FocusNode();
  final _recoveryAnswerFocus = FocusNode();
  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  bool _isNgo = false;
  bool _loading = false;
  bool _googleLoading = false;
  ItemCategory _cause = ItemCategory.food;

  static const _recoveryQuestions = [
    'What city were you born in?',
    'What is the name of your first pet?',
    'What was the name of your first school?',
  ];
  String _recoveryQuestion = _recoveryQuestions.first;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _ngoNameCtrl.dispose();
    _addressCtrl.dispose();
    _recoveryAnswerCtrl.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmPasswordFocus.dispose();
    _recoveryAnswerFocus.dispose();
    super.dispose();
  }

  String? _required(String? value, String label) =>
      value == null || value.trim().isEmpty ? '$label is required' : null;

  String? _emailValidator(String? value) {
    final required = _required(value, 'Email address');
    if (required != null) return required;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value!.trim())) {
      return 'Enter a valid email address';
    }
    return null;
  }

  String? _passwordValidator(String? value) {
    if (value == null || value.isEmpty) return 'Password is required';
    if (value.length < 6) return 'Use at least 6 characters';
    return null;
  }

  String? _confirmationValidator(String? value) {
    if (value == null || value.isEmpty) return 'Please confirm your password';
    if (value != _passwordCtrl.text) return 'Passwords do not match';
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isNgo && _ngoNameCtrl.text.trim().isEmpty) {
      _showMessage('Enter the name of your NGO.');
      return;
    }

    setState(() => _loading = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .register(
            name: _nameCtrl.text,
            email: _emailCtrl.text,
            password: _passwordCtrl.text,
            isNgo: _isNgo,
            ngoName: _isNgo ? _ngoNameCtrl.text : null,
            causeCategory: _cause,
            address: _addressCtrl.text.trim().isEmpty
                ? null
                : _addressCtrl.text.trim(),
            recoveryQuestion: _recoveryQuestion,
            recoveryAnswer: _recoveryAnswerCtrl.text,
          );
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isNgo
                ? 'Application submitted. An administrator will verify your '
                      'organisation before requests go live.'
                : 'Welcome to Donify, ${_nameCtrl.text.trim()}!',
          ),
        ),
      );
    } on AppException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (error) {
      if (mounted) _showMessage('Registration failed: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _googleSignUp() async {
    setState(() => _googleLoading = true);
    try {
      await ref.read(authRepositoryProvider).loginWithGoogle();
    } on AppException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (error) {
      if (mounted) _showMessage('Google sign-up failed: $error');
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final googleAvailable =
        !_isNgo && ref.watch(firebaseAuthServiceProvider).supportsGoogleSignIn;

    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 40),
                children: [
                  const Reveal(
                    index: 0,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Join Donify',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Create an account and turn everyday generosity into real impact.',
                          style: TextStyle(fontSize: 13.5, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  const FieldLabel(text: 'I want to'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: RoleChoice(
                          label: 'Donate',
                          icon: Icons.volunteer_activism_outlined,
                          selected: !_isNgo,
                          onTap: () => setState(() => _isNgo = false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: RoleChoice(
                          label: 'Register an NGO',
                          icon: Icons.business_outlined,
                          selected: _isNgo,
                          onTap: () => setState(() => _isNgo = true),
                        ),
                      ),
                    ],
                  ),
                  if (googleAvailable) ...[
                    const SizedBox(height: 18),
                    SizedBox(
                      height: 52,
                      child: OutlinedButton(
                        onPressed: _loading || _googleLoading
                            ? null
                            : _googleSignUp,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: palette.surface,
                          foregroundColor: palette.textDark,
                        ),
                        child: _googleLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  GoogleGlyph(),
                                  SizedBox(width: 10),
                                  Text('Sign up with Google'),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'or use your email',
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.textLight,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  const _FormSectionTitle(
                    title: 'Your details',
                    icon: Icons.person_outline,
                  ),
                  const SizedBox(height: 14),
                  const FieldLabel(text: 'Full name'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _nameCtrl,
                    focusNode: _nameFocus,
                    textInputAction: TextInputAction.next,
                    validator: (value) => _required(value, 'Full name'),
                    onFieldSubmitted: (_) =>
                        FocusScope.of(context).requestFocus(_emailFocus),
                    decoration: const InputDecoration(
                      hintText: 'Enter your full name',
                      prefixIcon: Icon(Icons.person_outline, size: 20),
                    ),
                  ),
                  if (_isNgo) ...[
                    const SizedBox(height: 16),
                    const FieldLabel(text: 'NGO name'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _ngoNameCtrl,
                      textInputAction: TextInputAction.next,
                      validator: (value) => _isNgo
                          ? _required(value, 'NGO name')
                          : null,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Hope NGO',
                        prefixIcon: Icon(Icons.business_outlined, size: 20),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const FieldLabel(text: 'Primary cause'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<ItemCategory>(
                      initialValue: _cause,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.category_outlined, size: 20),
                      ),
                      items: [
                        for (final category in ItemCategory.values)
                          DropdownMenuItem(
                            value: category,
                            child: Text(category.label),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _cause = value);
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  const FieldLabel(text: 'Email address'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _emailCtrl,
                    focusNode: _emailFocus,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    validator: _emailValidator,
                    onFieldSubmitted: (_) =>
                        FocusScope.of(context).requestFocus(_passwordFocus),
                    decoration: const InputDecoration(
                      hintText: 'you@example.com',
                      prefixIcon: Icon(Icons.mail_outline, size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FieldLabel(text: 'Address'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _addressCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      hintText: 'Pickup or office address',
                      prefixIcon: Icon(Icons.location_on_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const _FormSectionTitle(
                    title: 'Security',
                    icon: Icons.shield_outlined,
                  ),
                  const SizedBox(height: 14),
                  const FieldLabel(text: 'Password'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _passwordCtrl,
                    focusNode: _passwordFocus,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.next,
                    validator: _passwordValidator,
                    onFieldSubmitted: (_) => FocusScope.of(
                      context,
                    ).requestFocus(_confirmPasswordFocus),
                    decoration: InputDecoration(
                      hintText: 'At least 6 characters',
                      prefixIcon: const Icon(Icons.lock_outline, size: 20),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 20,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FieldLabel(text: 'Confirm password'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _confirmPasswordCtrl,
                    focusNode: _confirmPasswordFocus,
                    obscureText: _obscureConfirmation,
                    textInputAction: TextInputAction.next,
                    validator: _confirmationValidator,
                    onFieldSubmitted: (_) => FocusScope.of(
                      context,
                    ).requestFocus(_recoveryAnswerFocus),
                    decoration: InputDecoration(
                      hintText: 'Repeat your password',
                      prefixIcon: const Icon(
                        Icons.lock_reset_outlined,
                        size: 20,
                      ),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureConfirmation
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 20,
                        ),
                        onPressed: () => setState(
                          () => _obscureConfirmation = !_obscureConfirmation,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const FieldLabel(text: 'Security question'),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _recoveryQuestion,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.help_outline, size: 20),
                    ),
                    items: [
                      for (final question in _recoveryQuestions)
                        DropdownMenuItem(
                          value: question,
                          child: Text(question),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _recoveryQuestion = value);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  const FieldLabel(text: 'Security answer'),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _recoveryAnswerCtrl,
                    focusNode: _recoveryAnswerFocus,
                    textInputAction: TextInputAction.done,
                    validator: (value) =>
                        value == null || value.trim().isEmpty
                        ? 'A recovery answer is required'
                        : null,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: const InputDecoration(
                      hintText: 'Used if you forget your password',
                      prefixIcon: Icon(Icons.key_outlined, size: 20),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _loading || _googleLoading ? null : _submit,
                      child: _loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _isNgo
                                  ? 'Submit NGO application'
                                  : 'Create account',
                            ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'By continuing, you agree to Donify’s community guidelines and terms.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.textLight,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _FormSectionTitle extends StatelessWidget {
  const _FormSectionTitle({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        Icon(icon, size: 18, color: palette.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: palette.textDark,
          ),
        ),
      ],
    );
  }
}
