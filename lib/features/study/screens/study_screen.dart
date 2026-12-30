import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../models/mock_test_models.dart';
import '../../../models/study_models.dart';
import '../../../models/study_track.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../cuet/screens/cuet_hub_screen.dart';
import '../../profile/widgets/track_picker_sheet.dart';
import '../../simulations/screens/simulations_hub_screen.dart';
import 'notes_screen.dart';
import 'subject_detail_screen.dart';

/// Maps a [StudyTrack] to its corresponding [TestExamType] for test hubs.
TestExamType examTypeForTrack(StudyTrack track) => switch (track) {
      StudyTrack.class9 => TestExamType.class9,
      StudyTrack.class10 => TestExamType.class10,
      StudyTrack.class11 => TestExamType.class11,
      StudyTrack.class12 => TestExamType.class12,
      StudyTrack.cuet => TestExamType.cuetUg,
      StudyTrack.competitive => TestExamType.competitive,
    };

class StudyScreen extends StatelessWidget {
  const StudyScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final firestore = context.read<FirestoreService>();
    final l10n = context.l10n;
    final bottomClearance = MediaQuery.paddingOf(context).bottom +
        AppConstants.bottomNavContentClearance;

    // Reactively follow the user's live Firestore profile so track switches
    // immediately update the Study hub without restarting the app.
    return StreamBuilder<UserProfile?>(
      stream: firestore.streamUserProfile(profile.uid),
      initialData: profile,
      builder: (context, profileSnap) {
        final liveProfile = profileSnap.data ?? profile;
        final track = liveProfile.studyTrack;
        final isHindi = l10n.isHindi;

        return StreamBuilder<Map<String, SubjectProgress>>(
          stream: firestore.streamSubjectProgress(liveProfile.uid),
          builder: (context, progressSnap) {
            final progressMap = progressSnap.data ?? const {};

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
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t('study.title', 'Study'),
                                  style: context.textStyles.displayMedium,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  track.subtitle(isHindi: isHindi),
                                  style: context.textStyles.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          PressScale(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      NotesScreen(uid: liveProfile.uid),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: context.glass.accentSoft,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    CupertinoIcons.square_pencil,
                                    size: 16,
                                    color: context.colors.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.t('study.notes', 'Notes'),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: context.colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Quick "Change Class / Track" shortcut chip
                      Align(
                        alignment: Alignment.centerLeft,
                        child: PressScale(
                          key: const ValueKey('study_change_track_chip'),
                          onTap: () => TrackPickerSheet.show(
                            context,
                            profile: liveProfile,
                          ),
                          enableHaptics: true,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: track.accentColor.withValues(
                                alpha: context.isDark ? 0.22 : 0.11,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: track.accentColor.withValues(alpha: 0.32),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  track.icon,
                                  size: 15,
                                  color: track.accentColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  track.label(isHindi: isHindi),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: track.accentColor,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '· ${l10n.t('track.changeShort', 'Change')}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: context.glass.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  CupertinoIcons.chevron_down,
                                  size: 13,
                                  color: context.glass.textSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ..._buildTrackHubCards(
                        context: context,
                        firestore: firestore,
                        liveProfile: liveProfile,
                        track: track,
                        isHindi: isHindi,
                      ),
                      const SizedBox(height: 16),
                      _TrackResourcesSection(
                        firestore: firestore,
                        track: track,
                        isHindi: isHindi,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.t('study.subjectsProgress', 'Subjects & Progress'),
                        style: context.textStyles.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      ...AppSubjects.all.map((subject) {
                        final progress = progressMap[subject.id];
                        final completed = progress?.completedChapters ?? 0;
                        final total =
                            progress?.totalChapters ?? subject.totalChapters;
                        final ratio = progress?.ratio ?? 0.0;
                        final accent = context.isDark
                            ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
                            : subject.accentColor;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: PressScale(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => SubjectDetailScreen(
                                    uid: liveProfile.uid,
                                    subject: subject,
                                  ),
                                ),
                              );
                            },
                            child: ElevatedSurfaceCard(
                              borderRadius: 22,
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: subject.accentColor.withValues(
                                        alpha: context.isDark ? 0.2 : 0.11,
                                      ),
                                      borderRadius: BorderRadius.circular(15),
                                    ),
                                    child: Icon(
                                      subject.icon,
                                      size: 22,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                AppStrings.subjectName(
                                                  subject.id,
                                                  l10n.languageCode,
                                                  subject.name,
                                                ),
                                                style: context
                                                    .textStyles.titleMedium,
                                              ),
                                            ),
                                            Text(
                                              '${(ratio * 100).round()}%',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          AppStrings.subjectTagline(
                                            subject.id,
                                            l10n.languageCode,
                                            subject.tagline,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.textStyles.bodySmall,
                                        ),
                                        const SizedBox(height: 9),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: LinearProgressIndicator(
                                            value: ratio,
                                            minHeight: 5,
                                            backgroundColor:
                                                context.glass.cardMuted,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              accent,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          l10n.t(
                                            'study.chaptersCompleted',
                                            '$completed of $total chapters completed',
                                            params: {
                                              'done': '$completed',
                                              'total': '$total',
                                            },
                                          ),
                                          style: context.textStyles.labelSmall,
                                        ),
                                      ],
                                    ),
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
              ),
            );
          },
        );
      },
    );
  }

  List<Widget> _buildTrackHubCards({
    required BuildContext context,
    required FirestoreService firestore,
    required UserProfile liveProfile,
    required StudyTrack track,
    required bool isHindi,
  }) {
    final l10n = context.l10n;
    final cards = <Widget>[];

    switch (track) {
      case StudyTrack.class9:
      case StudyTrack.class10:
      case StudyTrack.class11:
        final exam = examTypeForTrack(track);
        final subjectsCount = CuetSubjectConfig.defaultsForExam(exam).length;
        cards.add(
          _HubEntryCard(
            key: ValueKey('study_track_hub_${track.key}'),
            icon: track.icon,
            accent: track.accentColor,
            title: isHindi
                ? '${track.labelHi} टेस्ट एवं सामग्री'
                : '${track.labelEn} Tests & Study Hub',
            subtitle: isHindi
                ? '$subjectsCount विषय · 60 मिनट के मॉक टेस्ट'
                : '$subjectsCount subjects · 60-min mock tests',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CuetHubScreen(
                    uid: liveProfile.uid,
                    examType: exam,
                  ),
                ),
              );
            },
          ),
        );
        cards.add(const SizedBox(height: 12));
        cards.add(_buildInteractiveLabsCard(context, l10n));
      case StudyTrack.class12:
        cards.add(
          _HubEntryCard(
            key: const ValueKey('study_class12_test_card'),
            icon: CupertinoIcons.book_fill,
            accent: const Color(0xFF0284C7),
            title: l10n.t('study.class12Tests', 'Class 12th Tests'),
            subtitle: l10n.t(
              'study.class12TestsSub',
              '6 subjects · 60-min mock tests',
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CuetHubScreen(
                    uid: liveProfile.uid,
                    examType: TestExamType.class12,
                  ),
                ),
              );
            },
          ),
        );
        cards.add(const SizedBox(height: 12));
        cards.add(_buildInteractiveLabsCard(context, l10n));
        cards.add(const SizedBox(height: 12));
        cards.add(
          _HubEntryCard(
            key: const ValueKey('study_cuet_quick_link'),
            icon: CupertinoIcons.folder_fill,
            accent: const Color(0xFF7C3AED),
            title: isHindi ? 'CUET टेस्ट (देखें)' : 'Explore CUET टेस्ट',
            subtitle: isHindi
                ? 'डोमेन विषय + GAT · प्रोफ़ाइल में CUET भी चुन सकते हैं'
                : 'Domain + GAT · You can also set CUET as your main track',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CuetHubScreen(
                    uid: liveProfile.uid,
                    examType: TestExamType.cuetUg,
                  ),
                ),
              );
            },
          ),
        );
      case StudyTrack.cuet:
        cards.add(
          _HubEntryCard(
            key: const ValueKey('study_cuet_test_card'),
            icon: CupertinoIcons.folder_fill,
            accent: const Color(0xFF7C3AED),
            title: 'CUET टेस्ट',
            subtitle: l10n.t(
              'study.cuetTestsSub',
              '7 subjects incl. GAT · 60-min mock tests',
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CuetHubScreen(
                    uid: liveProfile.uid,
                    examType: TestExamType.cuetUg,
                  ),
                ),
              );
            },
          ),
        );
        cards.add(const SizedBox(height: 12));
        cards.add(
          _HubEntryCard(
            key: const ValueKey('study_cuet_notes_card'),
            icon: CupertinoIcons.doc_text_fill,
            accent: const Color(0xFF4F46E5),
            title: isHindi ? 'CUET + GAT नोट्स' : 'CUET + GAT Notes',
            subtitle: isHindi
                ? 'अपने सेव किए हुए डोमेन व GAT नोट्स देखें'
                : 'Saved domain & GAT revision notes',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NotesScreen(uid: liveProfile.uid),
                ),
              );
            },
          ),
        );
      case StudyTrack.competitive:
        cards.add(
          _HubEntryCard(
            key: const ValueKey('study_competitive_hub_card'),
            icon: CupertinoIcons.flame_fill,
            accent: const Color(0xFFEA580C),
            title: isHindi
                ? 'प्रतियोगी परीक्षाएँ — मॉक टेस्ट और PYQs'
                : 'Competitive Exams — Mock Tests & PYQs',
            subtitle: isHindi
                ? 'JEE / NEET / सामान्य तैयारी · 6 विषय'
                : 'JEE / NEET / General Prep · 6 tracks',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CuetHubScreen(
                    uid: liveProfile.uid,
                    examType: TestExamType.competitive,
                  ),
                ),
              );
            },
          ),
        );
        cards.add(const SizedBox(height: 12));
        cards.add(_buildInteractiveLabsCard(context, l10n));
        cards.add(const SizedBox(height: 12));
        cards.add(
          _HubEntryCard(
            key: const ValueKey('study_competitive_notes_card'),
            icon: CupertinoIcons.doc_text_fill,
            accent: const Color(0xFFD97706),
            title: isHindi ? 'PYQs और तैयारी नोट्स' : 'PYQs & Prep Notes',
            subtitle: isHindi
                ? 'पिछले वर्षों के प्रश्न व शॉर्ट नोट्स'
                : 'Formula sheets, PYQs & revision notes',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NotesScreen(uid: liveProfile.uid),
                ),
              );
            },
          ),
        );
    }

    return cards;
  }

  Widget _buildInteractiveLabsCard(BuildContext context, LocaleProvider l10n) {
    return _HubEntryCard(
      icon: CupertinoIcons.lab_flask_solid,
      accent: context.colors.primary,
      title: l10n.t('study.interactiveLabs', 'Interactive Labs'),
      subtitle: l10n.t(
        'study.interactiveLabsSub',
        'Simulations & step-by-step derivations',
      ),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const SimulationsHubScreen(),
          ),
        );
      },
    );
  }
}

class _HubEntryCard extends StatelessWidget {
  const _HubEntryCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: GlassSurface(
        borderRadius: 22,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: context.isDark ? 0.24 : 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.textStyles.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textStyles.bodySmall,
                  ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_right,
              size: 16,
              color: context.glass.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackResourcesSection extends StatelessWidget {
  const _TrackResourcesSection({
    required this.firestore,
    required this.track,
    required this.isHindi,
  });

  final FirestoreService firestore;
  final StudyTrack track;
  final bool isHindi;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StudyResource>>(
      stream: firestore.streamResources(track: track.key),
      builder: (context, snapshot) {
        final resources = snapshot.data ?? const [];
        if (resources.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isHindi
                  ? '${track.labelHi} अध्ययन सामग्री'
                  : '${track.labelEn} Study Materials',
              style: context.textStyles.titleMedium,
            ),
            const SizedBox(height: 10),
            ...resources.take(6).map((res) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ElevatedSurfaceCard(
                  borderRadius: 18,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: track.accentColor.withValues(
                            alpha: context.isDark ? 0.22 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          CupertinoIcons.doc_fill,
                          size: 18,
                          color: track.accentColor,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              res.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.titleSmall,
                            ),
                            if (res.subtitle.trim().isNotEmpty)
                              Text(
                                res.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      Text(
                        res.durationLabel,
                        style: context.textStyles.labelSmall,
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}
