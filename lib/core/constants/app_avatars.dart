/// Lightweight bundled cartoon avatars (~29 KB total across all 8 WebP files).
/// Zero Firebase Storage usage when a student picks a built-in avatar.
class AvatarPreset {
  const AvatarPreset({
    required this.id,
    required this.label,
    required this.category,
    required this.assetPath,
  });

  final String id;
  final String label;
  final String category; // 'Boy' | 'Girl' | 'Neutral'
  final String assetPath;
}

abstract final class AppAvatars {
  static const List<AvatarPreset> all = [
    AvatarPreset(
      id: 'boy_1',
      label: 'Aarav',
      category: 'Boy',
      assetPath: 'assets/avatars/boy_1.webp',
    ),
    AvatarPreset(
      id: 'boy_2',
      label: 'Rohan',
      category: 'Boy',
      assetPath: 'assets/avatars/boy_2.webp',
    ),
    AvatarPreset(
      id: 'boy_3',
      label: 'Kabir',
      category: 'Boy',
      assetPath: 'assets/avatars/boy_3.webp',
    ),
    AvatarPreset(
      id: 'girl_1',
      label: 'Ananya',
      category: 'Girl',
      assetPath: 'assets/avatars/girl_1.webp',
    ),
    AvatarPreset(
      id: 'girl_2',
      label: 'Meera',
      category: 'Girl',
      assetPath: 'assets/avatars/girl_2.webp',
    ),
    AvatarPreset(
      id: 'girl_3',
      label: 'Diya',
      category: 'Girl',
      assetPath: 'assets/avatars/girl_3.webp',
    ),
    AvatarPreset(
      id: 'neutral_1',
      label: 'AARTAV Bot',
      category: 'Neutral',
      assetPath: 'assets/avatars/neutral_1.webp',
    ),
    AvatarPreset(
      id: 'neutral_2',
      label: 'Wise Owl',
      category: 'Neutral',
      assetPath: 'assets/avatars/neutral_2.webp',
    ),
  ];

  static final RegExp validIdRegex =
      RegExp(r'^(boy_[1-3]|girl_[1-3]|neutral_[1-2])$');

  static AvatarPreset? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  static String? assetPathFor(String? id) => byId(id)?.assetPath;
}
