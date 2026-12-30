import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_track.dart';
import '../../../models/user_profile.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _schoolController;
  late final TextEditingController _cityController;
  late final TextEditingController _goalController;
  late StudyTrack _selectedTrack;
  late String _board;
  late String _section;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.fullName);
    _phoneController = TextEditingController(text: widget.profile.phone ?? '');
    _schoolController =
        TextEditingController(text: widget.profile.school ?? '');
    _cityController = TextEditingController(text: widget.profile.city ?? '');
    _goalController = TextEditingController(text: widget.profile.goal ?? '');
    _selectedTrack = widget.profile.studyTrack;
    _board = AppConstants.boardOptions.contains(widget.profile.board)
        ? widget.profile.board!
        : AppConstants.boardOptions[0];
    _section = AppConstants.sectionOptions.contains(widget.profile.section)
        ? widget.profile.section!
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

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final firestore = context.read<FirestoreService>();
    final authService = context.read<AuthService>();
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.readL10n;
    setState(() => _saving = true);
    try {
      await authService.updateDisplayName(_nameController.text);
      await firestore.updateUserProfile(
        uid: widget.profile.uid,
        fullName: _nameController.text,
        phone: _normalizePhone(_phoneController.text),
        grade: _selectedTrack.selectedClassValue,
        track: _selectedTrack.key,
        selectedClass: _selectedTrack.selectedClassValue,
        trackKey: _selectedTrack.key,
        board: _board,
        section: _section,
        school: _schoolController.text,
        city: _cityController.text,
        goal: _goalController.text,
        profileCompleted: true,
      );
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              l10n.t('edit.savedMsg', 'Profile & directory synced.'),
            ),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              l10n.t('edit.saveError', 'Could not update profile.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isHindi = l10n.isHindi;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(CupertinoIcons.chevron_back),
                    ),
                    Text(
                      l10n.t('edit.title', 'Edit Profile'),
                      style: context.textStyles.headlineMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                GlassSurface(
                  borderRadius: 26,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AuthTextField(
                        controller: _nameController,
                        label: l10n.t('edit.fullName', 'Full name *'),
                        prefixIcon: CupertinoIcons.person,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) {
                          if ((v?.trim().length ?? 0) < 2) {
                            return l10n.t(
                              'edit.fullNameError',
                              'Enter your full name.',
                            );
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      AuthTextField(
                        controller: _phoneController,
                        label: l10n.t('edit.phone', 'Phone number * (private)'),
                        hint: '+91 98765 43210',
                        prefixIcon: CupertinoIcons.phone,
                        keyboardType: TextInputType.phone,
                        validator: (v) {
                          final clean = _normalizePhone(v ?? '');
                          if (!AppConstants.phoneDigitsRegex.hasMatch(clean)) {
                            return l10n.t(
                              'edit.phoneError',
                              'Enter a valid 10–15 digit phone number.',
                            );
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<StudyTrack>(
                        key: const ValueKey('edit_track_dropdown'),
                        initialValue: _selectedTrack,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: l10n.t(
                            'edit.trackLabel',
                            'Class / Exam Track *',
                          ),
                          prefixIcon: Icon(
                            _selectedTrack.icon,
                            size: 17,
                            color: _selectedTrack.accentColor,
                          ),
                        ),
                        items: StudyTrack.values
                            .map(
                              (t) => DropdownMenuItem<StudyTrack>(
                                value: t,
                                child: Text(
                                  t.label(isHindi: isHindi),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _selectedTrack = val);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _board,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: l10n.t('edit.board', 'Board *'),
                        ),
                        items: AppConstants.boardOptions
                            .map(
                              (b) => DropdownMenuItem(
                                value: b,
                                child: Text(
                                  b,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _board = val);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _section,
                        decoration: InputDecoration(
                          labelText: l10n.t('edit.stream', 'Stream / Section'),
                          prefixIcon: const Icon(CupertinoIcons.layers, size: 17),
                        ),
                        items: AppConstants.sectionOptions
                            .map(
                              (s) => DropdownMenuItem(value: s, child: Text(s)),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _section = val);
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: AuthTextField(
                              controller: _schoolController,
                              label: l10n.t('edit.school', 'School (optional)'),
                              textCapitalization: TextCapitalization.words,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: AuthTextField(
                              controller: _cityController,
                              label: l10n.t('edit.city', 'City (optional)'),
                              textCapitalization: TextCapitalization.words,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      AuthTextField(
                        controller: _goalController,
                        label: l10n.t('edit.goal', 'Study goal'),
                        hint: l10n.t(
                          'edit.goalHint',
                          'Optional motivational focus',
                        ),
                        prefixIcon: CupertinoIcons.flag,
                        maxLines: 2,
                        textInputAction: TextInputAction.done,
                      ),
                      const SizedBox(height: 20),
                      PrimaryButton(
                        label: l10n.t('edit.saveChanges', 'Save Changes'),
                        isLoading: _saving,
                        onPressed: _save,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
