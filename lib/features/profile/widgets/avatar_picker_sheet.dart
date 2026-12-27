import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_avatars.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/user_profile.dart';
import '../../../services/avatar_service.dart';
import '../../../services/firestore_service.dart';

/// Interactive Liquid Glass modal bottom sheet allowing students to:
/// 1. Pick from 8 lightweight bundled cartoon avatars (~29 KB total, 0 Storage cost)
/// 2. Upload a gallery photo -> 1:1 crop -> 256px WebP compression (~15-40 KB, <= 100 KB)
class AvatarPickerSheet extends StatefulWidget {
  const AvatarPickerSheet({super.key, required this.profile});

  final UserProfile profile;

  static Future<void> show(BuildContext context, UserProfile profile) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AvatarPickerSheet(profile: profile),
    );
  }

  @override
  State<AvatarPickerSheet> createState() => _AvatarPickerSheetState();
}

class _AvatarPickerSheetState extends State<AvatarPickerSheet> {
  final _avatarService = AvatarService();
  String _category = 'All';
  bool _saving = false;
  String? _statusMessage;

  static const _categories = ['All', 'Boy', 'Girl', 'Neutral'];

  String _catLabel(BuildContext context, String cat) => switch (cat) {
        'Boy' => context.t('avatar.catBoy', 'Boy'),
        'Girl' => context.t('avatar.catGirl', 'Girl'),
        'Neutral' => context.t('avatar.catNeutral', 'Neutral'),
        _ => context.t('avatar.catAll', 'All'),
      };

  Future<void> _selectBundled(AvatarPreset preset) async {
    if (_saving) return;
    final l10n = context.readL10n;
    setState(() {
      _saving = true;
      _statusMessage = l10n.t(
        'avatar.saving',
        'Saving ${preset.label}...',
        params: {'label': preset.label},
      );
    });

    final firestore = context.read<FirestoreService>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await firestore.updateUserAvatar(
        uid: widget.profile.uid,
        avatarId: preset.id,
        profileImage: null,
      );
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.t(
              'avatar.updated',
              'Avatar updated to ${preset.label} (offline-ready!).',
              params: {'label': preset.label},
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = null;
        });
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.t('avatar.updateError', 'Could not update avatar.'),
          ),
        ),
      );
    }
  }

  Future<void> _uploadFromGallery() async {
    if (_saving) return;
    final l10n = context.readL10n;
    if (AppConstants.deferAuth) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.t(
              'avatar.galleryNeedsAuth',
              'Gallery upload requires Firebase sign-in.',
            ),
          ),
        ),
      );
      return;
    }

    setState(() {
      _saving = true;
      _statusMessage = l10n.t(
        'avatar.processing',
        'Picking, cropping & compressing...',
      );
    });

    final firestore = context.read<FirestoreService>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await _avatarService.pickCropCompressAndUpload(
        uid: widget.profile.uid,
      );
      if (result == null) {
        if (mounted) {
          setState(() {
            _saving = false;
            _statusMessage = null;
          });
        }
        return;
      }

      if (mounted) {
        setState(
          () => _statusMessage = l10n.t('avatar.syncing', 'Syncing profile...'),
        );
      }
      await firestore.updateUserAvatar(
        uid: widget.profile.uid,
        avatarId: null,
        profileImage: result.downloadUrl,
      );
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.t(
              'avatar.photoUploaded',
              'Photo uploaded (${result.sizeLabel}, 256×256 WebP).',
              params: {'size': result.sizeLabel},
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = null;
        });
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.t('avatar.uploadFailed', 'Upload failed.')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final presets = _category == 'All'
        ? AppAvatars.all
        : AppAvatars.all.where((a) => a.category == _category).toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: GlassSurface(
        borderRadius: 30,
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.glass.textTertiary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.t('avatar.title', 'Choose Your Avatar'),
                        style: context.textStyles.headlineMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.t(
                          'avatar.subtitle',
                          'Built-in avatars use 0 cloud storage.',
                        ),
                        style: context.textStyles.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(CupertinoIcons.xmark_circle_fill, size: 22),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: _categories.map((cat) {
                  final selected = cat == _category;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_catLabel(context, cat)),
                      selected: selected,
                      showCheckmark: false,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _category = cat),
                      selectedColor: context.colors.primary,
                      backgroundColor: context.glass.cardSurface,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color:
                            selected ? Colors.white : context.colors.onSurface,
                      ),
                      side: BorderSide(
                        color: selected
                            ? context.colors.primary
                            : context.glass.cardBorder,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.78,
              ),
              itemCount: presets.length,
              itemBuilder: (context, i) {
                final preset = presets[i];
                final isSelected = widget.profile.avatarId == preset.id;
                return PressScale(
                  onTap: _saving ? null : () => _selectBundled(preset),
                  enableHaptics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 62,
                            height: 62,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? context.colors.primary
                                    : context.glass.cardBorder,
                                width: isSelected ? 2.8 : 1.2,
                              ),
                            ),
                            child: ClipOval(
                              child: Image.asset(
                                preset.assetPath,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          if (isSelected)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: context.colors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: context.glass.cardSurface,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.check,
                                  size: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      // Preset labels (including "AARTAV Bot") remain unchanged
                      Text(
                        preset.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.labelSmall?.copyWith(
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? context.colors.primary
                              : context.colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            if (_statusMessage != null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(_statusMessage!, style: context.textStyles.bodySmall),
                ],
              ),
              const SizedBox(height: 12),
            ],
            PrimaryButton(
              label: l10n.t(
                'avatar.uploadGallery',
                'Upload from Gallery (1:1 · WebP)',
              ),
              icon: CupertinoIcons.photo_on_rectangle,
              isLoading: _saving,
              onPressed: _uploadFromGallery,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.t(
                'avatar.uploadHint',
                'Auto-cropped & compressed on-device to 256×256 px (~15–40 KB).',
              ),
              textAlign: TextAlign.center,
              style: context.textStyles.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
