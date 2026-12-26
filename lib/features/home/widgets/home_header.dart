import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ntps_logo.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../../models/user_profile.dart';

/// Top header with NTPS logo, greeting, notification bell, and profile avatar.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.profile,
    required this.hasUnreadNotifications,
    required this.onNotificationsTap,
    required this.onProfileTap,
  });

  final UserProfile profile;
  final bool hasUnreadNotifications;
  final VoidCallback onNotificationsTap;
  final VoidCallback onProfileTap;

  String _greeting(BuildContext context) {
    final hour = DateTime.now().hour;
    if (hour < 12) return context.t('greeting.morning', 'Good Morning');
    if (hour < 17) return context.t('greeting.afternoon', 'Good Afternoon');
    return context.t('greeting.evening', 'Good Evening');
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;

    return Row(
      children: [
        const NtpsLogo(size: 40),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const AartavWordmark(fontSize: 21),
              const SizedBox(height: 1),
              Text(
                '${_greeting(context)}, ${profile.firstName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textStyles.labelSmall?.copyWith(
                  color: glass.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        PressScale(
          onTap: onNotificationsTap,
          enableHaptics: true,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: glass.cardSurface,
              shape: BoxShape.circle,
              border: Border.all(color: glass.cardBorder),
              boxShadow: [
                BoxShadow(
                  color: glass.cardShadow,
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                  spreadRadius: -3,
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  CupertinoIcons.bell,
                  size: 19,
                  color: context.colors.onSurface,
                ),
                if (hasUnreadNotifications)
                  Positioned(
                    top: 9,
                    right: 10,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: context.colors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: glass.cardSurface,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        PressScale(
          onTap: onProfileTap,
          enableHaptics: true,
          child: UserAvatar(
            name: profile.fullName,
            avatarId: profile.avatarId,
            imageUrl: profile.profileImage,
            size: 40,
            borderColor: Colors.white.withValues(
              alpha: context.isDark ? 0.24 : 0.7,
            ),
            borderWidth: 1.5,
          ),
        ),
      ],
    );
  }
}
