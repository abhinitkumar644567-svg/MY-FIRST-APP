import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_track.dart';
import '../../../models/user_profile.dart';
import '../services/auth_controller.dart';
import '../widgets/auth_widgets.dart';

/// Mandatory onboarding screen displayed by AuthGate when an authenticated
/// student (e.g., Google Sign-In) is missing name, phone number, or class/track.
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
  late final TextEditingController _phoneController;
  late final TextEditingController _schoolController;
  late final TextEditingController _cityController;
  late final TextEditingController _goalController;

  late StudyTrack _selectedTrack;
  late String _selectedBoard;
  late String _selectedSection;

  @override
  void initState() {
    super.initState();
    final initialName = widget.initialProfile?.fullName.trim().isNotEmpty == true
        ? widget.initialProfile!.fullName
        : widget.fallbackName;
    _nameController = TextEditingController(text: initialName);
    _phoneController = TextEditingController(
      text: widget.initialProfile?.phone ?? '',
    );
    _schoolController = TextEditingController(
      text: widget.initialProfile?.school ?? '',
    );
    _cityController = TextEditingController(
      text: widget.initialProfile?.city ?? '',
    );
    _goalController = TextEditingController(
      text: widget.initialProfile?.goal ?? '',
    );
    _selectedTrack = widget.initialProfile?.studyTrack ?? StudyTrack.class12;
    _selectedBoard = AppConstants.boardOptions.contains(
      widget.initialProfile?.board,
    )
        ? widget.initialProfile!.board!
        : AppConstants.boardOptions[0];
    _selectedSection = AppConstants.sectionOptions.contains(
      widget.initialProfile?.section,
    )
        ? widget.initialProfile!.section!
        : AppConstants.sectionOptions[0];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _schoolController.dispose();
    _cityController.dispose();
    _goalController.dispose();
    super.dispose();
  }

  String _normalizePhone(String input) =>
      input.replaceAll(RegExp(r'[\s\-()]'), '').trim();

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final auth = context.read<AuthController>();
    await auth.completeProfileSetup(
      uid: widget.uid,
      fullName: _nameController.text,
      phone: _normalizePhone(_phoneController.text),
      grade: _selectedTrack.selectedClassValue,
      track: _selectedTrack.key,
      selectedClass: _selectedTrack.selectedClassValue,
      trackKey: _selectedTrack.key,
      board: _selectedBoard,
      section: _selectedSection,
      school: _schoolController.text,
      city: _cityController.text,
      goal: _goalController.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final l10n = context.l10n;
    final isHindi = l10n.isHindi;

    return AuthScaffold(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthHeader(
              title: l10n.t('profile.completeAction', 'Complete your profile'),
              subtitle: l10n.t(
                'track.setupSubtitle',
                'Select your class or exam track to personalize your Study hub.',
              ),
            ),
            const SizedBox(height: 18),
            if (auth.errorMessage != null)
              InlineErrorBanner(
                message: auth.errorMessage!,
                onDismiss: auth.clearError,
              ),
            AuthTextField(
              controller: _nameController,
              label: l10n.t('edit.fullName', 'Student name *'),
              hint: l10n.t('edit.fullNameHint', 'Enter your full name'),
              prefixIcon: CupertinoIcons.person,
              textCapitalization: TextCapitalization.words,
              validator: (v) {
                if ((v?.trim().length ?? 0) < 2) {
                  return l10n.t(
                    'edit.fullNameError',
                    'Please enter your full name.',
                  );
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            AuthTextField(
              controller: _phoneController,
              label: l10n.t('edit.phone', 'Phone number * (kept private)'),
              hint: '+91 98765 43210',
              prefixIcon: CupertinoIcons.phone,
              keyboardType: TextInputType.phone,
              validator: (value) {
                final clean = _normalizePhone(value ?? '');
                if (clean.isEmpty) {
                  return l10n.t(
                    'edit.phoneError',
                    'Enter your phone number.',
                  );
                }
                if (!AppConstants.phoneDigitsRegex.hasMatch(clean)) {
                  return l10n.t(
                    'edit.phoneError',
                    'Enter a valid 10–15 digit phone number.',
                  );
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 7),
              child: Text(
                l10n.t('edit.trackLabel', 'Class / Exam Track *'),
                style: context.textStyles.labelMedium?.copyWith(
                  color: context.glass.textSecondary,
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: StudyTrack.values.map((track) {
                final selected = track == _selectedTrack;
                return ChoiceChip(
                  key: ValueKey('setup_track_${track.key}'),
                  label: Text(track.label(isHindi: isHindi)),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _selectedTrack = track),
                  selectedColor: context.colors.primary,
                  backgroundColor: context.glass.cardMuted,
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : context.colors.onSurface,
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
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedBoard,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Board *'),
                    items: AppConstants.boardOptions
                        .map(
                          (b) => DropdownMenuItem(
                            value: b,
                            child: Text(b, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedBoard = val);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedSection,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Stream'),
                    items: AppConstants.sectionOptions
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(s, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedSection = val);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AuthTextField(
                    controller: _schoolController,
                    label: 'School (optional)',
                    hint: 'School name',
                    textCapitalization: TextCapitalization.words,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AuthTextField(
                    controller: _cityController,
                    label: 'City (optional)',
                    hint: 'City',
                    textCapitalization: TextCapitalization.words,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AuthTextField(
              controller: _goalController,
              label: 'Study goal (optional)',
              hint: 'e.g., Board exams above 95%',
              prefixIcon: CupertinoIcons.flag,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 22),
            PrimaryButton(
              label: 'Continue to AARTAV',
              isLoading: auth.isBusy,
              onPressed: auth.isBusy ? null : _submit,
            ),
            const SizedBox(height: 12),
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
