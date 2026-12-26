import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_subjects.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_models.dart';
import '../../../services/firestore_service.dart';
import '../../../services/points_queue_service.dart';
import 'notes_screen.dart';

/// Displays a subject's chapter progress tracker, anti-cheat active dwell
/// timer (+100 leaderboard pts ONLY after >= 60% active reading time),
/// core syllabus areas, study resources, and quick note entry.
class SubjectDetailScreen extends StatefulWidget {
  const SubjectDetailScreen({
    super.key,
    required this.uid,
    required this.subject,
  });

  final String uid;
  final SubjectDefinition subject;

  @override
  State<SubjectDetailScreen> createState() => _SubjectDetailScreenState();
}

class _SubjectDetailScreenState extends State<SubjectDetailScreen>
    with WidgetsBindingObserver {
  final _topicController = TextEditingController();
  final _pointsQueue = const PointsQueueService();

  bool _saving = false;
  int? _draftCompleted;

  // Anti-cheat active foreground dwell timer (pauses automatically when backgrounded)
  Timer? _dwellTimer;
  bool _isForeground = true;
  int _activeDwellSeconds = 0;
  bool _chapterAlreadyClaimed = false;
  String _activeChapterKey = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeChapterKey = widget.subject.focusAreas.first;
    _checkClaimed();
    _dwellTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isForeground || !mounted || _chapterAlreadyClaimed) return;
      if (_activeDwellSeconds < PointsQueueService.defaultChapterTargetSeconds) {
        setState(() => _activeDwellSeconds++);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
  }

  Future<void> _checkClaimed() async {
    final safeKey =
        _activeChapterKey.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final claimed = await _pointsQueue.isEventClaimed(
      widget.uid,
      'chapter_${widget.subject.id}_$safeKey',
    );
    if (mounted) setState(() => _chapterAlreadyClaimed = claimed);
  }

  Future<void> _claimChapterPoints() async {
    final l10n = context.readL10n;
    final ok = await _pointsQueue.claimChapterComplete(
      uid: widget.uid,
      subjectId: widget.subject.id,
      chapterKey: _activeChapterKey,
      activeDwellSeconds: _activeDwellSeconds,
    );
    if (!mounted) return;
    if (ok) {
      setState(() => _chapterAlreadyClaimed = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.t(
              'subjectDetail.claimedToast',
              '+100 chapter points earned & queued for Leaderboard!',
            ),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _chapterAlreadyClaimed
                ? l10n.t(
                    'subjectDetail.alreadyClaimedToast',
                    'Already claimed for this chapter.',
                  )
                : l10n.t(
                    'subjectDetail.minReadToast',
                    'Read actively for at least ${PointsQueueService.minChapterDwellSeconds}s to unlock +100 pts.',
                    params: {
                      'secs': '${PointsQueueService.minChapterDwellSeconds}',
                    },
                  ),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dwellTimer?.cancel();
    _topicController.dispose();
    super.dispose();
  }

  Future<void> _saveProgress({
    required int completed,
    required int total,
    required String fallbackTopic,
  }) async {
    final l10n = context.readL10n;
    setState(() => _saving = true);
    try {
      final topic = _topicController.text.trim().isNotEmpty
          ? _topicController.text.trim()
          : fallbackTopic;
      await context.read<FirestoreService>().saveSubjectProgress(
            uid: widget.uid,
            subjectId: widget.subject.id,
            completedChapters: completed,
            totalChapters: total,
            lastTopic: topic,
          );
      if (mounted) {
        final subjectName = AppStrings.subjectName(
          widget.subject.id,
          l10n.languageCode,
          widget.subject.name,
        );
        setState(() => _draftCompleted = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.t(
                'subjectDetail.progressSaved',
                '$subjectName progress saved.',
                params: {'subject': subjectName},
              ),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.t('subjectDetail.saveError', 'Could not save progress.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firestore = context.read<FirestoreService>();
    final l10n = context.l10n;
    final subject = widget.subject;
    final subjectName = AppStrings.subjectName(
      subject.id,
      l10n.languageCode,
      subject.name,
    );
    final subjectTagline = AppStrings.subjectTagline(
      subject.id,
      l10n.languageCode,
      subject.tagline,
    );
    final accent = context.isDark
        ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
        : subject.accentColor;

    final dwellRatio = (_activeDwellSeconds /
            PointsQueueService.defaultChapterTargetSeconds)
        .clamp(0.0, 1.0);
    final canClaimChapter = !_chapterAlreadyClaimed &&
        dwellRatio >= PointsQueueService.minChapterDwellRatio &&
        _activeDwellSeconds >= PointsQueueService.minChapterDwellSeconds;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: StreamBuilder<Map<String, SubjectProgress>>(
            stream: firestore.streamSubjectProgress(widget.uid),
            builder: (context, snapshot) {
              final progress = snapshot.data?[subject.id];
              final total = progress?.totalChapters ?? subject.totalChapters;
              final completed =
                  _draftCompleted ?? progress?.completedChapters ?? 0;
              final ratio =
                  total <= 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
              final currentTopic = (progress?.lastTopic.isNotEmpty ?? false)
                  ? progress!.lastTopic
                  : subject.focusAreas.first;

              if (_topicController.text.isEmpty &&
                  (progress?.lastTopic.isNotEmpty ?? false)) {
                _topicController.text = progress!.lastTopic;
              }

              return ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(CupertinoIcons.chevron_back),
                      ),
                      Expanded(
                        child: Text(
                          subjectName,
                          style: context.textStyles.titleLarge,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => NotesScreen(
                                uid: widget.uid,
                                initialSubjectId: subject.id,
                              ),
                            ),
                          );
                        },
                        icon: Icon(
                          CupertinoIcons.square_pencil,
                          size: 16,
                          color: accent,
                        ),
                        label: Text(
                          l10n.t('study.notes', 'Notes'),
                          style: TextStyle(color: accent),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Active dwell +100 pts card
                  GlassSurface(
                    borderRadius: 22,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              CupertinoIcons.rosette,
                              size: 18,
                              color: _chapterAlreadyClaimed
                                  ? context.glass.success
                                  : const Color(0xFFF59E0B),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _chapterAlreadyClaimed
                                    ? l10n.t(
                                        'subjectDetail.claimedTitle',
                                        'Chapter +100 pts Claimed',
                                      )
                                    : l10n.t(
                                        'subjectDetail.timerTitle',
                                        'Active Study Timer ($_activeDwellSeconds/${PointsQueueService.defaultChapterTargetSeconds}s)',
                                        params: {
                                          'secs': '$_activeDwellSeconds',
                                          'target':
                                              '${PointsQueueService.defaultChapterTargetSeconds}',
                                        },
                                      ),
                                style: context.textStyles.titleSmall,
                              ),
                            ),
                            Text(
                              '${(dwellRatio * 100).round()}%',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: canClaimChapter || _chapterAlreadyClaimed
                                    ? context.glass.success
                                    : accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: _chapterAlreadyClaimed ? 1.0 : dwellRatio,
                            minHeight: 6,
                            backgroundColor: context.glass.cardMuted,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              canClaimChapter || _chapterAlreadyClaimed
                                  ? context.glass.success
                                  : accent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _chapterAlreadyClaimed
                                    ? l10n.t(
                                        'subjectDetail.claimedSub',
                                        'Verified · Already claimed for this chapter.',
                                      )
                                    : canClaimChapter
                                        ? l10n.t(
                                            'subjectDetail.readySub',
                                            'Active reading goal met! Claim your reward.',
                                          )
                                        : l10n.t(
                                            'subjectDetail.waitingSub',
                                            'Stay active for at least ${PointsQueueService.minChapterDwellSeconds}s to unlock +100 pts.',
                                            params: {
                                              'secs':
                                                  '${PointsQueueService.minChapterDwellSeconds}',
                                            },
                                          ),
                                style: context.textStyles.labelSmall,
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton(
                              onPressed:
                                  canClaimChapter ? _claimChapterPoints : null,
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: context.glass.success,
                              ),
                              child: Text(
                                _chapterAlreadyClaimed
                                    ? l10n.t(
                                        'subjectDetail.claimedBtn',
                                        'Claimed',
                                      )
                                    : '+100 pts',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  GlassSurface(
                    borderRadius: 26,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: subject.accentColor.withValues(
                                  alpha: context.isDark ? 0.22 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(subject.icon, size: 24, color: accent),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    subjectName,
                                    style: context.textStyles.headlineMedium,
                                  ),
                                  Text(
                                    subjectTagline,
                                    style: context.textStyles.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Text(
                              l10n.t(
                                'subjectDetail.chaptersDoneLabel',
                                'Chapters Completed',
                              ),
                              style: context.textStyles.labelMedium,
                            ),
                            const Spacer(),
                            Text(
                              '${(ratio * 100).round()}%',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 7,
                            backgroundColor: context.glass.cardMuted,
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            IconButton.filledTonal(
                              onPressed: completed > 0
                                  ? () => setState(
                                        () => _draftCompleted = completed - 1,
                                      )
                                  : null,
                              icon: const Icon(CupertinoIcons.minus, size: 18),
                            ),
                            Expanded(
                              child: Center(
                                child: Text(
                                  l10n.t(
                                    'subjectDetail.chaptersRatio',
                                    '$completed / $total chapters',
                                    params: {
                                      'done': '$completed',
                                      'total': '$total',
                                    },
                                  ),
                                  style: context.textStyles.titleMedium,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              onPressed: completed < total
                                  ? () => setState(
                                        () => _draftCompleted = completed + 1,
                                      )
                                  : null,
                              icon: const Icon(CupertinoIcons.plus, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _topicController,
                          decoration: InputDecoration(
                            labelText: l10n.t(
                              'subjectDetail.topicLabel',
                              'Current chapter or topic',
                            ),
                            hintText: currentTopic,
                            prefixIcon: const Icon(
                              CupertinoIcons.bookmark,
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        PrimaryButton(
                          label: l10n.t(
                            'subjectDetail.saveProgress',
                            'Save Progress',
                          ),
                          isLoading: _saving,
                          backgroundColor: subject.accentColor,
                          onPressed: () => _saveProgress(
                            completed: completed,
                            total: total,
                            fallbackTopic: currentTopic,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    l10n.t('subjectDetail.coreAreas', 'Core Syllabus Areas'),
                    style: context.textStyles.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  ElevatedSurfaceCard(
                    borderRadius: 22,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Column(
                      children: List.generate(subject.focusAreas.length, (i) {
                        // Fixed syllabus topic titles stay unchanged across modes
                        final area = subject.focusAreas[i];
                        return Column(
                          children: [
                            Material(
                              type: MaterialType.transparency,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                leading: CircleAvatar(
                                  radius: 14,
                                  backgroundColor: subject.accentColor
                                      .withValues(alpha: 0.12),
                                  child: Text(
                                    '${i + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  area,
                                  style: context.textStyles.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                onTap: () {
                                  _topicController.text = area;
                                  _activeChapterKey = area;
                                  _activeDwellSeconds = 0;
                                  _checkClaimed();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        l10n.t(
                                          'subjectDetail.selectedChapter',
                                          'Selected chapter: $area',
                                          params: {'area': area},
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            if (i < subject.focusAreas.length - 1)
                              const Divider(),
                          ],
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    l10n.t('subjectDetail.resources', 'Subject Resources'),
                    style: context.textStyles.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  StreamBuilder<List<StudyResource>>(
                    stream: firestore.streamResources(subjectId: subject.id),
                    builder: (context, resSnap) {
                      final resources = resSnap.data ?? const [];
                      if (resources.isEmpty) {
                        return ElevatedSurfaceCard(
                          borderRadius: 20,
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            l10n.t(
                              'subjectDetail.noResources',
                              'No $subjectName resources uploaded yet.',
                              params: {'subject': subjectName},
                            ),
                            style: context.textStyles.bodySmall,
                          ),
                        );
                      }
                      return Column(
                        children: resources.map((r) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ElevatedSurfaceCard(
                              borderRadius: 18,
                              padding: const EdgeInsets.all(15),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        r.type,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: accent,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        r.durationLabel,
                                        style: context.textStyles.labelSmall,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    r.title,
                                    style: context.textStyles.titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    r.subtitle,
                                    style: context.textStyles.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
