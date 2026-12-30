import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../models/study_track.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';

/// Light glassmorphic bottom sheet allowing users to switch their active
/// Class / Exam Track (`CLASS_9`..`COMPETITIVE`) in one tap. Updates
/// Firestore immediately so Study reacts live with zero app restart.
class TrackPickerSheet extends StatefulWidget {
  const TrackPickerSheet({
    super.key,
    required this.profile,
    this.onTrackChanged,
  });

  final UserProfile profile;
  final ValueChanged<StudyTrack>? onTrackChanged;

  static Future<StudyTrack?> show(
    BuildContext context, {
    required UserProfile profile,
    ValueChanged<StudyTrack>? onTrackChanged,
  }) {
    return showModalBottomSheet<StudyTrack>(
      context: context,
      isScrollControlled: true,
      builder: (_) => TrackPickerSheet(
        profile: profile,
        onTrackChanged: onTrackChanged,
      ),
    );
  }

  @override
  State<TrackPickerSheet> createState() => _TrackPickerSheetState();
}

class _TrackPickerSheetState extends State<TrackPickerSheet> {
  StudyTrack? _savingTrack;

  Future<void> _select(StudyTrack track) async {
    if (_savingTrack != null) return;
    final current = widget.profile.studyTrack;
    if (track == current) {
      Navigator.of(context).pop(track);
      return;
    }

    final firestore = context.read<FirestoreService>();
    final l10n = context.readL10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _savingTrack = track);
    try {
      await firestore.updateUserTrack(
        uid: widget.profile.uid,
        trackKey: track.key,
        selectedClass: track.selectedClassValue,
      );
      widget.onTrackChanged?.call(track);
      if (mounted) {
        Navigator.of(context).pop(track);
        AppNotifier.showMessengerOnce(
          messenger,
          key: 'track_changed_${track.key}',
          duration: const Duration(seconds: 3),
          message: l10n.isHindi
              ? '${track.labelHi} चुना गया। पढ़ाई अनुभाग अपडेट हो गया।'
              : 'Switched to ${track.labelEn}. Study hub updated.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _savingTrack = null);
        AppNotifier.showMessengerOnce(
          messenger,
          key: 'track_change_failed',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: l10n.isHindi
                ? 'कक्षा / ट्रैक नहीं बदल सके।'
                : 'Could not change class / track.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isHindi = l10n.isHindi;
    final current = widget.profile.studyTrack;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.t('track.changeTitle', 'Change Class / Track'),
              style: context.textStyles.headlineMedium,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.t(
                'track.changeSubtitle',
                'Your Study tab updates immediately to match your choice. Chats & Leaderboard stay shared.',
              ),
              style: context.textStyles.bodySmall,
            ),
            const SizedBox(height: 16),
            ...StudyTrack.values.map((track) {
              final selected = track == current;
              final saving = _savingTrack == track;
              final accent = track.accentColor;

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: PressScale(
                  onTap: () => _select(track),
                  enableHaptics: true,
                  child: GlassSurface(
                    key: ValueKey('track_option_${track.key}'),
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    borderColor: selected
                        ? accent.withValues(alpha: 0.55)
                        : null,
                    fillColor: selected
                        ? accent.withValues(alpha: context.isDark ? 0.22 : 0.08)
                        : null,
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: context.isDark ? 0.24 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(track.icon, size: 20, color: accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.label(isHindi: isHindi),
                                style: context.textStyles.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                track.subtitle(isHindi: isHindi),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (saving)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else if (selected)
                          Icon(
                            CupertinoIcons.checkmark_circle_fill,
                            size: 22,
                            color: accent,
                          )
                        else
                          Icon(
                            CupertinoIcons.circle,
                            size: 20,
                            color: context.glass.textTertiary,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
