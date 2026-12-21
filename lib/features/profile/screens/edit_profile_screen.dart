import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/auth_text_field.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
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
  late final TextEditingController _goalController;
  late String _grade;
  late String _board;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.fullName);
    _goalController = TextEditingController(text: widget.profile.goal ?? '');
    _grade = AppConstants.gradeOptions.contains(widget.profile.grade)
        ? widget.profile.grade!
        : AppConstants.gradeOptions[3];
    _board = AppConstants.boardOptions.contains(widget.profile.board)
        ? widget.profile.board!
        : AppConstants.boardOptions[0];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _goalController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final firestore = context.read<FirestoreService>();
    final authService = context.read<AuthService>();
    setState(() => _saving = true);
    try {
      await authService.updateDisplayName(_nameController.text);
      await firestore.updateUserProfile(
            uid: widget.profile.uid,
            fullName: _nameController.text,
            grade: _grade,
            board: _board,
            goal: _goalController.text,
            profileCompleted: true,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated.')),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update profile: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                      'Edit Profile',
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
                        label: 'Full name',
                        prefixIcon: CupertinoIcons.person,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) {
                          if ((v?.trim().length ?? 0) < 2) {
                            return 'Enter your full name.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _grade,
                        decoration: const InputDecoration(
                          labelText: 'Class / Track',
                          prefixIcon: Icon(CupertinoIcons.book, size: 18),
                        ),
                        items: AppConstants.gradeOptions
                            .map(
                              (g) => DropdownMenuItem(value: g, child: Text(g)),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _grade = val);
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _board,
                        decoration: const InputDecoration(
                          labelText: 'Academic Board',
                          prefixIcon:
                              Icon(CupertinoIcons.building_2_fill, size: 18),
                        ),
                        items: AppConstants.boardOptions
                            .map(
                              (b) => DropdownMenuItem(value: b, child: Text(b)),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _board = val);
                        },
                      ),
                      const SizedBox(height: 14),
                      AuthTextField(
                        controller: _goalController,
                        label: 'Study goal',
                        hint: 'Optional motivational focus',
                        prefixIcon: CupertinoIcons.flag,
                        maxLines: 2,
                        textInputAction: TextInputAction.done,
                      ),
                      const SizedBox(height: 20),
                      PrimaryButton(
                        label: 'Save Changes',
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
