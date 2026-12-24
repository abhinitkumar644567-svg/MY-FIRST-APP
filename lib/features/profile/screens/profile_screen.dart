import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/device_lock_service.dart';
import '../../../services/firestore_service.dart';
import '../../auth/services/auth_controller.dart';
import '../../leaderboard/screens/leaderboard_screen.dart';
import '../../study/screens/notes_screen.dart';
import '../widgets/avatar_picker_sheet.dart';
import 'edit_profile_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.profile});

  final UserProfile profile;

  Future<void> _confirmSignOut(BuildContext context) async {
    if (AppConstants.deferAuth) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Authentication is deferred in this preview APK. Connect Firebase later to enable Sign Out.',
          ),
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your notes, progress, and test history stay safely synced in Cloud Firestore.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              'Sign Out',
              style: TextStyle(color: context.colors.error),
            ),
          ),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      await context.read<AuthController>().signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final firestore = context.read<FirestoreService>();
    final bottomClearance =
        MediaQuery.paddingOf(context).bottom + AppConstants.bottomNavContentClearance;

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppConstants.maxContentWidth,
          ),
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(20, 14, 20, bottomClearance),
            children: [
              Text('Profile', style: context.textStyles.displayMedium),
              const SizedBox(height: 16),
              GlassSurface(
                borderRadius: 26,
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => AvatarPickerSheet.show(context, profile),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          UserAvatar(
                            name: profile.fullName,
                            avatarId: profile.avatarId,
                            imageUrl: profile.profileImage,
                            size: 68,
                            borderColor: context.colors.primary
                                .withValues(alpha: 0.45),
                            borderWidth: 2,
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: context.colors.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: context.glass.cardSurface,
                                  width: 2,
                                ),
                              ),
                              child: const Icon(
                                CupertinoIcons.camera_fill,
                                size: 11,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.fullName.isEmpty
                                ? 'Student'
                                : profile.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.headlineMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            profile.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _StatusBadge(
                                label: profile.role[0].toUpperCase() +
                                    profile.role.substring(1),
                                color: context.colors.primary,
                              ),
                              _StatusBadge(
                                label: profile.accountStatus[0].toUpperCase() +
                                    profile.accountStatus.substring(1),
                                color: context.glass.success,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Live stats row from Firestore
              StreamBuilder<Map<String, SubjectProgress>>(
                stream: firestore.streamSubjectProgress(profile.uid),
                builder: (context, progressSnap) {
                  var completed = 0;
                  for (final s in AppSubjects.all) {
                    completed += progressSnap.data?[s.id]?.completedChapters ?? 0;
                  }
                  return StreamBuilder<List<TestAttempt>>(
                    stream: firestore.streamTestAttempts(profile.uid),
                    builder: (context, attemptsSnap) {
                      final attempts = attemptsSnap.data ?? const [];
                      final avg = attempts.isEmpty
                          ? 0
                          : (attempts
                                      .map((a) => a.scorePercent)
                                      .reduce((a, b) => a + b) /
                                  attempts.length)
                              .round();

                      return StreamBuilder<List<StudyNote>>(
                        stream: firestore.streamNotes(profile.uid),
                        builder: (context, notesSnap) {
                          final noteCount = notesSnap.data?.length ?? 0;
                          return Row(
                            children: [
                              _StatCard(label: 'Chapters', value: '$completed'),
                              const SizedBox(width: 10),
                              _StatCard(
                                label: 'Avg Score',
                                value: attempts.isEmpty ? '—' : '$avg%',
                              ),
                              const SizedBox(width: 10),
                              _StatCard(label: 'Notes', value: '$noteCount'),
                            ],
                          );
                        },
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 14),
              ElevatedSurfaceCard(
                borderRadius: 20,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: _SettingsRow(
                  icon: CupertinoIcons.rosette,
                  iconColor: const Color(0xFFF59E0B),
                  title: 'Leaderboard',
                  subtitle: 'Top 3 podium, rankings & your points',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => LeaderboardScreen(profile: profile),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 22),
              Text('Appearance', style: context.textStyles.titleMedium),
              const SizedBox(height: 10),
              ElevatedSurfaceCard(
                borderRadius: 22,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          CupertinoIcons.circle_lefthalf_fill,
                          size: 18,
                          color: context.colors.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Theme Mode',
                          style: context.textStyles.titleSmall,
                        ),
                        const Spacer(),
                        Text(
                          themeProvider.modeLabel,
                          style: context.textStyles.labelSmall?.copyWith(
                            color: context.colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<ThemeMode>(
                        groupValue: themeProvider.themeMode,
                        backgroundColor: context.glass.cardMuted,
                        thumbColor: context.glass.cardSurface,
                        onValueChanged: (mode) {
                          if (mode != null) themeProvider.setThemeMode(mode);
                        },
                        children: {
                          ThemeMode.light: _ThemeOptionLabel(
                            icon: CupertinoIcons.sun_max_fill,
                            label: 'Light',
                            active: themeProvider.themeMode == ThemeMode.light,
                          ),
                          ThemeMode.dark: _ThemeOptionLabel(
                            icon: CupertinoIcons.moon_fill,
                            label: 'Dark',
                            active: themeProvider.themeMode == ThemeMode.dark,
                          ),
                          ThemeMode.system: _ThemeOptionLabel(
                            icon: CupertinoIcons.device_phone_portrait,
                            label: 'System',
                            active: themeProvider.themeMode == ThemeMode.system,
                          ),
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text('Account & Study', style: context.textStyles.titleMedium),
              const SizedBox(height: 10),
              ElevatedSurfaceCard(
                borderRadius: 22,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Column(
                  children: [
                    _SettingsRow(
                      icon: CupertinoIcons.person_crop_circle,
                      title: 'Edit Profile',
                      subtitle: [
                        if (profile.grade?.isNotEmpty ?? false) profile.grade!,
                        if (profile.board?.isNotEmpty ?? false) profile.board!,
                        if (profile.phone?.isNotEmpty ?? false)
                          '${profile.phone!} (Private)',
                      ].join(' · '),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => EditProfileScreen(profile: profile),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    _SettingsRow(
                      icon: CupertinoIcons.square_pencil,
                      title: 'Saved Notes',
                      subtitle: 'Manage notes synced in Firestore',
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => NotesScreen(uid: profile.uid),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    _SettingsRow(
                      icon: CupertinoIcons.shield_lefthalf_fill,
                      title: 'Firebase Security',
                      subtitle: 'Role-protected Firestore profile',
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Profile roles are protected by Cloud Firestore Security Rules.',
                            ),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    _DeviceLockToggleRow(),
                    const Divider(),
                    _LinkedAccountsRow(email: profile.email),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ElevatedSurfaceCard(
                borderRadius: 22,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: _SettingsRow(
                  icon: CupertinoIcons.square_arrow_right,
                  title: 'Sign Out',
                  subtitle: 'Log out of ${profile.email}',
                  iconColor: context.colors.error,
                  titleColor: context.colors.error,
                  onTap: () => _confirmSignOut(context),
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  '${AppConstants.appName} · v${AppConstants.appVersion}',
                  style: context.textStyles.labelSmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: context.isDark ? Color.lerp(color, Colors.white, 0.2) : color,
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: ElevatedSurfaceCard(
        borderRadius: 18,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        child: Column(
          children: [
            Text(
              value,
              style: context.textStyles.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: context.textStyles.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _ThemeOptionLabel extends StatelessWidget {
  const _ThemeOptionLabel({
    required this.icon,
    required this.label,
    required this.active,
  });

  final IconData icon;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final fg = active ? context.colors.onSurface : context.glass.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.iconColor,
    this.titleColor,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: (iconColor ?? context.colors.primary).withValues(
            alpha: context.isDark ? 0.16 : 0.10,
          ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(
          icon,
          size: 18,
          color: iconColor ?? context.colors.primary,
        ),
      ),
      title: Text(
        title,
        style: context.textStyles.titleSmall?.copyWith(color: titleColor),
      ),
      subtitle: (subtitle?.isNotEmpty ?? false)
          ? Text(subtitle!, style: context.textStyles.bodySmall)
          : null,
      trailing: Icon(
        CupertinoIcons.chevron_right,
        size: 15,
        color: context.glass.textTertiary,
      ),
      onTap: onTap,
    );
  }
}

class _DeviceLockToggleRow extends StatefulWidget {
  @override
  State<_DeviceLockToggleRow> createState() => _DeviceLockToggleRowState();
}

class _DeviceLockToggleRowState extends State<_DeviceLockToggleRow> {
  final _service = DeviceLockService();
  bool _enabled = false;
  bool _supported = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await _service.isEnabled();
    final supported = await _service.isDeviceSupported();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _supported = supported;
    });
  }

  Future<void> _toggle(bool next) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final messenger = ScaffoldMessenger.of(context);
      if (next && !_supported) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'No fingerprint, face lock, or screen passcode is enrolled on this device.',
            ),
          ),
        );
        return;
      }
      if (next) {
        final verified = await _service.authenticate(
          reason: 'Confirm your device lock to enable AARTAV App Lock',
        );
        if (!verified) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Device lock verification canceled.')),
          );
          return;
        }
      }
      await _service.setEnabled(next);
      if (mounted) setState(() => _enabled = next);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: context.colors.primary.withValues(
            alpha: context.isDark ? 0.16 : 0.10,
          ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(
          CupertinoIcons.lock_shield,
          size: 18,
          color: context.colors.primary,
        ),
      ),
      title: Text(
        'Device Unlock (Optional)',
        style: context.textStyles.titleSmall,
      ),
      subtitle: Text(
        _enabled
            ? 'Require fingerprint or passcode on resume'
            : 'Lock AARTAV when returning from background',
        style: context.textStyles.bodySmall,
      ),
      trailing: Switch.adaptive(
        value: _enabled,
        onChanged: _busy ? null : _toggle,
      ),
    );
  }
}

class _LinkedAccountsRow extends StatelessWidget {
  const _LinkedAccountsRow({required this.email});

  final String email;

  void _showLinkingSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _LinkedAccountsSheet(email: email),
    );
  }

  @override
  Widget build(BuildContext context) {
    final providers = context.read<AuthController>().linkedProviderIds;
    final labels = <String>[
      if (providers.contains('google.com')) 'Google',
      if (providers.contains('password')) 'Email & Password',
    ];
    final subtitle = labels.isEmpty
        ? 'Link Google & Email to keep one UID'
        : 'Linked: ${labels.join(' · ')}';

    return _SettingsRow(
      icon: CupertinoIcons.link_circle,
      title: 'Linked Sign-In Methods',
      subtitle: subtitle,
      onTap: () => _showLinkingSheet(context),
    );
  }
}

class _LinkedAccountsSheet extends StatefulWidget {
  const _LinkedAccountsSheet({required this.email});

  final String email;

  @override
  State<_LinkedAccountsSheet> createState() => _LinkedAccountsSheetState();
}

class _LinkedAccountsSheetState extends State<_LinkedAccountsSheet> {
  final _passwordController = TextEditingController();
  bool _showPasswordForm = false;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _linkGoogle() async {
    final auth = context.read<AuthController>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await auth.linkGoogleAccount();
    if (!mounted) return;
    if (ok) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Google linked to your existing AARTAV account & UID!'),
        ),
      );
      setState(() {});
    } else if (auth.errorMessage != null) {
      messenger.showSnackBar(SnackBar(content: Text(auth.errorMessage!)));
    }
  }

  Future<void> _linkEmailPassword() async {
    final password = _passwordController.text;
    if (password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a password of at least 6 characters.')),
      );
      return;
    }
    final auth = context.read<AuthController>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await auth.linkEmailPasswordAccount(password: password);
    if (!mounted) return;
    if (ok) {
      _passwordController.clear();
      setState(() => _showPasswordForm = false);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Email & Password linked to your existing AARTAV UID!'),
        ),
      );
    } else if (auth.errorMessage != null) {
      messenger.showSnackBar(SnackBar(content: Text(auth.errorMessage!)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final providers = auth.linkedProviderIds;
    final hasGoogle = providers.contains('google.com');
    final hasPassword = providers.contains('password');

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: GlassSurface(
        borderRadius: 28,
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.glass.cardBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Linked Sign-In Methods',
              style: context.textStyles.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Link both Google and Email & Password for ${widget.email} so you always enter the exact same profile & UID.',
              style: context.textStyles.bodySmall,
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(CupertinoIcons.globe),
              title: const Text('Google Sign-In'),
              subtitle: Text(hasGoogle ? 'Connected' : 'Not linked yet'),
              trailing: hasGoogle
                  ? Icon(
                      CupertinoIcons.checkmark_circle_fill,
                      color: context.glass.success,
                    )
                  : TextButton(
                      onPressed: auth.anyBusy ? null : _linkGoogle,
                      child: const Text('Link'),
                    ),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(CupertinoIcons.mail),
              title: const Text('Email & Password'),
              subtitle: Text(hasPassword ? 'Connected' : 'Not linked yet'),
              trailing: hasPassword
                  ? Icon(
                      CupertinoIcons.checkmark_circle_fill,
                      color: context.glass.success,
                    )
                  : TextButton(
                      onPressed: auth.anyBusy
                          ? null
                          : () => setState(
                                () => _showPasswordForm = !_showPasswordForm,
                              ),
                      child: Text(_showPasswordForm ? 'Close' : 'Link'),
                    ),
            ),
            if (_showPasswordForm && !hasPassword) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Set password (min 6 characters)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: auth.anyBusy ? null : _linkEmailPassword,
                child: auth.isBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save & Link Password'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
