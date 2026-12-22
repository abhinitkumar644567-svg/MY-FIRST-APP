import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/user_profile.dart';
import '../services/auth_controller.dart';
import '../widgets/auth_widgets.dart';

/// Shown automatically after authentication when a student's profile is incomplete.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({
    super.key,
    required this.uid,
    this.initialProfile,
    this.fallbackName = '',
    this.email = '',
  });

  final String uid;
  final UserProfile? initialProfile;
  final String fallbackName;
  final String email;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _goalController;

  late String _selectedGrade;
  late String _selectedBoard;

  @override
  void initState() {
    super.initState();
    final initialName = widget.initialProfile?.fullName.trim().isNotEmpty == true
        ? widget.initialProfile!.fullName
        : widget.fallbackName;
    _nameController = TextEditingController(text: initialName);
    _goalController = TextEditingController(
      text: widget.initialProfile?.goal ?? '',
    );
    _selectedGrade =
        widget.initialProfile?.grade ?? AppConstants.gradeOptions[3];
    _selectedBoard = widget.initialProfile?.board ?? AppConstants.boardOptions[0];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _goalController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final auth = context.read<AuthController>();
    await auth.completeProfileSetup(
      uid: widget.uid,
      fullName: _nameController.text,
      grade: _selectedGrade,
      board: _selectedBoard,
      goal: _goalController.text,
    );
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
              title: 'Personalize your hub',
              subtitle:
                  'Tell us a bit about your academic track so Mebai can tailor your experience.',
            ),
            const SizedBox(height: 20),
            if (auth.errorMessage != null)
              InlineErrorBanner(
                message: auth.errorMessage!,
                onDismiss: auth.clearError,
              ),
            AuthTextField(
              controller: _nameController,
              label: 'Student name',
              hint: 'Enter your full name',
              prefixIcon: CupertinoIcons.person,
              textCapitalization: TextCapitalization.words,
              validator: (v) {
                if ((v?.trim().length ?? 0) < 2) {
                  return 'Please enter your full name.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'Current class / track',
                style: context.textStyles.labelMedium?.copyWith(
                  color: context.glass.textSecondary,
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: AppConstants.gradeOptions.map((grade) {
                final selected = grade == _selectedGrade;
                return ChoiceChip(
                  label: Text(grade),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _selectedGrade = grade),
                  selectedColor: context.colors.primary,
                  backgroundColor: context.glass.cardMuted,
                  labelStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? Colors.white
                        : context.colors.onSurface,
                  ),
                  side: BorderSide(
                    color: selected
                        ? context.colors.primary
                        : context.glass.cardBorder,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'Board',
                style: context.textStyles.labelMedium?.copyWith(
                  color: context.glass.textSecondary,
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: AppConstants.boardOptions.map((board) {
                final selected = board == _selectedBoard;
                return ChoiceChip(
                  label: Text(board),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _selectedBoard = board),
                  selectedColor: context.colors.primary.withValues(alpha: 0.14),
                  backgroundColor: context.glass.cardMuted,
                  labelStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? context.colors.primary
                        : context.colors.onSurface,
                  ),
                  side: BorderSide(
                    color: selected
                        ? context.colors.primary.withValues(alpha: 0.45)
                        : context.glass.cardBorder,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            AuthTextField(
              controller: _goalController,
              label: 'Study focus (optional)',
              hint: 'e.g., Board exams above 95% or daily revision',
              prefixIcon: CupertinoIcons.flag,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Continue to Mebai',
              isLoading: auth.isBusy,
              onPressed: auth.isBusy ? null : _submit,
            ),
            const SizedBox(height: 14),
            Center(
              child: TextButton(
                onPressed: auth.isBusy ? null : auth.signOut,
                child: Text(
                  'Sign out (${widget.email})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textStyles.bodySmall?.copyWith(
                    color: context.glass.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
