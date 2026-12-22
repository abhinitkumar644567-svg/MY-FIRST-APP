import 'package:flutter/material.dart';

import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/ios_bottom_nav.dart';
import '../../../models/user_profile.dart';
import '../../ai_chat/screens/ai_chat_screen.dart';
import '../../chat/screens/chats_screen.dart';
import '../../profile/screens/profile_screen.dart';
import '../../study/screens/study_screen.dart';
import 'home_screen.dart';

/// Main authenticated application shell with preserved tab state and floating
/// translucent Liquid Glass bottom navigation bar:
/// Home | Chats | Study | AARTAV AI | Profile
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key, required this.userProfile});

  final UserProfile userProfile;

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _currentIndex = 0;

  void _selectTab(int index) {
    if (index == _currentIndex || !mounted) return;
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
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

    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: Stack(
          children: [
            IndexedStack(
              index: _currentIndex,
              children: pages,
            ),
            FloatingGlassBottomNav(
              items: FloatingGlassBottomNav.defaultItems,
              currentIndex: _currentIndex,
              onTap: _selectTab,
            ),
          ],
        ),
      ),
    );
  }
}
