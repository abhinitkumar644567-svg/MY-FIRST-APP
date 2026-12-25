import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../services/local_prefs_service.dart';
import '../services/auth_controller.dart';
import '../widgets/auth_widgets.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _prefs = const LocalPrefsService();

  bool _rememberLogin = true;
  bool _hasPrefilledEmail = false;

  @override
  void initState() {
    super.initState();
    _restorePreferences();
  }

  Future<void> _restorePreferences() async {
    final remember = await _prefs.getRememberLogin();
    final email = await _prefs.getRememberedEmail();
    if (!mounted) return;
    setState(() {
      _rememberLogin = remember;
      if (remember && email.isNotEmpty && _emailController.text.isEmpty) {
        _emailController.text = email;
        _hasPrefilledEmail = true;
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final auth = context.read<AuthController>();
    await auth.signInWithEmail(
      email: _emailController.text,
      password: _passwordController.text,
      rememberLogin: _rememberLogin,
    );
  }

  Future<void> _signInWithGoogle() async {
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthController>();
    await auth.signInWithGoogle(loginHint: _emailController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();

    return AuthScaffold(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AuthHeader(
              title: 'Welcome back',
              subtitle:
                  'Sign in to continue your lessons, online tests, and saved notes.',
            ),
            const SizedBox(height: 24),
            if (auth.errorMessage != null)
              InlineErrorBanner(
                message: auth.errorMessage!,
                onDismiss: auth.clearError,
              ),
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
            if (_hasPrefilledEmail && _rememberLogin) ...[
              const SizedBox(height: 5),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  'Last-used email prefilled for quick sign-in.',
                  style: context.textStyles.labelSmall?.copyWith(
                    color: context.glass.textSecondary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            AuthTextField(
              controller: _passwordController,
              label: 'Password',
              hint: 'Enter your password',
              prefixIcon: CupertinoIcons.lock,
              isPassword: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              enabled: !auth.anyBusy,
              onFieldSubmitted: (_) => _submit(),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Enter your password.';
                }
                if (value.length < 6) {
                  return 'Password must be at least 6 characters.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: auth.anyBusy
                      ? null
                      : () => setState(() => _rememberLogin = !_rememberLogin),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          color: _rememberLogin
                              ? context.colors.primary
                              : Colors.transparent,
                          border: Border.all(
                            color: _rememberLogin
                                ? context.colors.primary
                                : context.glass.textTertiary,
                            width: 1.4,
                          ),
                        ),
                        child: _rememberLogin
                            ? const Icon(
                                CupertinoIcons.check_mark,
                                size: 12,
                                color: Colors.white,
                              )
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Remember login',
                        style: context.textStyles.bodySmall?.copyWith(
                          color: context.colors.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: auth.anyBusy
                      ? null
                      : () {
                          auth.clearError();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ForgotPasswordScreen(
                                initialEmail: _emailController.text.trim(),
                              ),
                            ),
                          );
                        },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'Forgot password?',
                    style: context.textStyles.bodySmall?.copyWith(
                      color: context.colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            PrimaryButton(
              label: 'Sign In',
              isLoading: auth.isBusy,
              onPressed: auth.isGoogleBusy ? null : _submit,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'or',
                    style: context.textStyles.bodySmall,
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 16),
            GoogleSignInButton(
              isLoading: auth.isGoogleBusy,
              onPressed: auth.isBusy ? null : _signInWithGoogle,
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'New to AARTAV? ',
                  style: context.textStyles.bodyMedium,
                ),
                GestureDetector(
                  onTap: auth.anyBusy
                      ? null
                      : () {
                          auth.clearError();
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const RegisterScreen(),
                            ),
                          );
                        },
                  child: Text(
                    'Create account',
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
