import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../services/auth_controller.dart';
import '../widgets/auth_widgets.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  bool _sent = false;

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

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();

    return AuthScaffold(
      showBackButton: true,
      child: _sent
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 56,
                    height: 56,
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
                const SizedBox(height: 20),
                Text(
                  'Check your inbox',
                  style: context.textStyles.displayMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'We sent a password reset link to ${_emailController.text.trim()}. Follow the link to set a new password.',
                  style: context.textStyles.bodyMedium,
                ),
                const SizedBox(height: 26),
                PrimaryButton(
                  label: 'Back to Sign In',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            )
          : Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AuthHeader(
                    title: 'Reset password',
                    subtitle:
                        'Enter your registered email address and we will send you a secure reset link.',
                  ),
                  const SizedBox(height: 22),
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
                  const SizedBox(height: 22),
                  PrimaryButton(
                    label: 'Send Reset Link',
                    isLoading: auth.isBusy,
                    onPressed: _sendReset,
                  ),
                ],
              ),
            ),
    );
  }
}
