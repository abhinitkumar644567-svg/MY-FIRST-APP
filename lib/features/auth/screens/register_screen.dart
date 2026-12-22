import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../services/auth_controller.dart';
import '../widgets/auth_widgets.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _acceptedTerms = false;
  bool _showTermsError = false;
  String _passwordSnapshot = '';

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(() {
      if (_passwordSnapshot != _passwordController.text && mounted) {
        setState(() => _passwordSnapshot = _passwordController.text);
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!_acceptedTerms) {
      setState(() => _showTermsError = true);
      return;
    }
    if (!formValid) return;

    final auth = context.read<AuthController>();
    final ok = await auth.registerWithEmail(
      fullName: _nameController.text,
      email: _emailController.text,
      password: _passwordController.text,
    );
    if (ok && mounted) {
      // Pop back so AuthGate seamlessly transitions to Profile Setup / Home.
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();

    return AuthScaffold(
      showBackButton: true,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AuthHeader(
              title: 'Create account',
              subtitle:
                  'Join Mebai to track subjects, take online tests, and organize study notes.',
            ),
            const SizedBox(height: 22),
            if (auth.errorMessage != null)
              InlineErrorBanner(
                message: auth.errorMessage!,
                onDismiss: auth.clearError,
              ),
            AuthTextField(
              controller: _nameController,
              label: 'Full name',
              hint: 'Aarav Sharma',
              prefixIcon: CupertinoIcons.person,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              enabled: !auth.anyBusy,
              validator: (value) {
                final v = value?.trim() ?? '';
                if (v.length < 2) return 'Enter your full name.';
                return null;
              },
            ),
            const SizedBox(height: 14),
            AuthTextField(
              controller: _emailController,
              label: 'Email address',
              hint: 'student@ntps.edu',
              prefixIcon: CupertinoIcons.mail,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              enabled: !auth.anyBusy,
              validator: (value) {
                final v = value?.trim() ?? '';
                if (v.isEmpty) return 'Enter your email address.';
                if (!AppConstants.emailRegex.hasMatch(v)) {
                  return 'Enter a valid email address.';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            AuthTextField(
              controller: _passwordController,
              label: 'Password',
              hint: 'Minimum 8 characters',
              prefixIcon: CupertinoIcons.lock,
              isPassword: true,
              autofillHints: const [AutofillHints.newPassword],
              enabled: !auth.anyBusy,
              validator: (value) {
                final v = value ?? '';
                if (v.length < 8) {
                  return 'Use at least 8 characters.';
                }
                if (!RegExp(r'[A-Za-z]').hasMatch(v) ||
                    !RegExp(r'\d').hasMatch(v)) {
                  return 'Include both letters and numbers.';
                }
                return null;
              },
            ),
            PasswordStrengthIndicator(password: _passwordSnapshot),
            const SizedBox(height: 14),
            AuthTextField(
              controller: _confirmController,
              label: 'Confirm password',
              hint: 'Re-enter your password',
              prefixIcon: CupertinoIcons.lock_shield,
              isPassword: true,
              textInputAction: TextInputAction.done,
              enabled: !auth.anyBusy,
              onFieldSubmitted: (_) => _submit(),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please confirm your password.';
                }
                if (value != _passwordController.text) {
                  return 'Passwords do not match.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: auth.anyBusy
                  ? null
                  : () {
                      setState(() {
                        _acceptedTerms = !_acceptedTerms;
                        if (_acceptedTerms) _showTermsError = false;
                      });
                    },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: _acceptedTerms
                          ? context.colors.primary
                          : Colors.transparent,
                      border: Border.all(
                        color: _showTermsError
                            ? context.colors.error
                            : _acceptedTerms
                                ? context.colors.primary
                                : context.glass.textTertiary,
                        width: 1.4,
                      ),
                    ),
                    child: _acceptedTerms
                        ? const Icon(
                            CupertinoIcons.check_mark,
                            size: 12,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'I agree to the Mebai Student Terms of Use and Privacy Policy.',
                      style: context.textStyles.bodySmall?.copyWith(
                        color: _showTermsError
                            ? context.colors.error
                            : context.glass.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            PrimaryButton(
              label: 'Create Account',
              isLoading: auth.isBusy,
              onPressed: auth.anyBusy ? null : _submit,
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Already registered? ',
                  style: context.textStyles.bodyMedium,
                ),
                GestureDetector(
                  onTap: auth.anyBusy
                      ? null
                      : () {
                          auth.clearError();
                          Navigator.of(context).pop();
                        },
                  child: Text(
                    'Sign in',
                    style: context.textStyles.bodyMedium?.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
