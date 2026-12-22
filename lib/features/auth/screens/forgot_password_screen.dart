import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../services/auth_controller.dart';
import '../widgets/auth_widgets.dart';

/// Unified account recovery screen:
/// 1. Standard Email & Password reset link (Firebase Auth).
/// 2. Official Gmail / Google Account recovery & 2-Step Verification guidance
///    ("Yes, it's me" number-matching prompt / OTP code) via Google's real flow.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  int _mode = 0; // 0 = Email Password, 1 = Gmail / 2-Step
  bool _sent = false;

  static final Uri _googleRecoveryUri =
      Uri.parse('https://accounts.google.com/signin/recovery');

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendReset() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final auth = context.read<AuthController>();
    final ok = await auth.sendPasswordReset(_emailController.text);
    if (ok && mounted) {
      setState(() => _sent = true);
    }
  }

  Future<void> _openGoogleRecovery() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final opened = await launchUrl(
        _googleRecoveryUri,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Could not open Google Account recovery.'),
          ),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Open accounts.google.com/signin/recovery in your browser.'),
        ),
      );
    }
  }

  Future<void> _signInWithGoogleNow() async {
    final auth = context.read<AuthController>();
    final ok = await auth.signInWithGoogle();
    if (ok && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();

    return AuthScaffold(
      showBackButton: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AuthHeader(
            title: 'Recover account',
            subtitle:
                'Reset your AARTAV email password or verify your Gmail account with Google 2-Step Verification.',
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: _mode,
              backgroundColor: context.glass.cardMuted,
              thumbColor: context.glass.cardSurface,
              onValueChanged: (value) {
                if (value == null) return;
                auth.clearError();
                setState(() {
                  _mode = value;
                  _sent = false;
                });
              },
              children: {
                0: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Email Password',
                    style: context.textStyles.labelMedium?.copyWith(
                      color: _mode == 0
                          ? context.colors.onSurface
                          : context.glass.textSecondary,
                    ),
                  ),
                ),
                1: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Gmail / 2-Step',
                    style: context.textStyles.labelMedium?.copyWith(
                      color: _mode == 1
                          ? context.colors.onSurface
                          : context.glass.textSecondary,
                    ),
                  ),
                ),
              },
            ),
          ),
          const SizedBox(height: 20),
          if (auth.errorMessage != null)
            InlineErrorBanner(
              message: auth.errorMessage!,
              onDismiss: auth.clearError,
            ),
          if (_mode == 1)
            _buildGmailRecovery(context, auth)
          else if (_sent)
            _buildResetSent(context, auth)
          else
            _buildEmailResetForm(context, auth),
        ],
      ),
    );
  }

  Widget _buildEmailResetForm(BuildContext context, AuthController auth) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthTextField(
            controller: _emailController,
            label: 'Registered email address',
            hint: 'student@example.com',
            prefixIcon: CupertinoIcons.mail,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _sendReset(),
            enabled: !auth.isBusy,
            validator: (value) {
              final v = value?.trim() ?? '';
              if (v.isEmpty) return 'Enter your email address.';
              if (!AppConstants.emailRegex.hasMatch(v)) {
                return 'Enter a valid email address.';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          Text(
            'If you created your account with Email & Password, we will email you a secure password reset link.',
            style: context.textStyles.bodySmall,
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            label: 'Send Reset Link',
            isLoading: auth.isBusy,
            onPressed: _sendReset,
          ),
        ],
      ),
    );
  }

  Widget _buildResetSent(BuildContext context, AuthController auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: context.glass.success.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              CupertinoIcons.checkmark_seal_fill,
              color: context.glass.success,
              size: 28,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Reset link sent',
          style: context.textStyles.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'We sent a password reset link to ${_emailController.text.trim()}.\n\n'
          'Please check your Inbox and Spam/Promotions folder, then follow the link to create a new password.',
          style: context.textStyles.bodyMedium,
        ),
        const SizedBox(height: 22),
        PrimaryButton(
          label: 'Back to Sign In',
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: auth.isBusy ? null : _sendReset,
          child: Text(
            'Resend reset email',
            style: TextStyle(
              color: context.colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGmailRecovery(BuildContext context, AuthController auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: context.glass.cardMuted,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.glass.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    CupertinoIcons.shield_lefthalf_fill,
                    size: 18,
                    color: context.colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Official Google Verification',
                    style: context.textStyles.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Gmail logins are verified securely by Google using:\n'
                '• 2-Step Verification code (OTP / Authenticator)\n'
                '• Google Prompt ("Yes, it\'s me" & number matching on your phone)\n'
                '• Official Google password recovery',
                style: context.textStyles.bodySmall?.copyWith(height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        GoogleSignInButton(
          label: 'Verify & Sign In with Google',
          isLoading: auth.isGoogleBusy,
          onPressed: auth.isBusy ? null : _signInWithGoogleNow,
        ),
        const SizedBox(height: 12),
        PrimaryButton(
          label: 'Open Google Account Recovery',
          icon: CupertinoIcons.arrow_up_right_square,
          onPressed: _openGoogleRecovery,
        ),
      ],
    );
  }
}
