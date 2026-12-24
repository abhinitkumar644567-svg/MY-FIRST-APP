import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../../models/leaderboard_models.dart';
import '../../../models/user_profile.dart';
import '../../../services/firestore_service.dart';
import '../../../services/points_queue_service.dart';

/// Single-page Leaderboard & Points screen opened from Profile:
/// - Top 3 Podium
/// - Top 10 List
/// - Pinned "My Rank" card (avatar, name, short info, rank & score)
/// - Symmetric visibility tier selector (Full / Minimal / Hidden) backed by Firestore rules
/// - Offline-first queue indicator with one-tap batch sync
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key, required this.profile});

  final UserProfile profile;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  final _queue = const PointsQueueService();

  LeaderboardVisibility _visibility = LeaderboardVisibility.full;
  LocalPointsTotals _localTotals = const LocalPointsTotals();
  int _pendingCount = 0;
  bool _syncing = false;
  Stream<List<LeaderboardEntry>>? _lbStream;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final vis = await _queue.loadVisibility(widget.profile.uid);
    final totals = await _queue.loadLocalTotals(widget.profile.uid);
    final pending = await _queue.getPendingCount(widget.profile.uid);
    if (!mounted) return;
    setState(() {
      _visibility = vis;
      _localTotals = totals;
      _pendingCount = pending;
      _lbStream = context.read<FirestoreService>().streamLeaderboard(
            visibilityTier: vis,
            myUid: widget.profile.uid,
          );
    });
    await _syncNow(silent: true);
  }

  Future<void> _syncNow({bool silent = false}) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final firestore = context.read<FirestoreService>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final synced = await _queue.flushQueue(
        profile: widget.profile,
        firestore: firestore,
        visibilityOverride: _visibility,
      );
      final pending = await _queue.getPendingCount(widget.profile.uid);
      final totals = await _queue.loadLocalTotals(widget.profile.uid);
      if (mounted) {
        setState(() {
          _pendingCount = pending;
          _localTotals = totals;
        });
      }
      if (!silent && mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              synced > 0
                  ? 'Synced $synced point event(s) to Leaderboard.'
                  : 'Leaderboard is up to date.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!silent && mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Offline — points queued safely ($e).')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _changeVisibility(LeaderboardVisibility next) async {
    if (next == _visibility) return;
    await _queue.saveVisibility(widget.profile.uid, next);
    if (!mounted) return;
    setState(() {
      _visibility = next;
      _lbStream = context.read<FirestoreService>().streamLeaderboard(
            visibilityTier: next,
            myUid: widget.profile.uid,
          );
    });
    await _syncNow(silent: true);
  }

  void _openVisibilitySheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Symmetric Visibility Tier',
              style: sheetCtx.textStyles.headlineMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'You only see the same level of detail you choose to share — enforced by Firestore Security Rules.',
              style: sheetCtx.textStyles.bodySmall,
            ),
            const SizedBox(height: 14),
            ...LeaderboardVisibility.values.map((tier) {
              final selected = tier == _visibility;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: selected
                          ? sheetCtx.colors.primary
                          : sheetCtx.glass.cardBorder,
                    ),
                  ),
                  tileColor: selected
                      ? sheetCtx.glass.accentSoft
                      : sheetCtx.glass.cardSurface,
                  leading: Icon(
                    tier == LeaderboardVisibility.full
                        ? CupertinoIcons.eye_fill
                        : tier == LeaderboardVisibility.minimal
                            ? CupertinoIcons.person_crop_circle
                            : CupertinoIcons.eye_slash_fill,
                    color: selected
                        ? sheetCtx.colors.primary
                        : sheetCtx.glass.textSecondary,
                  ),
                  title: Text(
                    tier.label,
                    style: sheetCtx.textStyles.titleSmall,
                  ),
                  subtitle: Text(
                    tier.description,
                    style: sheetCtx.textStyles.bodySmall,
                  ),
                  trailing: selected
                      ? Icon(
                          Icons.check_circle,
                          color: sheetCtx.colors.primary,
                        )
                      : null,
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _changeVisibility(tier);
                  },
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(CupertinoIcons.chevron_back),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Leaderboard',
                            style: context.textStyles.headlineMedium,
                          ),
                          Text(
                            'Tier: ${_visibility.label} · ${_pendingCount > 0 ? "$_pendingCount pending sync" : "Synced"}',
                            style: context.textStyles.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Visibility tier',
                      onPressed: _openVisibilitySheet,
                      icon: Icon(
                        CupertinoIcons.eye_fill,
                        size: 20,
                        color: context.colors.primary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sync queued points',
                      onPressed: _syncing ? null : () => _syncNow(),
                      icon: _syncing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(CupertinoIcons.arrow_2_circlepath),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _lbStream == null
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : StreamBuilder<List<LeaderboardEntry>>(
                        stream: _lbStream,
                        builder: (context, snapshot) {
                          final entries = snapshot.data ?? const [];
                          final top3 = entries.take(3).toList();
                          final rest = entries.length > 3
                              ? entries.sublist(3, entries.length.clamp(3, 10))
                              : const <LeaderboardEntry>[];
                          final myIdx = entries.indexWhere(
                            (e) => e.uid == widget.profile.uid,
                          );
                          final myEntry = myIdx >= 0 ? entries[myIdx] : null;
                          final myRank = myIdx >= 0 ? myIdx + 1 : null;
                          final displayScore = myEntry != null &&
                                  myEntry.totalPoints >=
                                      _localTotals.totalPoints
                              ? myEntry.totalPoints
                              : _localTotals.totalPoints;

                          return Column(
                            children: [
                              Expanded(
                                child: ListView(
                                  physics: const BouncingScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    10,
                                    20,
                                    16,
                                  ),
                                  children: [
                                    // Scoring rules pill
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.glass.accentSoft,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        '+1 Math Q  ·  +10 Note Done  ·  +100 Chapter (≥60% active dwell)',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: context.colors.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    if (top3.isNotEmpty) ...[
                                      _TopThreePodium(
                                        entries: top3,
                                        myUid: widget.profile.uid,
                                      ),
                                      const SizedBox(height: 18),
                                    ] else
                                      ElevatedSurfaceCard(
                                        borderRadius: 22,
                                        padding: const EdgeInsets.all(22),
                                        child: Text(
                                          _visibility ==
                                                  LeaderboardVisibility.hidden
                                              ? 'Hidden mode active: only your own score is visible.'
                                              : 'No rankings yet in the "${_visibility.label}" tier. Complete a Quick Math Test or study session to appear first!',
                                          textAlign: TextAlign.center,
                                          style: context.textStyles.bodySmall,
                                        ),
                                      ),
                                    if (rest.isNotEmpty) ...[
                                      Text(
                                        'Top 10 Standings',
                                        style: context.textStyles.titleMedium,
                                      ),
                                      const SizedBox(height: 10),
                                      ...List.generate(rest.length, (i) {
                                        final entry = rest[i];
                                        final rank = i + 4;
                                        final isMe =
                                            entry.uid == widget.profile.uid;
                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 10),
                                          child: ElevatedSurfaceCard(
                                            borderRadius: 18,
                                            padding: const EdgeInsets.all(12),
                                            borderColor: isMe
                                                ? context.colors.primary
                                                : null,
                                            child: Row(
                                              children: [
                                                SizedBox(
                                                  width: 28,
                                                  child: Text(
                                                    '#$rank',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: context
                                                          .glass.textSecondary,
                                                    ),
                                                  ),
                                                ),
                                                UserAvatar(
                                                  name: entry.displayName,
                                                  avatarId: entry.avatarId,
                                                  imageUrl: entry.profileImage,
                                                  size: 40,
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        entry.displayName,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: context
                                                            .textStyles
                                                            .titleSmall,
                                                      ),
                                                      if (entry
                                                          .shortInfo.isNotEmpty)
                                                        Text(
                                                          entry.shortInfo,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: context
                                                              .textStyles
                                                              .labelSmall,
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                Text(
                                                  '${entry.totalPoints} pts',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    color:
                                                        context.colors.primary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }),
                                    ],
                                  ],
                                ),
                              ),
                              // Pinned "My Rank" card
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  6,
                                  16,
                                  14,
                                ),
                                child: GlassSurface(
                                  borderRadius: 24,
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: context.colors.primary,
                                          borderRadius:
                                              BorderRadius.circular(13),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          myRank != null ? '#$myRank' : '—',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      UserAvatar(
                                        name: widget.profile.fullName,
                                        avatarId: widget.profile.avatarId,
                                        imageUrl: widget.profile.profileImage,
                                        size: 42,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${widget.profile.firstName} (You)',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: context
                                                  .textStyles.titleSmall
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              _visibility ==
                                                      LeaderboardVisibility.full
                                                  ? widget
                                                      .profile.shortAcademicInfo
                                                  : 'Tier: ${_visibility.label}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  context.textStyles.labelSmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '$displayScore pts',
                                            style: context.textStyles.titleSmall
                                                ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                              color: context.colors.primary,
                                            ),
                                          ),
                                          Text(
                                            'My Rank',
                                            style:
                                                context.textStyles.labelSmall,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopThreePodium extends StatelessWidget {
  const _TopThreePodium({required this.entries, required this.myUid});

  final List<LeaderboardEntry> entries;
  final String myUid;

  @override
  Widget build(BuildContext context) {
    final first = entries.isNotEmpty ? entries[0] : null;
    final second = entries.length > 1 ? entries[1] : null;
    final third = entries.length > 2 ? entries[2] : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: second != null
              ? _PodiumCard(
                  entry: second,
                  rank: 2,
                  color: const Color(0xFF94A3B8),
                  height: 146,
                  isMe: second.uid == myUid,
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: first != null
              ? _PodiumCard(
                  entry: first,
                  rank: 1,
                  color: const Color(0xFFF59E0B),
                  height: 174,
                  isMe: first.uid == myUid,
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: third != null
              ? _PodiumCard(
                  entry: third,
                  rank: 3,
                  color: const Color(0xFFD97706),
                  height: 136,
                  isMe: third.uid == myUid,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _PodiumCard extends StatelessWidget {
  const _PodiumCard({
    required this.entry,
    required this.rank,
    required this.color,
    required this.height,
    required this.isMe,
  });

  final LeaderboardEntry entry;
  final int rank;
  final Color color;
  final double height;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: context.glass.cardSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isMe ? context.colors.primary : color.withValues(alpha: 0.55),
          width: isMe ? 2.0 : 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            rank == 1
                ? '🥇 #1'
                : rank == 2
                    ? '🥈 #2'
                    : '🥉 #3',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          UserAvatar(
            name: entry.displayName,
            avatarId: entry.avatarId,
            imageUrl: entry.profileImage,
            size: rank == 1 ? 52 : 42,
            borderColor: color,
            borderWidth: 2,
          ),
          const SizedBox(height: 6),
          Text(
            entry.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.textStyles.titleSmall?.copyWith(fontSize: 12.5),
          ),
          if (entry.shortInfo.isNotEmpty)
            Text(
              entry.shortInfo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.labelSmall?.copyWith(fontSize: 10),
            ),
          const Spacer(),
          Text(
            '${entry.totalPoints} pts',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: context.colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}
