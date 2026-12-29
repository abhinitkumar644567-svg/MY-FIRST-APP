import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/mock_test_models.dart';
import '../../../services/admin_access_service.dart';
import '../../../services/cuet_mock_test_repository.dart';
import '../../../services/points_queue_service.dart';
import 'mock_test_runner_screen.dart';

Color _parseHexColor(String hex, Color fallback) {
  final clean = hex.trim().replaceFirst('#', '');
  if (clean.length == 6) {
    final parsed = int.tryParse('FF$clean', radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return fallback;
}

IconData _iconForKey(String key) => switch (key) {
      'text' => CupertinoIcons.textformat,
      'compass' => CupertinoIcons.compass,
      'bolt' => CupertinoIcons.bolt_fill,
      'flask' => CupertinoIcons.lab_flask_solid,
      'function' => CupertinoIcons.function,
      'leaf' => CupertinoIcons.leaf_arrow_circlepath,
      _ => CupertinoIcons.book_fill,
    };

/// `Study -> CUET टेस्ट` hub showing 6 editable subject cards and daily mock
/// test progress. Contains zero hardcoded questions or answers.
class CuetHubScreen extends StatefulWidget {
  const CuetHubScreen({
    super.key,
    required this.uid,
    this.repository,
    this.pointsQueue = const PointsQueueService(),
    this.adminAccessService,
  });

  final String uid;
  final CuetMockTestRepository? repository;
  final PointsQueueService pointsQueue;
  final AdminAccessService? adminAccessService;

  @override
  State<CuetHubScreen> createState() => _CuetHubScreenState();
}

class _CuetHubScreenState extends State<CuetHubScreen> {
  late final CuetMockTestRepository _repo;
  late final AdminAccessService _adminAccess;
  AdminRoleProvider? _adminProvider;
  StreamSubscription<List<CuetSubjectConfig>>? _subjectsSub;
  final Map<String, StreamSubscription<List<CuetTestSlot>>> _slotSubs = {};
  List<CuetSubjectConfig> _subjects = CuetSubjectConfig.defaults;
  final Map<String, int> _filledCounts = {};
  DailyActivityLog? _todayLog;
  bool _loading = true;
  bool _canUploadTests = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? CuetMockTestRepository();
    _adminAccess = widget.adminAccessService ?? AdminAccessService.instance;
    if (widget.adminAccessService == null) {
      try {
        _adminProvider = context.read<AdminRoleProvider>();
        _canUploadTests = _adminProvider!.canUploadTests;
        _adminProvider!.addListener(_syncFromAdminProvider);
      } on ProviderNotFoundException {
        _adminProvider = null;
      }
    }
    _subscribeSubjects();
    unawaited(_loadData());
  }

  void _syncFromAdminProvider() {
    final p = _adminProvider;
    if (p == null || !mounted) return;
    final next = p.canUploadTests;
    if (next != _canUploadTests) {
      setState(() => _canUploadTests = next);
      _resubscribeSlotCounts(_subjects);
    }
  }

  void _subscribeSubjects() {
    _subjectsSub?.cancel();
    _subjectsSub = _repo.streamSubjects(widget.uid).listen(
      (subjects) {
        if (!mounted) return;
        setState(() {
          _subjects = subjects;
          _loading = false;
        });
        _resubscribeSlotCounts(subjects);
      },
      onError: (_) {
        if (mounted) setState(() => _loading = false);
      },
    );
  }

  void _resubscribeSlotCounts(List<CuetSubjectConfig> subjects) {
    final validIds = subjects.map((s) => s.id).toSet();
    final stale = _slotSubs.keys.where((id) => !validIds.contains(id)).toList();
    for (final id in stale) {
      _slotSubs.remove(id)?.cancel();
      _filledCounts.remove(id);
    }
    for (final sub in subjects) {
      _slotSubs.remove(sub.id)?.cancel();
      _slotSubs[sub.id] = _repo
          .streamSlots(
            uid: widget.uid,
            subject: sub,
            includeDrafts: _canUploadTests,
          )
          .listen(
            (slots) {
              if (!mounted) return;
              final count = slots.where((s) => s.hasTest).length;
              if (_filledCounts[sub.id] != count) {
                setState(() => _filledCounts[sub.id] = count);
              }
            },
            onError: (_) {},
          );
    }
  }

  @override
  void dispose() {
    _adminProvider?.removeListener(_syncFromAdminProvider);
    _subjectsSub?.cancel();
    for (final sub in _slotSubs.values) {
      sub.cancel();
    }
    _slotSubs.clear();
    super.dispose();
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    if (_adminProvider != null && forceRefresh) {
      _adminProvider!.refresh();
    } else if (_adminProvider == null) {
      final canUpload = await _adminAccess.canUploadTests(
        uidOverride: widget.uid,
        forceRefresh: forceRefresh,
      );
      if (mounted && canUpload != _canUploadTests) {
        setState(() => _canUploadTests = canUpload);
      }
    }
    final subjects = await _repo.loadSubjects(widget.uid);
    final counts = <String, int>{};
    await Future.wait(
      subjects.map((sub) async {
        final slots = await _repo.loadSlots(
          uid: widget.uid,
          subject: sub,
          includeDrafts: _canUploadTests,
        );
        counts[sub.id] = slots.where((s) => s.hasTest).length;
      }),
    );
    final today = await widget.pointsQueue.loadTodayTrack(widget.uid);
    if (!mounted) return;
    setState(() {
      _subjects = subjects;
      _filledCounts
        ..clear()
        ..addAll(counts);
      _todayLog = today;
      _loading = false;
    });
    if (forceRefresh) {
      _resubscribeSlotCounts(subjects);
    }
  }

  Future<void> _editSubject(CuetSubjectConfig subject) async {
    if (!_canUploadTests) {
      AppNotifier.showOnce(
        context,
        key: 'cuet_admin_only',
        duration: AppNotifier.actionDuration,
        message: AdminAccessService.testUploadRestrictedMessageHi,
      );
      return;
    }
    final nameCtrl = TextEditingController(text: subject.name);
    final descCtrl = TextEditingController(text: subject.description);
    var slotCount = subject.clampedSlotCount;

    final saved = await showModalBottomSheet<CuetSubjectConfig>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Edit Subject Card',
                style: sheetCtx.textStyles.headlineMedium,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Subject Name',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Short Subtitle',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Test Slots',
                    style: sheetCtx.textStyles.titleSmall,
                  ),
                  const Spacer(),
                  Text(
                    '$slotCount slots',
                    style: sheetCtx.textStyles.titleSmall?.copyWith(
                      color: sheetCtx.colors.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                value: slotCount.toDouble(),
                min: CuetSubjectConfig.minSlots.toDouble(),
                max: CuetSubjectConfig.maxSlots.toDouble(),
                divisions: CuetSubjectConfig.maxSlots - CuetSubjectConfig.minSlots,
                label: '$slotCount',
                onChanged: (v) => setSheetState(() => slotCount = v.round()),
              ),
              const SizedBox(height: 10),
              PrimaryButton(
                label: 'Save Changes',
                onPressed: () {
                  final cleanName = nameCtrl.text.trim();
                  if (cleanName.isEmpty) return;
                  Navigator.of(sheetCtx).pop(
                    subject.copyWith(
                      name: cleanName,
                      description: descCtrl.text.trim(),
                      slotCount: slotCount,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    descCtrl.dispose();

    if (saved == null || !mounted) return;
    final next = await _repo.updateSubject(
      uid: widget.uid,
      current: _subjects,
      updated: saved,
    );
    if (!mounted) return;
    setState(() => _subjects = next);
    AppNotifier.showOnce(
      context,
      key: 'cuet_subject_updated_${saved.id}',
      message: 'Updated ${saved.name} (${saved.clampedSlotCount} slots).',
      duration: AppNotifier.actionDuration,
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = _todayLog;
    final showToday = today != null &&
        (today.mockTestsCompleted > 0 || today.timeSpentSeconds > 0);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 16, 6),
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
                            'CUET टेस्ट',
                            style: context.textStyles.headlineMedium,
                          ),
                          Text(
                            '6 editable subjects · 60-min mock tests',
                            style: context.textStyles.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: () => _loadData(forceRefresh: true),
                      icon: const Icon(CupertinoIcons.arrow_2_circlepath),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _loadData(forceRefresh: true),
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                          children: [
                            if (showToday) ...[
                              GlassSurface(
                                borderRadius: 20,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      CupertinoIcons.timer_fill,
                                      size: 20,
                                      color: context.colors.primary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Today: ${today.mockTestsCompleted} test${today.mockTestsCompleted == 1 ? '' : 's'} · ${DailyActivityLog.formatDuration(today.timeSpentSeconds)}',
                                        style: context.textStyles.titleSmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final crossCount =
                                    constraints.maxWidth >= 600 ? 3 : 2;
                                return GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _subjects.length,
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: crossCount,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 0.96,
                                  ),
                                  itemBuilder: (_, idx) {
                                    final subject = _subjects[idx];
                                    final color = _parseHexColor(
                                      subject.colorHex,
                                      context.colors.primary,
                                    );
                                    final filled = _filledCounts[subject.id] ?? 0;

                                    return PressScale(
                                      onTap: () async {
                                        await Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                CuetSubjectSlotsScreen(
                                              uid: widget.uid,
                                              subject: subject,
                                              repository: _repo,
                                              pointsQueue: widget.pointsQueue,
                                              adminAccessService: _adminAccess,
                                              initialCanUploadTests:
                                                  _canUploadTests,
                                            ),
                                          ),
                                        );
                                        if (mounted) {
                                          unawaited(_loadData());
                                        }
                                      },
                                      child: ElevatedSurfaceCard(
                                        borderRadius: 22,
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 40,
                                                  height: 40,
                                                  decoration: BoxDecoration(
                                                    color: color.withValues(
                                                      alpha: context.isDark
                                                          ? 0.22
                                                          : 0.12,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(13),
                                                  ),
                                                  child: Icon(
                                                    _iconForKey(subject.iconKey),
                                                    size: 20,
                                                    color: color,
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (_canUploadTests)
                                                  InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(10),
                                                    onTap: () =>
                                                        _editSubject(subject),
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.all(6),
                                                      child: Icon(
                                                        CupertinoIcons.pencil,
                                                        size: 15,
                                                        color: context.glass
                                                            .textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                            Text(
                                              subject.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  context.textStyles.titleMedium,
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              subject.description,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  context.textStyles.bodySmall,
                                            ),
                                            const Spacer(),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: context.glass.cardMuted,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                '$filled / ${subject.clampedSlotCount} tests',
                                                style: context
                                                    .textStyles.labelSmall
                                                    ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ordered `Test 1`, `Test 2`, ... (`10`..`15` slots) screen for one CUET subject.
class CuetSubjectSlotsScreen extends StatefulWidget {
  const CuetSubjectSlotsScreen({
    super.key,
    required this.uid,
    required this.subject,
    this.repository,
    this.pointsQueue = const PointsQueueService(),
    this.adminAccessService,
    this.initialCanUploadTests = false,
  });

  final String uid;
  final CuetSubjectConfig subject;
  final CuetMockTestRepository? repository;
  final PointsQueueService pointsQueue;
  final AdminAccessService? adminAccessService;
  final bool initialCanUploadTests;

  @override
  State<CuetSubjectSlotsScreen> createState() => _CuetSubjectSlotsScreenState();
}

class _CuetSubjectSlotsScreenState extends State<CuetSubjectSlotsScreen> {
  late final CuetMockTestRepository _repo;
  late final AdminAccessService _adminAccess;
  AdminRoleProvider? _adminProvider;
  StreamSubscription<List<CuetTestSlot>>? _slotsSub;
  List<CuetTestSlot> _slots = const [];
  bool _loading = true;
  late bool _canUploadTests;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? CuetMockTestRepository();
    _adminAccess = widget.adminAccessService ?? AdminAccessService.instance;
    _canUploadTests = widget.initialCanUploadTests;
    if (widget.adminAccessService == null) {
      try {
        _adminProvider = context.read<AdminRoleProvider>();
        _canUploadTests = _adminProvider!.canUploadTests;
        _adminProvider!.addListener(_syncFromAdminProvider);
      } on ProviderNotFoundException {
        _adminProvider = null;
      }
    }
    _subscribeSlots();
    if (_adminProvider == null) {
      unawaited(_refreshAdminAccess());
    }
  }

  void _syncFromAdminProvider() {
    final p = _adminProvider;
    if (p == null || !mounted) return;
    final next = p.canUploadTests;
    if (next != _canUploadTests) {
      setState(() => _canUploadTests = next);
      _subscribeSlots();
    }
  }

  Future<void> _refreshAdminAccess() async {
    final canUpload = await _adminAccess.canUploadTests(uidOverride: widget.uid);
    if (!mounted) return;
    if (canUpload != _canUploadTests) {
      setState(() => _canUploadTests = canUpload);
      _subscribeSlots();
    }
  }

  void _subscribeSlots() {
    _slotsSub?.cancel();
    _slotsSub = _repo
        .streamSlots(
          uid: widget.uid,
          subject: widget.subject,
          includeDrafts: _canUploadTests,
        )
        .listen(
      (slots) {
        if (!mounted) return;
        setState(() {
          _slots = slots;
          _loading = false;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _loading = false);
      },
    );
  }

  @override
  void dispose() {
    _adminProvider?.removeListener(_syncFromAdminProvider);
    _slotsSub?.cancel();
    super.dispose();
  }

  Future<void> _loadSlots() async {
    final slots = await _repo.loadSlots(
      uid: widget.uid,
      subject: widget.subject,
      includeDrafts: _canUploadTests,
    );
    if (_adminProvider == null) {
      final canUpload =
          await _adminAccess.canUploadTests(uidOverride: widget.uid);
      if (mounted) _canUploadTests = canUpload;
    }
    if (!mounted) return;
    setState(() {
      _slots = slots;
      _loading = false;
    });
  }

  Future<void> _openImportSheet(CuetTestSlot slot) async {
    if (!_canUploadTests) {
      AppNotifier.showOnce(
        context,
        key: 'cuet_upload_admin_only',
        duration: AppNotifier.actionDuration,
        message: AdminAccessService.testUploadRestrictedMessageHi,
      );
      return;
    }
    final titleCtrl = TextEditingController(
      text: slot.mockTest?.title ?? slot.label,
    );
    final jsonCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: slot.jsonUrl ?? '');
    var mode = 'paste'; // 'paste' | 'url'
    var busy = false;
    String? errorText;

    final saved = await showModalBottomSheet<MockTestDefinition>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Import JSON · ${slot.label}',
                  style: sheetCtx.textStyles.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Convert a JSON question set into a 60-minute mock test.',
                  style: sheetCtx.textStyles.bodySmall,
                ),
                const SizedBox(height: 12),
                CupertinoSlidingSegmentedControl<String>(
                  groupValue: mode,
                  onValueChanged: (next) {
                    if (next != null) {
                      setSheetState(() {
                        mode = next;
                        errorText = null;
                      });
                    }
                  },
                  children: const {
                    'paste': Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text('Paste JSON'),
                    ),
                    'url': Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text('JSON URL'),
                    ),
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Test Title',
                  ),
                ),
                const SizedBox(height: 12),
                if (mode == 'paste')
                  TextField(
                    controller: jsonCtrl,
                    minLines: 5,
                    maxLines: 9,
                    decoration: const InputDecoration(
                      labelText: 'Test JSON',
                      hintText:
                          '{"title":"Test 1","questions":[{"prompt":"...","options":["A","B","C","D"],"answer":"A"}]}',
                      alignLabelWithHint: true,
                    ),
                  )
                else
                  TextField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'HTTPS JSON URL',
                      hintText: 'https://firebasestorage.googleapis.com/...',
                    ),
                  ),
                if (errorText != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    errorText!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: sheetCtx.colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                PrimaryButton(
                  label: busy ? 'Converting...' : 'Convert & Save',
                  isLoading: busy,
                  onPressed: () async {
                    setSheetState(() {
                      busy = true;
                      errorText = null;
                    });
                    try {
                      final MockTestDefinition parsed;
                      if (mode == 'paste') {
                        parsed = await _repo.saveImportedTest(
                          uid: widget.uid,
                          subjectId: widget.subject.id,
                          slotNumber: slot.slotNumber,
                          rawJson: jsonCtrl.text,
                          titleOverride: titleCtrl.text,
                        );
                      } else {
                        final fetched = await _repo.fetchFromJsonUrl(
                          url: urlCtrl.text,
                          subjectId: widget.subject.id,
                          slotNumber: slot.slotNumber,
                          titleOverride: titleCtrl.text,
                        );
                        await _repo.saveTestToSlot(
                          uid: widget.uid,
                          test: fetched,
                        );
                        parsed = fetched;
                      }
                      if (sheetCtx.mounted) {
                        Navigator.of(sheetCtx).pop(parsed);
                      }
                    } on FormatException catch (e) {
                      setSheetState(() {
                        busy = false;
                        errorText = e.message;
                      });
                    } catch (e) {
                      setSheetState(() {
                        busy = false;
                        errorText = AppNotifier.sanitizeErrorMessage(
                          e,
                          fallback: 'Could not load that JSON test.',
                        );
                      });
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );

    titleCtrl.dispose();
    jsonCtrl.dispose();
    urlCtrl.dispose();

    if (saved != null && mounted) {
      await _loadSlots();
      if (!mounted) return;
      AppNotifier.showOnce(
        context,
        key: 'cuet_slot_saved_${slot.slotNumber}',
        message:
            '${saved.title} ready (${saved.questions.length} questions, 60 min).',
        duration: AppNotifier.actionDuration,
      );
    }
  }

  Future<void> _startSlot(CuetTestSlot slot) async {
    MockTestDefinition? test = slot.mockTest;
    if (test == null && slot.jsonUrl != null && slot.jsonUrl!.isNotEmpty) {
      try {
        test = await _repo.fetchFromJsonUrl(
          url: slot.jsonUrl!,
          subjectId: widget.subject.id,
          slotNumber: slot.slotNumber,
          titleOverride: slot.remoteTitle,
        );
      } catch (e) {
        if (!mounted) return;
        AppNotifier.showOnce(
          context,
          key: 'cuet_url_load_err_${slot.slotNumber}',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not download this mock test right now.',
          ),
          duration: AppNotifier.actionDuration,
        );
        return;
      }
    } else if (test == null &&
        slot.hasSubcollectionQuestions &&
        slot.testId != null &&
        slot.testId!.isNotEmpty) {
      try {
        test = await _repo.loadSubcollectionTest(
          subjectId: widget.subject.id,
          testId: slot.testId!,
          slotNumber: slot.slotNumber,
          title: slot.displayTitle,
        );
      } catch (e) {
        if (!mounted) return;
        AppNotifier.showOnce(
          context,
          key: 'cuet_subcol_load_err_${slot.slotNumber}',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not load this mock test right now.',
          ),
          duration: AppNotifier.actionDuration,
        );
        return;
      }
    }

    if (test == null || test.questions.isEmpty) {
      await _openImportSheet(slot);
      return;
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MockTestRunnerScreen(
          uid: widget.uid,
          test: test!,
          pointsQueue: widget.pointsQueue,
          repository: _repo,
        ),
      ),
    );
    if (mounted) {
      await _loadSlots();
    }
  }

  Future<void> _deleteSlotTest(CuetTestSlot slot) async {
    if (!_canUploadTests) {
      AppNotifier.showOnce(
        context,
        key: 'cuet_delete_admin_only',
        duration: AppNotifier.actionDuration,
        message: AdminAccessService.testUploadRestrictedMessageHi,
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text('Remove ${slot.displayTitle}?'),
        content: const Text(
          'This slot will return to an empty placeholder until another JSON test is imported.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              'Delete',
              style: TextStyle(color: dlgCtx.colors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    MockTestDefinition? removed;
    try {
      removed = await _repo.removeTestFromSlot(
        uid: widget.uid,
        subjectId: widget.subject.id,
        slotNumber: slot.slotNumber,
        testId: slot.testId ?? slot.mockTest?.id,
      );
    } catch (e) {
      if (!mounted) return;
      AppNotifier.showOnce(
        context,
        key: 'cuet_slot_delete_err_${slot.slotNumber}',
        isError: true,
        message: AppNotifier.sanitizeErrorMessage(
          e,
          fallback: 'Could not remove this test right now.',
        ),
        duration: AppNotifier.actionDuration,
      );
      return;
    }
    await _loadSlots();
    if (!mounted) return;
    AppNotifier.showMessengerOnce(
      messenger,
      key: 'cuet_slot_deleted_${slot.slotNumber}',
      message: 'Removed test from ${slot.label}.',
      duration: AppNotifier.actionDuration,
      cooldown: const Duration(seconds: 1),
      action: removed == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () {
                unawaited(
                  _repo
                      .saveTestToSlot(uid: widget.uid, test: removed!)
                      .then((_) {
                    if (mounted) _loadSlots();
                  }).catchError((Object _) {}),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = _parseHexColor(
      widget.subject.colorHex,
      context.colors.primary,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 16, 6),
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
                            widget.subject.name,
                            style: context.textStyles.headlineMedium,
                          ),
                          Text(
                            '${widget.subject.clampedSlotCount} ${_canUploadTests ? 'editable slots' : 'mock test slots'} · 60 min each',
                            style: context.textStyles.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadSlots,
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                          itemCount: _slots.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final slot = _slots[idx];
                            final ready = slot.hasTest;
                            return PressScale(
                              onTap: () => _startSlot(slot),
                              child: ElevatedSurfaceCard(
                                borderRadius: 20,
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: ready
                                            ? accent.withValues(
                                                alpha: context.isDark
                                                    ? 0.22
                                                    : 0.12,
                                              )
                                            : context.glass.cardMuted,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                        ready
                                            ? (slot.completed
                                                ? CupertinoIcons
                                                    .checkmark_seal_fill
                                                : CupertinoIcons
                                                    .doc_text_fill)
                                            : CupertinoIcons.lock_fill,
                                        size: 20,
                                        color: ready
                                            ? accent
                                            : context.glass.textTertiary,
                                      ),
                                    ),
                                    const SizedBox(width: 13),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            ready
                                                ? slot.displayTitle
                                                : slot.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: context
                                                .textStyles.titleSmall
                                                ?.copyWith(
                                              color: ready
                                                  ? context.colors.onSurface
                                                  : context
                                                      .glass.textSecondary,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            ready
                                                ? '${slot.questionCount > 0 ? '${slot.questionCount} Qs · ' : ''}60 min${slot.completed && slot.bestScore != null ? ' · Best ${slot.bestScore}/${slot.bestTotal}' : ''}'
                                                : (_canUploadTests
                                                    ? 'Empty slot · Tap to import JSON'
                                                    : 'Empty slot · Coming soon'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                context.textStyles.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (ready && _canUploadTests)
                                      PopupMenuButton<String>(
                                        icon: Icon(
                                          CupertinoIcons.ellipsis_vertical,
                                          size: 18,
                                          color: context.glass.textSecondary,
                                        ),
                                        onSelected: (val) {
                                          if (val == 'import') {
                                            _openImportSheet(slot);
                                          } else if (val == 'delete') {
                                            _deleteSlotTest(slot);
                                          }
                                        },
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: 'import',
                                            child: Text('Replace JSON'),
                                          ),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Text('Remove test'),
                                          ),
                                        ],
                                      )
                                    else if (ready)
                                      Icon(
                                        CupertinoIcons.chevron_right,
                                        size: 16,
                                        color: context.glass.textTertiary,
                                      )
                                    else if (_canUploadTests)
                                      Icon(
                                        CupertinoIcons.plus_circle,
                                        size: 20,
                                        color: context.colors.primary,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
