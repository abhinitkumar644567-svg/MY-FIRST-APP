import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_subjects.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../../models/app_update_info.dart';
import '../../../models/study_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/app_update_service.dart';
import '../../../services/firestore_service.dart';
import '../../../services/local_prefs_service.dart';
import '../../../services/push_notification_service.dart';
import '../../study/screens/notes_screen.dart';
import '../../study/screens/subject_detail_screen.dart';
import '../../tests/screens/quick_math_test_screen.dart';
import '../../tests/screens/test_detail_screen.dart';
import '../../tests/screens/tests_screen.dart';
import '../widgets/empty_hub_animation.dart';
import '../widgets/feed_sections.dart';
import '../widgets/home_header.dart';
import '../widgets/learning_sections.dart';
import '../widgets/quick_access_grid.dart';
import '../widgets/update_banner_card.dart';
import '../widgets/welcome_banner.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.profile,
    required this.onNavigateTab,
  });

  final UserProfile profile;
  final ValueChanged<int> onNavigateTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _prefs = const LocalPrefsService();
  final _updateService = AppUpdateService();
  final _scrollController = ScrollController(keepScrollOffset: true);

  late Stream<Map<String, SubjectProgress>> _progressStream;
  late Stream<List<AnnouncementItem>> _announcementsStream;
  late Stream<List<OnlineTest>> _testsStream;
  late Stream<List<ActivityItem>> _activityStream;
  late Stream<List<StudyResource>> _resourcesStream;
  String? _streamsUid;
  String? _streamsTrackKey;

  DateTime? _notificationsSeenAt;
  AppUpdateInfo? _availableUpdate;
  int? _promptedUpdateCode;
  UpdateProgress _updateProgress =
      const UpdateProgress(stage: UpdateInstallStage.idle);

  void _initStreams(UserProfile profile) {
    final trackKey = profile.normalizedTrackKey;
    if (_streamsUid == profile.uid && _streamsTrackKey == trackKey) return;
    final firestore = context.read<FirestoreService>();
    if (_streamsUid != profile.uid) {
      _streamsUid = profile.uid;
      _progressStream = firestore.streamSubjectProgress(profile.uid);
      _announcementsStream = firestore.streamAnnouncements();
      _activityStream = firestore.streamActivity(profile.uid);
    }
    _streamsTrackKey = trackKey;
    _testsStream = firestore.streamTests(track: trackKey);
    _resourcesStream = firestore.streamResources(track: trackKey);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initStreams(widget.profile);
    _loadSeenTimestamp();
    // Always bypass stale resume cooldown on cold app entry / Home load.
    _checkForAppUpdate(force: true);
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.uid != widget.profile.uid ||
        oldWidget.profile.normalizedTrackKey !=
            widget.profile.normalizedTrackKey) {
      _initStreams(widget.profile);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    _updateService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkForAppUpdate(force: false);
    }
  }

  Future<void> _checkForAppUpdate({bool force = false}) async {
    final result = await _updateService.checkForUpdateDetailed(force: force);
    if (!mounted) return;
    if (result.hasUpdate && result.info != null) {
      final info = result.info!;
      final shouldPromptDialog = _promptedUpdateCode != info.versionCode;
      setState(() {
        _availableUpdate = info;
        _updateProgress = const UpdateProgress(stage: UpdateInstallStage.idle);
      });
      if (shouldPromptDialog) {
        _promptedUpdateCode = info.versionCode;
        try {
          unawaited(context.read<PushNotificationService>().notifyAppUpdate(info));
        } on ProviderNotFoundException {
          // Safe no-op in isolated widget tests without PushNotificationService.
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _availableUpdate?.versionCode != info.versionCode) {
            return;
          }
          UpdateDialog.show(
            context: context,
            info: info,
            onStartUpdate: (onProgress) async {
              await _updateService.downloadVerifyAndInstall(
                info: info,
                onProgress: (p) {
                  onProgress(p);
                  if (mounted) setState(() => _updateProgress = p);
                },
              );
            },
            onDismiss: _dismissUpdate,
            onOpenPermissionSettings: () =>
                _updateService.openInstallPermissionSettings(),
          );
        });
      }
    } else if (result.status == UpdateCheckStatus.upToDate &&
        _availableUpdate != null) {
      setState(() => _availableUpdate = null);
    }
  }

  Future<void> _startInAppUpdate() async {
    final info = _availableUpdate;
    if (info == null) return;
    await _updateService.downloadVerifyAndInstall(
      info: info,
      onProgress: (p) {
        if (mounted) setState(() => _updateProgress = p);
      },
    );
  }

  Future<void> _dismissUpdate() async {
    final info = _availableUpdate;
    if (info == null || info.forceUpdate) return;
    await _updateService.dismissVersion(info.versionCode);
    if (mounted) {
      setState(() {
        _availableUpdate = null;
        _updateProgress =
            const UpdateProgress(stage: UpdateInstallStage.idle);
      });
    }
  }

  Future<void> _loadSeenTimestamp() async {
    final seen = await _prefs.getNotificationsSeenAt();
    if (mounted) setState(() => _notificationsSeenAt = seen);
  }

  Future<void> _openAnnouncementsSheet(
    List<AnnouncementItem> announcements,
  ) async {
    await _prefs.markNotificationsSeen();
    if (mounted) setState(() => _notificationsSeenAt = DateTime.now());
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          minChildSize: 0.35,
          builder: (_, controller) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sheetContext.t('home.announcements', 'Announcements'),
                    style: sheetContext.textStyles.headlineMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sheetContext.t(
                      'home.announcementsSub',
                      'Latest notices from AARTAV.',
                    ),
                    style: sheetContext.textStyles.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: announcements.isEmpty
                        ? Center(
                            child: Text(
                              sheetContext.t(
                                'home.noAnnouncements',
                                'No announcements right now.',
                              ),
                              style: sheetContext.textStyles.bodyMedium,
                            ),
                          )
                        : ListView.separated(
                            controller: controller,
                            itemCount: announcements.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final item = announcements[index];
                              return ElevatedSurfaceCard(
                                borderRadius: 18,
                                padding: const EdgeInsets.all(15),
                                showShadow: false,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          item.category,
                                          style: sheetContext
                                              .textStyles.labelSmall
                                              ?.copyWith(
                                            color: sheetContext.colors.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          DateFormat('MMM d, y')
                                              .format(item.publishedAt),
                                          style: sheetContext
                                              .textStyles.labelSmall,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      item.title,
                                      style: sheetContext.textStyles.titleSmall,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      item.body,
                                      style: sheetContext.textStyles.bodySmall,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openResourceSheet(StudyResource resource) {
    final subject = AppSubjects.byId(resource.subjectId);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(22, 6, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: subject.accentColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '${subject.name} · ${resource.type}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: subject.accentColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${resource.durationLabel} · ${resource.level}',
                    style: sheetContext.textStyles.labelSmall,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                resource.title,
                style: sheetContext.textStyles.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                resource.summary?.isNotEmpty == true
                    ? resource.summary!
                    : resource.subtitle,
                style: sheetContext.textStyles.bodyMedium,
              ),
              if (resource.url?.isNotEmpty ?? false) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: sheetContext.glass.cardMuted,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.link,
                        size: 16,
                        color: sheetContext.colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          resource.url!,
                          style: sheetContext.textStyles.bodySmall?.copyWith(
                            color: sheetContext.colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _openSubject(SubjectDefinition subject) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubjectDetailScreen(
          uid: widget.profile.uid,
          subject: subject,
        ),
      ),
    );
  }

  void _openNotes() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotesScreen(uid: widget.profile.uid),
      ),
    );
  }

  void _openQuickMathTest() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => QuickMathTestScreen(profile: widget.profile),
      ),
    );
  }

  Widget _buildQuickMathTestButton({bool compact = false}) {
    return PressScale(
      onTap: _openQuickMathTest,
      enableHaptics: true,
      child: ElevatedSurfaceCard(
        borderRadius: compact ? 18 : 22,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 16,
          vertical: compact ? 10 : 14,
        ),
        child: Row(
          children: [
            Container(
              width: compact ? 34 : 40,
              height: compact ? 34 : 40,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0EA5E9), Color(0xFF14B8A6)],
                ),
                borderRadius: BorderRadius.circular(compact ? 11 : 13),
              ),
              child: Icon(
                CupertinoIcons.number_square_fill,
                size: compact ? 17 : 20,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.t('home.quickMathTest', 'Quick Math Test'),
                    style: context.textStyles.titleSmall?.copyWith(
                      fontSize: compact ? 13.5 : 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    context.t(
                      'home.quickMathTestSub',
                      'Fast mental math practice',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textStyles.bodySmall?.copyWith(
                      fontSize: compact ? 11 : 12,
                    ),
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

  void _openTest(OnlineTest test) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TestDetailScreen(
          uid: widget.profile.uid,
          test: test,
        ),
      ),
    );
  }

  void _openTestsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (pageCtx) => Scaffold(
          backgroundColor: Colors.transparent,
          body: AmbientBackdrop(
            child: Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8, top: 4),
                      child: IconButton(
                        onPressed: () => Navigator.of(pageCtx).pop(),
                        icon: const Icon(CupertinoIcons.chevron_back),
                      ),
                    ),
                  ),
                ),
                Expanded(child: TestsScreen(profile: widget.profile)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomClearance =
        MediaQuery.paddingOf(context).bottom + AppConstants.bottomNavContentClearance;

    return StreamBuilder<Map<String, SubjectProgress>>(
      stream: _progressStream,
      builder: (context, progressSnap) {
        final progressMap = progressSnap.data ?? const {};
        var totalCompleted = 0;
        var totalChapters = 0;
        for (final subject in AppSubjects.all) {
          final p = progressMap[subject.id];
          totalCompleted += p?.completedChapters ?? 0;
          totalChapters += p?.totalChapters ?? subject.totalChapters;
        }
        final overallRatio =
            totalChapters == 0 ? 0.0 : totalCompleted / totalChapters;

        return StreamBuilder<List<AnnouncementItem>>(
          stream: _announcementsStream,
          builder: (context, announceSnap) {
            final announcements = announceSnap.data ?? const [];
            final hasUnread = announcements.any(
              (a) =>
                  _notificationsSeenAt == null ||
                  a.publishedAt.isAfter(_notificationsSeenAt!),
            );

            return StreamBuilder<List<OnlineTest>>(
              stream: _testsStream,
              builder: (context, testsSnap) {
                final tests = testsSnap.data ?? const [];

                return StreamBuilder<List<ActivityItem>>(
                  stream: _activityStream,
                  builder: (context, activitySnap) {
                    final activity = activitySnap.data ?? const [];

                    return StreamBuilder<List<StudyResource>>(
                      stream: _resourcesStream,
                      builder: (context, resSnap) {
                        final resources = resSnap.data ?? const [];

                        final hasAnyContent = progressMap.isNotEmpty ||
                            tests.isNotEmpty ||
                            activity.isNotEmpty ||
                            announcements.isNotEmpty ||
                            resources.isNotEmpty;

                        // Non-scrollable sleek viewport while no dynamic content exists
                        if (!hasAnyContent) {
                          return SafeArea(
                            bottom: false,
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: AppConstants.maxContentWidth,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    20,
                                    12,
                                    20,
                                    bottomClearance - 4,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      HomeHeader(
                                        profile: widget.profile,
                                        hasUnreadNotifications: hasUnread,
                                        onNotificationsTap: () =>
                                            _openAnnouncementsSheet(
                                          announcements,
                                        ),
                                        onProfileTap: () =>
                                            widget.onNavigateTab(4),
                                      ),
                                      if (_availableUpdate != null) ...[
                                        const SizedBox(height: 10),
                                        UpdateBannerCard(
                                          info: _availableUpdate!,
                                          progress: _updateProgress,
                                          onUpdatePressed: _startInAppUpdate,
                                          onDismiss: _dismissUpdate,
                                          onOpenPermissionSettings: () =>
                                              _updateService
                                                  .openInstallPermissionSettings(),
                                        ),
                                      ],
                                      const SizedBox(height: 12),
                                      WelcomeBanner(
                                        profile: widget.profile,
                                        overallProgress: overallRatio,
                                        completedChapters: totalCompleted,
                                        totalChapters: totalChapters,
                                      ),
                                      const SizedBox(height: 12),
                                      QuickAccessGrid(
                                        compact: true,
                                        onTestsTap: _openTestsPage,
                                        onStudyTap: () =>
                                            widget.onNavigateTab(2),
                                        onNotesTap: _openNotes,
                                        onAiTap: () =>
                                            widget.onNavigateTab(3),
                                      ),
                                      const SizedBox(height: 10),
                                      _buildQuickMathTestButton(compact: true),
                                      const SizedBox(height: 10),
                                      Expanded(
                                        child: EmptyHubAnimation(
                                          onBrowseSubjects: () =>
                                              widget.onNavigateTab(2),
                                          onAskAi: () =>
                                              widget.onNavigateTab(3),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        // Full scrollable home feed once real content exists
                        final upcoming =
                            tests.where((t) => t.isUpcoming).toList();

                        return SafeArea(
                          bottom: false,
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: AppConstants.maxContentWidth,
                              ),
                              child: ListView(
                                key: const PageStorageKey('home_feed_scroll'),
                                controller: _scrollController,
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                                padding: EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  20,
                                  bottomClearance,
                                ),
                                children: [
                                  HomeHeader(
                                    profile: widget.profile,
                                    hasUnreadNotifications: hasUnread,
                                    onNotificationsTap: () =>
                                        _openAnnouncementsSheet(announcements),
                                    onProfileTap: () => widget.onNavigateTab(4),
                                  ),
                                  if (_availableUpdate != null) ...[
                                    const SizedBox(height: 12),
                                    UpdateBannerCard(
                                      info: _availableUpdate!,
                                      progress: _updateProgress,
                                      onUpdatePressed: _startInAppUpdate,
                                      onDismiss: _dismissUpdate,
                                      onOpenPermissionSettings: () =>
                                          _updateService
                                              .openInstallPermissionSettings(),
                                    ),
                                  ],
                                  const SizedBox(height: 18),
                                  WelcomeBanner(
                                    profile: widget.profile,
                                    overallProgress: overallRatio,
                                    completedChapters: totalCompleted,
                                    totalChapters: totalChapters,
                                  ),
                                  const SizedBox(height: 24),
                                  SectionHeader(
                                    title: context.t(
                                      'home.quickAccess',
                                      'Quick Access',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  QuickAccessGrid(
                                    onTestsTap: _openTestsPage,
                                    onStudyTap: () => widget.onNavigateTab(2),
                                    onNotesTap: _openNotes,
                                    onAiTap: () => widget.onNavigateTab(3),
                                  ),
                                  const SizedBox(height: 12),
                                  _buildQuickMathTestButton(),
                                  const SizedBox(height: 26),
                                  SectionHeader(
                                    title: context.t(
                                      'home.continueLearning',
                                      'Continue Studying',
                                    ),
                                    actionLabel: context.t(
                                      'home.studyHub',
                                      'Study Hub',
                                    ),
                                    onAction: () => widget.onNavigateTab(2),
                                  ),
                                  const SizedBox(height: 12),
                                  if (progressSnap.connectionState ==
                                      ConnectionState.waiting)
                                    const CardSkeleton(height: 126)
                                  else
                                    ContinueLearningSection(
                                      progressMap: progressMap,
                                      onSubjectTap: _openSubject,
                                    ),
                                  const SizedBox(height: 26),
                                  SectionHeader(
                                    title: context.t(
                                      'home.subjects',
                                      'Subjects',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  SubjectsGrid(
                                    progressMap: progressMap,
                                    onSubjectTap: _openSubject,
                                  ),
                                  if (tests.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    SectionHeader(
                                      title: context.t(
                                        'home.upcomingTests',
                                        'Upcoming Tests',
                                      ),
                                      actionLabel: context.t(
                                        'home.seeAll',
                                        'See all',
                                      ),
                                      onAction: _openTestsPage,
                                    ),
                                    const SizedBox(height: 12),
                                    UpcomingTestsSection(
                                      tests: upcoming.isNotEmpty
                                          ? upcoming
                                          : tests,
                                      onTestTap: _openTest,
                                      onViewAll: _openTestsPage,
                                    ),
                                  ],
                                  if (activity.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    SectionHeader(
                                      title: context.t(
                                        'home.recentActivity',
                                        'Recent Activity',
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    RecentActivitySection(items: activity),
                                  ],
                                  if (announcements.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    SectionHeader(
                                      title: context.t(
                                        'home.announcements',
                                        'Announcements',
                                      ),
                                      actionLabel: context.t(
                                        'home.viewAll',
                                        'View all',
                                      ),
                                      onAction: () => _openAnnouncementsSheet(
                                        announcements,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    AnnouncementsSection(
                                      announcements: announcements,
                                      onTap: () => _openAnnouncementsSheet(
                                        announcements,
                                      ),
                                    ),
                                  ],
                                  if (resources.isNotEmpty) ...[
                                    const SizedBox(height: 26),
                                    SectionHeader(
                                      title: context.t(
                                        'home.recommendedResources',
                                        'Recommended Study Resources',
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    RecommendedResourcesSection(
                                      resources: resources,
                                      onResourceTap: _openResourceSheet,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}
