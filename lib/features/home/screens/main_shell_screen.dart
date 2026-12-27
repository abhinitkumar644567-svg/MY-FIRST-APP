import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/ios_bottom_nav.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../../services/push_notification_service.dart';
import '../../ai_chat/screens/ai_chat_screen.dart';
import '../../chat/screens/chat_room_screen.dart';
import '../../chat/screens/chats_screen.dart';
import '../../leaderboard/screens/leaderboard_screen.dart';
import '../../profile/screens/edit_profile_screen.dart';
import '../../profile/screens/profile_screen.dart';
import '../../study/screens/study_screen.dart';
import 'home_screen.dart';

/// Main authenticated application shell with preserved tab state, floating
/// translucent Liquid Glass bottom navigation bar, and a gentle profile
/// completion popup shown AT MOST 2 TIMES per user account.
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key, required this.userProfile});

  final UserProfile userProfile;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  final _prefs = const LocalPrefsService();
  int _currentIndex = 0;
  bool _checkedPrompt = false;
  PushNotificationService? _pushService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeShowProfilePopup();
      _initNotifications();
    });
  }

  @override
  void didUpdateWidget(covariant MainShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userProfile.uid != widget.userProfile.uid) {
      unawaited(_initNotifications());
    }
  }

  @override
  void dispose() {
    _pushService?.detachRouter();
    super.dispose();
  }

  Future<void> _initNotifications() async {
    if (!mounted) return;
    try {
      final push = context.read<PushNotificationService>();
      final firestore = context.read<FirestoreService>();
      _pushService = push;
      push.attachRouter(_handleNotificationTap);
      await push.initializeForUser(
        profile: widget.userProfile,
        firestore: firestore,
      );
    } on ProviderNotFoundException {
      // Safe no-op in isolated widget tests without PushNotificationService.
    } catch (e) {
      debugPrint('Notification setup skipped: $e');
    }
  }

  void _handleNotificationTap(NotificationRoute route) {
    if (!mounted) return;
    final profile = widget.userProfile;
    switch (route.type) {
      case NotificationTypes.chatMessage:
        if (route.isGroup) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ChatRoomScreen.group(me: profile),
            ),
          );
        } else if (route.chatId.isNotEmpty) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ChatRoomScreen.direct(
                me: profile,
                chatId: route.chatId,
                peerUid: route.peerUid,
                peerName:
                    route.peerName.isNotEmpty ? route.peerName : 'Student',
                peerGrade: route.peerGrade,
              ),
            ),
          );
        } else {
          _selectTab(1);
        }
      case NotificationTypes.leaderboardUpdate:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LeaderboardScreen(profile: profile),
          ),
        );
      case NotificationTypes.aiUpdate:
        _selectTab(3);
      case NotificationTypes.appUpdate:
        _selectTab(0);
      default:
        break;
    }
  }

  Future<void> _maybeShowProfilePopup() async {
    if (_checkedPrompt || !mounted) return;
    _checkedPrompt = true;

    final profile = widget.userProfile;
    if (profile.isComplete) return;

    final shownCount = await _prefs.getProfilePromptCount(profile.uid);
    if (shownCount >= 2 || !mounted) return;

    await _prefs.incrementProfilePromptCount(profile.uid);
    if (!mounted) return;

    final l10n = context.readL10n;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dlgCtx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: GlassSurface(
            borderRadius: 28,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF0EA5E9),
                        Color(0xFF14B8A6),
                        Color(0xFF9333EA),
                      ],
                    ),
                  ),
                  child: const Icon(
                    CupertinoIcons.person_badge_plus_fill,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.t('profile.completeTitle', 'Complete Your Profile'),
                  textAlign: TextAlign.center,
                  style: dlgCtx.textStyles.headlineMedium,
                ),
                const SizedBox(height: 10),
                Text(
                  l10n.t(
                    'profile.completeBody',
                    'Welcome, ${profile.firstName}! Add your private phone number and class to unlock Personal & Group Chat.',
                    params: {'name': profile.firstName},
                  ),
                  textAlign: TextAlign.center,
                  style: dlgCtx.textStyles.bodyMedium,
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: l10n.t('profile.completeAction', 'Complete Profile'),
                  onPressed: () {
                    Navigator.of(dlgCtx).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => EditProfileScreen(profile: profile),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(dlgCtx).pop(),
                  child: Text(
                    l10n.t('profile.later', 'Later'),
                    style: TextStyle(
                      color: dlgCtx.glass.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _selectTab(int index) {
    if (index == _currentIndex || !mounted) return;
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pages = [
      HomeScreen(
        profile: widget.userProfile,
        onNavigateTab: _selectTab,
      ),
      ChatsScreen(profile: widget.userProfile),
      StudyScreen(profile: widget.userProfile),
      AiChatScreen(profile: widget.userProfile),
      ProfileScreen(profile: widget.userProfile),
    ];

    final navItems = [
      NavTabItem(
        label: l10n.t('nav.home', 'Home'),
        icon: CupertinoIcons.house,
        activeIcon: CupertinoIcons.house_fill,
      ),
      NavTabItem(
        label: l10n.t('nav.chats', 'Chats'),
        icon: CupertinoIcons.chat_bubble_2,
        activeIcon: CupertinoIcons.chat_bubble_2_fill,
      ),
      NavTabItem(
        label: l10n.t('nav.study', 'Study'),
        icon: CupertinoIcons.book,
        activeIcon: CupertinoIcons.book_fill,
      ),
      const NavTabItem(
        label: 'AARTAV AI',
        icon: CupertinoIcons.sparkles,
        activeIcon: CupertinoIcons.sparkles,
      ),
      NavTabItem(
        label: l10n.t('nav.profile', 'Profile'),
        icon: CupertinoIcons.person,
        activeIcon: CupertinoIcons.person_fill,
      ),
    ];

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: Stack(
          children: [
            IndexedStack(
              index: _currentIndex,
              children: pages,
            ),
            FloatingGlassBottomNav(
              items: navItems,
              currentIndex: _currentIndex,
              onTap: _selectTab,
            ),
          ],
        ),
      ),
    );
  }
}
