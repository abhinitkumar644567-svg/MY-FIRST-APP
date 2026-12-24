import 'package:flutter/material.dart';

import '../constants/app_avatars.dart';
import '../theme/app_theme.dart';

/// Unified circular avatar supporting:
/// 1. Built-in bundled WebP cartoon avatar (`avatarId`) — instant, zero network
/// 2. Uploaded gallery WebP (`profileImage`) or Google photo URL
/// 3. Gradient initials fallback
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.avatarId,
    this.imageUrl,
    this.size = 44,
    this.borderColor,
    this.borderWidth = 0,
  });

  final String name;
  final String? avatarId;
  final String? imageUrl;
  final double size;
  final Color? borderColor;
  final double borderWidth;

  String get _initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _buildInitials(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            context.colors.primary,
            context.colors.primary.withValues(alpha: 0.74),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        _initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: (size * 0.34).clamp(11.0, 28.0),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assetPath = AppAvatars.assetPathFor(avatarId);

    Widget inner;
    if (assetPath != null) {
      inner = Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildInitials(context),
      );
    } else if (imageUrl != null && imageUrl!.trim().isNotEmpty) {
      inner = Image.network(
        imageUrl!.trim(),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildInitials(context),
      );
    } else {
      inner = _buildInitials(context);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: borderWidth > 0 && borderColor != null
            ? Border.all(color: borderColor!, width: borderWidth)
            : null,
      ),
      child: ClipOval(child: inner),
    );
  }
}
