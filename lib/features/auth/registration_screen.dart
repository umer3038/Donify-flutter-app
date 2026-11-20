import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_exception.dart';
import '../../core/enums.dart';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Create account',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            children: [
              const Text(
                'Join Donify',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text(
                'Create an account and turn everyday generosity into real impact.',
                style: TextStyle(color: AppColors.textLight, height: 1.4),
              ),
              const SizedBox(height: 24),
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
              const SizedBox(height: 20),
              const FieldLabel(text: 'Full name'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _nameCtrl,
                focusNode: _nameFocus,
                textInputAction: TextInputAction.next,
                validator: (value) => _required(value, 'Full name'),
                onFieldSubmitted: (_) =>
                    FocusScope.of(context).requestFocus(_emailFocus),
                decoration: _registrationDecoration(
                  hint: 'Enter your full name',
                  icon: Icons.person_outline,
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
                  decoration: _registrationDecoration(
                    hint: 'e.g. Hope NGO',
                    icon: Icons.business_outlined,
                  ),
                ),
                const SizedBox(height: 16),
                const FieldLabel(text: 'Primary cause'),
                const SizedBox(height: 8),
                DropdownButtonFormField<ItemCategory>(
                  initialValue: _cause,
                  decoration: _registrationDecoration(
                    hint: 'Select a cause',
                    icon: Icons.category_outlined,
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
                decoration: _registrationDecoration(
                  hint: 'you@example.com',
                  icon: Icons.mail_outline,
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
                  prefixIcon: Icon(Icons.location_on_outlined),
                ),
              ),
              const SizedBox(height: 16),
              const FieldLabel(text: 'Password'),
              const SizedBox(height: 8),
              TextFormField(
                controller: _passwordCtrl,
                focusNode: _passwordFocus,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.next,
                validator: _passwordValidator,
                onFieldSubmitted: (_) =>
                    FocusScope.of(context).requestFocus(_confirmPasswordFocus),
                decoration: _registrationDecoration(
                  hint: 'At least 6 characters',
                  icon: Icons.lock_outline,
                  suffix: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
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
                decoration: _registrationDecoration(
                  hint: 'Repeat your password',
                  icon: Icons.lock_reset_outlined,
                  suffix: IconButton(
                    icon: Icon(
                      _obscureConfirmation
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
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
                decoration: _registrationDecoration(
                  hint: 'Choose a recovery question',
                  icon: Icons.help_outline,
                ),
                items: [
                  for (final question in _recoveryQuestions)
                    DropdownMenuItem(value: question, child: Text(question)),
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
                decoration: _registrationDecoration(
                  hint: 'Used if you forget your password',
                  icon: Icons.key_outlined,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 54,
                child: ElevatedButton(
                  onPressed: _loading ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _loading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : Text(
                          _isNgo
                              ? 'Submit NGO application'
                              : 'Create account',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'By continuing, you agree to Donify’s community guidelines and terms.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textLight, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _registrationDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: AppColors.textLight, size: 20),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white,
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
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
