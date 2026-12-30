import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/mock_test_models.dart';
import '../../../services/admin_access_service.dart';
import '../../../services/cuet_json_file_helper.dart';
import '../../../services/cuet_mock_test_repository.dart';
import '../../../services/firestore_service.dart';
import '../../../services/points_queue_service.dart';
import '../widgets/folder_batch_upload_sheet.dart';
import '../widgets/json_upload_drop_zone.dart';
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
      'sparkles' => CupertinoIcons.sparkles,
      'bolt' => CupertinoIcons.bolt_fill,
      'flask' => CupertinoIcons.lab_flask_solid,
      'function' => CupertinoIcons.function,
      'leaf' => CupertinoIcons.leaf_arrow_circlepath,
      _ => CupertinoIcons.book_fill,
    };

/// Reusable hub for both:
/// - `Study -> CUET टेस्ट` (`TestExamType.cuetUg`, 7 subjects incl. `GAT`)
/// - `Study -> Class 12th Tests` (`TestExamType.class12`, 6 board subjects)
class CuetHubScreen extends StatefulWidget {
  const CuetHubScreen({
    super.key,
    required this.uid,
    this.examType = TestExamType.cuetUg,
    this.repository,
    this.pointsQueue = const PointsQueueService(),
    this.adminAccessService,
  });

  final String uid;
  final TestExamType examType;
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
  final Map<String, StreamSubscription<List<CuetTestSummary>>> _bankSubs = {};
  final Map<String, StreamSubscription<List<CuetTestSlot>>> _slotSubs = {};
  final Map<String, int> _bankCounts = {};
  final Map<String, int> _slotCounts = {};
  late List<CuetSubjectConfig> _subjects;
  final Map<String, int> _filledCounts = {};
  DailyActivityLog? _todayLog;
  bool _loading = true;
  bool _canUploadTests = false;

  bool get _isClass12 => widget.examType != TestExamType.cuetUg;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? CuetMockTestRepository();
    _adminAccess = widget.adminAccessService ?? AdminAccessService.instance;
    _subjects = _isClass12
        ? CuetSubjectConfig.defaultsForExam(widget.examType)
        : CuetSubjectConfig.defaults;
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
    if (_isClass12) {
      _subjects = CuetSubjectConfig.defaultsForExam(widget.examType);
      _loading = false;
      _resubscribeSlotCounts(_subjects);
      return;
    }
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

  void _recomputeCount(String subjectId) {
    final bank = _bankCounts[subjectId] ?? 0;
    final slot = _isClass12 ? 0 : (_slotCounts[subjectId] ?? 0);
    final best = bank > slot ? bank : slot;
    if (_filledCounts[subjectId] != best && mounted) {
      setState(() => _filledCounts[subjectId] = best);
    }
  }

  void _resubscribeSlotCounts(List<CuetSubjectConfig> subjects) {
    final validIds = subjects.map((s) => s.id).toSet();
    final stale = _bankSubs.keys.where((id) => !validIds.contains(id)).toList();
    for (final id in stale) {
      _slotSubs.remove(id)?.cancel();
      _bankSubs.remove(id)?.cancel();
      _filledCounts.remove(id);
      _bankCounts.remove(id);
      _slotCounts.remove(id);
    }
    for (final sub in subjects) {
      _bankSubs.remove(sub.id)?.cancel();
      _bankSubs[sub.id] = _repo
          .streamAllPublishedTests(
            uid: widget.uid,
            subjectId: sub.id,
            examType: widget.examType,
            includeDrafts: _canUploadTests,
          )
          .listen(
            (sets) {
              _bankCounts[sub.id] = sets.length;
              _recomputeCount(sub.id);
            },
            onError: (_) {},
          );
      _slotSubs.remove(sub.id)?.cancel();
      if (!_isClass12) {
        _slotSubs[sub.id] = _repo
            .streamSlots(
              uid: widget.uid,
              subject: sub,
              includeDrafts: _canUploadTests,
            )
            .listen(
              (slots) {
                _slotCounts[sub.id] = slots.where((s) => s.hasTest).length;
                _recomputeCount(sub.id);
              },
              onError: (_) {},
            );
      }
    }
  }

  @override
  void dispose() {
    _adminProvider?.removeListener(_syncFromAdminProvider);
    _subjectsSub?.cancel();
    for (final sub in _bankSubs.values) {
      sub.cancel();
    }
    _bankSubs.clear();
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
    final subjects = _isClass12
        ? CuetSubjectConfig.defaultsForExam(widget.examType)
        : await _repo.loadSubjects(widget.uid);
    final counts = <String, int>{};
    await Future.wait(
      subjects.map((sub) async {
        int slotCount = 0;
        if (!_isClass12) {
          final slots = await _repo.loadSlots(
            uid: widget.uid,
            subject: sub,
            includeDrafts: _canUploadTests,
          );
          slotCount = slots.where((s) => s.hasTest).length;
          _slotCounts[sub.id] = slotCount;
        }
        final bank = _bankCounts[sub.id] ?? 0;
        counts[sub.id] = bank > slotCount ? bank : slotCount;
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

  Future<void> _openManualTestSheet() async {
    if (!_canUploadTests) return;
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final durationCtrl = TextEditingController(text: '60');
    var selectedExam = widget.examType;
    var selectedSubject = _subjects.first.id;
    var selectedCategory = 'mock_test';
    var saving = false;
    String? errorText;

    final firestore = context.read<FirestoreService>();
    final messenger = ScaffoldMessenger.of(context);
    final isHindi = context.readL10n.isHindi;
    final email = _adminProvider?.normalizedEmail ?? '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final trackSubjects = selectedExam == TestExamType.cuetUg
              ? CuetSubjectConfig.defaults
              : CuetSubjectConfig.defaultsForExam(selectedExam);
          if (!trackSubjects.any((s) => s.id == selectedSubject)) {
            selectedSubject = trackSubjects.first.id;
          }
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isHindi ? 'नया टेस्ट बनाएँ' : 'Create Manual Test',
                    style: sheetCtx.textStyles.headlineMedium,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<TestExamType>(
                    initialValue: selectedExam,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: isHindi ? 'कक्षा / ट्रैक' : 'Class / Track',
                    ),
                    items: TestExamType.values
                        .map(
                          (e) => DropdownMenuItem(
                            value: e,
                            child: Text(e.localizedLabel(isHindi: isHindi)),
                          ),
                        )
                        .toList(),
                    onChanged: saving
                        ? null
                        : (v) {
                            if (v != null) {
                              setSheetState(() => selectedExam = v);
                            }
                          },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedSubject,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: isHindi ? 'विषय' : 'Subject',
                          ),
                          items: trackSubjects
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s.id,
                                  child: Text(
                                    s.displayName(isHindi: isHindi),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: saving
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setSheetState(() => selectedSubject = v);
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedCategory,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: isHindi ? 'प्रकार' : 'Category',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'mock_test',
                              child: Text('Mock Test'),
                            ),
                            DropdownMenuItem(
                              value: 'pyq',
                              child: Text('PYQ'),
                            ),
                            DropdownMenuItem(
                              value: 'practice',
                              child: Text('Practice'),
                            ),
                          ],
                          onChanged: saving
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setSheetState(() => selectedCategory = v);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    enabled: !saving,
                    decoration: InputDecoration(
                      labelText: isHindi ? 'टेस्ट शीर्षक *' : 'Test Title *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    enabled: !saving,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: isHindi ? 'विवरण (वैकल्पिक)' : 'Description (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: durationCtrl,
                    enabled: !saving,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isHindi ? 'अवधि (मिनट)' : 'Duration (minutes)',
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: sheetCtx.colors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  PrimaryButton(
                    label: isHindi ? 'प्रकाशित करें' : 'Publish Test',
                    isLoading: saving,
                    onPressed: saving
                        ? null
                        : () async {
                            final title = titleCtrl.text.trim();
                            if (title.isEmpty) {
                              setSheetState(() => errorText = isHindi
                                  ? 'टेस्ट शीर्षक आवश्यक है।'
                                  : 'Test title is required.');
                              return;
                            }
                            final mins = int.tryParse(durationCtrl.text.trim()) ?? 60;
                            setSheetState(() {
                              saving = true;
                              errorText = null;
                            });
                            try {
                              await firestore.createManualTest(
                                uid: widget.uid,
                                creatorEmail: email,
                                title: title,
                                subjectId: selectedSubject,
                                trackKey: selectedExam.trackKey,
                                examValue: selectedExam.firestoreValue,
                                legacyExamType: selectedExam.legacyExamType,
                                description: descCtrl.text.trim(),
                                durationMinutes: mins,
                                category: selectedCategory,
                              );
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                              }
                              if (mounted) {
                                AppNotifier.showMessengerOnce(
                                  messenger,
                                  key: 'manual_test_created_$title',
                                  message: isHindi
                                      ? '$title (${selectedExam.localizedLabel(isHindi: true)}) प्रकाशित हुआ।'
                                      : '$title published under ${selectedExam.label}.',
                                );
                                unawaited(_loadData());
                              }
                            } catch (e) {
                              if (sheetCtx.mounted) {
                                setSheetState(() {
                                  saving = false;
                                  errorText = AppNotifier.sanitizeErrorMessage(
                                    e,
                                    fallback: 'Could not create test right now.',
                                  );
                                });
                              }
                            }
                          },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      titleCtrl.dispose();
      descCtrl.dispose();
      durationCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final today = _todayLog;
    final showToday = today != null &&
        (today.mockTestsCompleted > 0 || today.timeSpentSeconds > 0);
    final hubTitle = switch (widget.examType) {
      TestExamType.class12 =>
        l10n.t('study.class12Tests', 'Class 12th Tests'),
      TestExamType.cuetUg => 'CUET टेस्ट',
      _ => widget.examType.localizedLabel(isHindi: l10n.isHindi),
    };
    final hubSubtitle = switch (widget.examType) {
      TestExamType.class12 =>
        l10n.t('study.class12TestsSub', '6 subjects · 60-min mock tests'),
      TestExamType.cuetUg => l10n.t(
          'study.cuetTestsSub',
          '7 subjects incl. GAT · 60-min mock tests',
        ),
      TestExamType.competitive => l10n.isHindi
          ? 'JEE / NEET / सामान्य तैयारी · 6 विषय · मॉक टेस्ट और PYQs'
          : 'JEE / NEET / General Prep · 6 subjects · Mock tests & PYQs',
      _ => l10n.isHindi
          ? '${_subjects.length} विषय · 60 मिनट के मॉक टेस्ट'
          : '${_subjects.length} subjects · 60-min mock tests',
    };

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 12, 6),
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
                            hubTitle,
                            style: context.textStyles.headlineMedium,
                          ),
                          Text(
                            hubSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    if (_canUploadTests) ...[
                      IconButton(
                        tooltip: l10n.isHindi
                            ? 'नया टेस्ट बनाएँ'
                            : 'Create Manual Test',
                        onPressed: _openManualTestSheet,
                        icon: const Icon(CupertinoIcons.add_circled),
                      ),
                      IconButton(
                        tooltip: l10n.t(
                          'cuet.uploadFolder',
                          'Upload Folder / Batch JSONs',
                        ),
                        onPressed: () async {
                          final res = await FolderBatchUploadSheet.show(
                            context,
                            uid: widget.uid,
                            repository: _repo,
                            defaultExam: widget.examType,
                            defaultSubjectId: _subjects.first.id,
                          );
                          if (res != null && mounted) {
                            AppNotifier.showOnce(
                              context,
                              key: 'folder_batch_${res.uploadedFiles}_${res.totalQuestionsUploaded}',
                              message:
                                  'Uploaded ${res.uploadedFiles} file(s) (${res.totalQuestionsUploaded} Qs)'
                                  '${res.skippedFiles > 0 ? ', ${res.skippedFiles} skipped' : ''}'
                                  '${res.failedFiles > 0 ? ', ${res.failedFiles} failed' : ''}.',
                              duration: AppNotifier.actionDuration,
                            );
                            unawaited(_loadData());
                          }
                        },
                        icon: const Icon(CupertinoIcons.folder_badge_plus),
                      ),
                    ],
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
                                              examType: widget.examType,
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
                                                if (_canUploadTests && !_isClass12)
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
                                              subject.displayName(
                                                isHindi: l10n.isHindi,
                                              ),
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
                                                _isClass12
                                                    ? '$filled test${filled == 1 ? '' : 's'}'
                                                    : '$filled / ${subject.clampedSlotCount} tests',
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

/// Real-time published test sets & ordered slots screen for one subject.
class CuetSubjectSlotsScreen extends StatefulWidget {
  const CuetSubjectSlotsScreen({
    super.key,
    required this.uid,
    required this.subject,
    this.examType = TestExamType.cuetUg,
    this.repository,
    this.pointsQueue = const PointsQueueService(),
    this.adminAccessService,
    this.initialCanUploadTests = false,
  });

  final String uid;
  final CuetSubjectConfig subject;
  final TestExamType examType;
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
  StreamSubscription<List<CuetTestSummary>>? _bankSub;
  StreamSubscription<List<CuetTestSlot>>? _slotsSub;
  List<CuetTestSummary> _bankTests = const [];
  List<CuetTestSlot> _slots = const [];
  bool _loading = true;
  late bool _canUploadTests;

  bool get _isClass12 => widget.examType != TestExamType.cuetUg;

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
    _subscribeAll();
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
      _subscribeAll();
    }
  }

  Future<void> _refreshAdminAccess() async {
    final canUpload = await _adminAccess.canUploadTests(uidOverride: widget.uid);
    if (!mounted) return;
    if (canUpload != _canUploadTests) {
      setState(() => _canUploadTests = canUpload);
      _subscribeAll();
    }
  }

  void _subscribeAll() {
    _bankSub?.cancel();
    _bankSub = _repo
        .streamAllPublishedTests(
          uid: widget.uid,
          subjectId: widget.subject.id,
          examType: widget.examType,
          includeDrafts: _canUploadTests,
        )
        .listen(
      (sets) {
        if (!mounted) return;
        setState(() {
          _bankTests = sets;
          _loading = false;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _loading = false);
      },
    );

    _slotsSub?.cancel();
    if (!_isClass12) {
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
  }

  @override
  void dispose() {
    _adminProvider?.removeListener(_syncFromAdminProvider);
    _bankSub?.cancel();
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

  Future<void> _openImportSheet({
    CuetTestSlot? slot,
    CuetImportMode initialMode = CuetImportMode.newTest,
    CuetTestSummary? initialTarget,
  }) async {
    if (!_canUploadTests) {
      AppNotifier.showOnce(
        context,
        key: 'cuet_upload_admin_only',
        duration: AppNotifier.actionDuration,
        message: AdminAccessService.testUploadRestrictedMessageHi,
      );
      return;
    }

    final existingSets = List<CuetTestSummary>.from(_bankTests);
    var mode = (initialMode == CuetImportMode.appendToExisting &&
            existingSets.isNotEmpty)
        ? CuetImportMode.appendToExisting
        : CuetImportMode.newTest;
    String? selectedTargetId = initialTarget?.id ??
        (existingSets.isNotEmpty ? existingSets.first.id : null);
    var duplicateStrategy = CuetDuplicateStrategy.skip;
    var inputSource = 'file'; // 'file' | 'paste' | 'url'
    var selectedExam = widget.examType;

    final defaultTitle = slot != null
        ? (slot.mockTest?.title ?? '${widget.subject.name} ${slot.label}')
        : '${widget.subject.name} Set ${existingSets.length + 1}';
    final titleCtrl = TextEditingController(
      text: mode == CuetImportMode.appendToExisting && initialTarget != null
          ? initialTarget.title
          : defaultTitle,
    );
    final chapterCtrl = TextEditingController(
      text: initialTarget?.chapter ?? '',
    );
    final jsonCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: slot?.jsonUrl ?? '');

    PickedJsonPayload? pickedFile;
    CuetParsedImport? preview;
    List<String> existingDupIds = const [];
    var busy = false;
    var validating = false;
    CuetImportProgress? uploadProgress;
    String? errorText;

    String? targetTitleFor(String? id) {
      for (final s in existingSets) {
        if (s.id == id) return s.title;
      }
      return null;
    }

    Future<CuetParsedImport?> runValidation(
      StateSetter setSheetState, {
      PickedJsonPayload? fileOverride,
    }) async {
      setSheetState(() {
        validating = true;
        errorText = null;
      });
      try {
        final CuetParsedImport parsed;
        if (inputSource == 'file') {
          final activeFile = fileOverride ?? pickedFile;
          if (activeFile == null) {
            throw const FormatException('Please select or drop a .json file.');
          }
          parsed = MockTestParser.parseAndValidate(
            activeFile.content,
            fallbackSubjectId: widget.subject.id,
            fallbackTitle: titleCtrl.text.trim().isNotEmpty
                ? titleCtrl.text.trim()
                : defaultTitle,
            slotNumber: slot?.slotNumber,
            source: 'firebase',
          );
        } else if (inputSource == 'paste') {
          parsed = MockTestParser.parseAndValidate(
            jsonCtrl.text,
            fallbackSubjectId: widget.subject.id,
            fallbackTitle: titleCtrl.text.trim().isNotEmpty
                ? titleCtrl.text.trim()
                : defaultTitle,
            slotNumber: slot?.slotNumber,
            source: 'firebase',
          );
        } else {
          final fetched = await _repo.fetchFromJsonUrl(
            url: urlCtrl.text,
            subjectId: widget.subject.id,
            slotNumber: slot?.slotNumber ?? (existingSets.length + 1),
            titleOverride: titleCtrl.text.trim().isNotEmpty
                ? titleCtrl.text.trim()
                : defaultTitle,
          );
          final warnings = <String>[];
          final nonFour =
              fetched.questions.where((q) => q.options.length != 4).length;
          if (nonFour > 0) {
            warnings.add('$nonFour questions do not have exactly 4 options.');
          }
          final missingAns =
              fetched.questions.where((q) => !q.hasAnswerKey).length;
          if (missingAns > 0) {
            warnings.add(
              '$missingAns questions are missing a valid answerIndex/answer.',
            );
          }
          parsed = CuetParsedImport(
            definition: fetched,
            validation: CuetImportValidation(
              questionCount: fetched.questions.length,
              fourOptionCount: fetched.questions.length - nonFour,
              missingAnswerCount: missingAns,
              missingIdCount: 0,
              duplicateIdsInPayload: const [],
              warnings: warnings,
              detectedSubject: fetched.subjectId,
              detectedExam: fetched.exam,
            ),
          );
        }

        List<String> dups = const [];
        if (mode == CuetImportMode.appendToExisting &&
            selectedTargetId != null) {
          final existingIds = await _repo.fetchExistingQuestionIds(
            uid: widget.uid,
            subjectId: widget.subject.id,
            testId: selectedTargetId!,
          );
          dups = parsed.definition.questions
              .map(
                (q) => CuetMockTestRepository.sanitizeDocId(
                  q.id,
                  fallback: q.id,
                ),
              )
              .where(existingIds.contains)
              .toSet()
              .toList();
        }

        if (mode == CuetImportMode.newTest &&
            parsed.definition.title.trim().isNotEmpty &&
            (titleCtrl.text.trim().isEmpty ||
                titleCtrl.text.trim() == defaultTitle)) {
          titleCtrl.text = parsed.definition.title.trim();
        }
        if (chapterCtrl.text.trim().isEmpty &&
            parsed.definition.chapter.trim().isNotEmpty) {
          chapterCtrl.text = parsed.definition.chapter.trim();
        }

        setSheetState(() {
          preview = parsed;
          existingDupIds = dups;
          validating = false;
        });
        return parsed;
      } on FormatException catch (e) {
        setSheetState(() {
          preview = null;
          existingDupIds = const [];
          validating = false;
          errorText = e.message;
        });
        return null;
      } catch (e) {
        setSheetState(() {
          preview = null;
          existingDupIds = const [];
          validating = false;
          errorText = AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Could not validate that JSON payload.',
          );
        });
        return null;
      }
    }

    final result = await showModalBottomSheet<CuetImportResult>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final l10n = sheetCtx.l10n;
          final activePreview = preview;
          final showDupStrategy = mode == CuetImportMode.appendToExisting ||
              (activePreview?.validation.hasDuplicatesInPayload ?? false);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    mode == CuetImportMode.appendToExisting
                        ? l10n.t('cuet.appendTitle', 'Append Questions to Set')
                        : l10n.t('cuet.importTitle', 'Import CUET JSON Batch'),
                    style: sheetCtx.textStyles.headlineMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.t(
                      'cuet.importSub',
                      'Additive upload: existing tests & questions are never overwritten.',
                    ),
                    style: sheetCtx.textStyles.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  CupertinoSlidingSegmentedControl<CuetImportMode>(
                    groupValue: mode,
                    onValueChanged: (next) {
                      if (next == null || busy) return;
                      if (next == CuetImportMode.appendToExisting &&
                          existingSets.isEmpty) {
                        setSheetState(() {
                          errorText =
                              'No existing test set yet. Add your first batch as a new test.';
                        });
                        return;
                      }
                      setSheetState(() {
                        mode = next;
                        errorText = null;
                        if (mode == CuetImportMode.appendToExisting &&
                            selectedTargetId != null) {
                          titleCtrl.text =
                              targetTitleFor(selectedTargetId) ?? titleCtrl.text;
                        } else if (titleCtrl.text.trim().isEmpty) {
                          titleCtrl.text = defaultTitle;
                        }
                      });
                      if (preview != null) {
                        unawaited(runValidation(setSheetState));
                      }
                    },
                    children: {
                      CuetImportMode.newTest: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Text(
                          l10n.t('cuet.addAsNewTest', 'Add as New Test'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      CuetImportMode.appendToExisting: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 6,
                        ),
                        child: Text(
                          l10n.t('cuet.appendToExisting', 'Append to Existing'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    },
                  ),
                  if (mode == CuetImportMode.appendToExisting &&
                      existingSets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue:
                          existingSets.any((s) => s.id == selectedTargetId)
                              ? selectedTargetId
                              : existingSets.first.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Target Test Set',
                      ),
                      items: existingSets
                          .map(
                            (s) => DropdownMenuItem<String>(
                              value: s.id,
                              child: Text(
                                '${s.title} (${s.totalQuestions} Qs)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: busy
                          ? null
                          : (id) {
                              setSheetState(() {
                                selectedTargetId = id;
                                titleCtrl.text =
                                    targetTitleFor(id) ?? titleCtrl.text;
                                existingDupIds = const [];
                              });
                              if (preview != null) {
                                unawaited(runValidation(setSheetState));
                              }
                            },
                    ),
                  ],
                  const SizedBox(height: 12),
                  CupertinoSlidingSegmentedControl<String>(
                    groupValue: inputSource,
                    onValueChanged: (next) {
                      if (next == null || busy) return;
                      setSheetState(() {
                        inputSource = next;
                        preview = null;
                        existingDupIds = const [];
                        errorText = null;
                      });
                    },
                    children: {
                      'file': Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text(l10n.t('cuet.modeFile', 'File')),
                      ),
                      'paste': Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text(l10n.t('cuet.modePaste', 'Paste')),
                      ),
                      'url': Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text(l10n.t('cuet.modeUrl', 'URL')),
                      ),
                    },
                  ),
                  const SizedBox(height: 12),
                  if (inputSource == 'file') ...[
                    JsonUploadDropZone(
                      enabled: !busy,
                      hasSelectedFile: pickedFile != null,
                      onFileLoaded: (payload) {
                        setSheetState(() {
                          pickedFile = payload;
                          errorText = null;
                          preview = null;
                          existingDupIds = const [];
                        });
                        unawaited(
                          runValidation(setSheetState, fileOverride: payload),
                        );
                      },
                      onError: (msg) {
                        setSheetState(() {
                          pickedFile = null;
                          preview = null;
                          existingDupIds = const [];
                          errorText = msg;
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                  ] else if (inputSource == 'paste') ...[
                    TextField(
                      controller: jsonCtrl,
                      enabled: !busy,
                      minLines: 5,
                      maxLines: 9,
                      onChanged: (_) {
                        if (preview != null) {
                          setSheetState(() {
                            preview = null;
                            existingDupIds = const [];
                          });
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Test JSON',
                        hintText:
                            '{"title":"Physics Set 1","questions":[{"id":"CUET-PHY-01","prompt":"...","options":["A","B","C","D"],"answerIndex":0}]}',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ] else ...[
                    TextField(
                      controller: urlCtrl,
                      enabled: !busy,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'HTTPS / Storage JSON URL',
                        hintText: 'https://firebasestorage.googleapis.com/...',
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (mode == CuetImportMode.newTest) ...[
                    TextField(
                      controller: titleCtrl,
                      enabled: !busy,
                      decoration: const InputDecoration(
                        labelText: 'Set / Test Title',
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: chapterCtrl,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Chapter / Topic (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TestExamType>(
                    initialValue: selectedExam,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.isHindi
                          ? 'कक्षा / ट्रैक (Target Track)'
                          : 'Target Class / Track',
                    ),
                    items: TestExamType.values
                        .map(
                          (e) => DropdownMenuItem<TestExamType>(
                            value: e,
                            child: Text(e.localizedLabel(isHindi: l10n.isHindi)),
                          ),
                        )
                        .toList(),
                    onChanged: busy
                        ? null
                        : (v) {
                            if (v != null) {
                              setSheetState(() => selectedExam = v);
                            }
                          },
                  ),
                  if (showDupStrategy) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'If question ID already exists:',
                            style: sheetCtx.textStyles.bodySmall,
                          ),
                        ),
                        SegmentedButton<CuetDuplicateStrategy>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: CuetDuplicateStrategy.skip,
                              label: Text('Skip'),
                            ),
                            ButtonSegment(
                              value: CuetDuplicateStrategy.overwrite,
                              label: Text('Update'),
                            ),
                          ],
                          selected: {duplicateStrategy},
                          onSelectionChanged: busy
                              ? null
                              : (sel) => setSheetState(
                                    () => duplicateStrategy = sel.first,
                                  ),
                        ),
                      ],
                    ),
                  ],
                  if (inputSource != 'file') ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: busy || validating
                            ? null
                            : () => runValidation(setSheetState),
                        icon: validating
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(
                                CupertinoIcons.checkmark_shield,
                                size: 17,
                              ),
                        label: Text(
                          validating
                              ? l10n.t('cuet.uploading', 'Validating...')
                              : l10n.t(
                                  'cuet.validatePreview',
                                  'Validate & Preview',
                                ),
                        ),
                      ),
                    ),
                  ],
                  if (activePreview != null) ...[
                    const SizedBox(height: 8),
                    JsonFilePreviewCard(
                      preview: activePreview,
                      mode: mode,
                      fileName: inputSource == 'file' ? pickedFile?.fileName : null,
                      fileSizeLabel:
                          inputSource == 'file' ? pickedFile?.formattedSize : null,
                      targetTitle: targetTitleFor(selectedTargetId),
                      existingDuplicateIds: existingDupIds,
                      onClear: busy
                          ? null
                          : () {
                              setSheetState(() {
                                pickedFile = null;
                                preview = null;
                                existingDupIds = const [];
                                errorText = null;
                              });
                            },
                    ),
                  ],
                  if (busy && uploadProgress != null) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: uploadProgress!.totalQuestions > 0
                          ? uploadProgress!.fraction
                          : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      uploadProgress!.phaseLabel,
                      style: sheetCtx.textStyles.bodySmall,
                    ),
                  ],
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
                  const SizedBox(height: 12),
                  PrimaryButton(
                    label: busy
                        ? l10n.t('cuet.uploading', 'Uploading...')
                        : (mode == CuetImportMode.appendToExisting
                            ? l10n.t('cuet.saveAppend', 'Append to Existing')
                            : l10n.t('cuet.saveNewSet', 'Add as New Test')),
                    isLoading: busy,
                    onPressed: busy
                        ? null
                        : () async {
                            final parsed =
                                preview ?? await runValidation(setSheetState);
                            if (parsed == null) return;

                            setSheetState(() {
                              busy = true;
                              errorText = null;
                              uploadProgress = CuetImportProgress(
                                completedQuestions: 0,
                                totalQuestions:
                                    parsed.definition.questions.length,
                                completedBatches: 0,
                                totalBatches: 1,
                                phaseLabel:
                                    'Starting upload of ${parsed.definition.questions.length} questions...',
                              );
                            });

                            try {
                              final customTitle = titleCtrl.text.trim();
                              final defToSave = mode == CuetImportMode.newTest &&
                                      customTitle.isNotEmpty
                                  ? parsed.definition.copyWith(
                                      title: customTitle,
                                    )
                                  : parsed.definition;
                              final importRes = await _repo.importJsonBatch(
                                uid: widget.uid,
                                subjectId: widget.subject.id,
                                parsed: defToSave,
                                mode: mode,
                                targetTestId: selectedTargetId,
                                duplicateStrategy: duplicateStrategy,
                                chapter: chapterCtrl.text.trim(),
                                examType: selectedExam,
                                order: slot?.slotNumber,
                                onProgress: (p) {
                                  if (sheetCtx.mounted) {
                                    setSheetState(() => uploadProgress = p);
                                  }
                                },
                              );
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop(importRes);
                              }
                            } on FormatException catch (e) {
                              if (sheetCtx.mounted) {
                                setSheetState(() {
                                  busy = false;
                                  errorText = e.message;
                                });
                              }
                            } catch (e) {
                              if (sheetCtx.mounted) {
                                setSheetState(() {
                                  busy = false;
                                  errorText = AppNotifier.sanitizeErrorMessage(
                                    e,
                                    fallback: 'Could not upload this JSON batch.',
                                  );
                                });
                              }
                            }
                          },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    titleCtrl.dispose();
    chapterCtrl.dispose();
    jsonCtrl.dispose();
    urlCtrl.dispose();

    if (result != null && mounted) {
      final l10n = context.readL10n;
      AppNotifier.showOnce(
        context,
        key: 'cuet_import_ok_${result.testId}_${result.totalQuestionsInTest}',
        message: result.mode == CuetImportMode.appendToExisting
            ? l10n.t(
                'cuet.uploadedAppendToast',
                'Added +{added} new questions ({total} total in test).',
                params: {
                  'added': '${result.addedCount}',
                  'total': '${result.totalQuestionsInTest}',
                },
              )
            : l10n.t(
                'cuet.uploadedNewToast',
                '{title} saved ({count} questions uploaded).',
                params: {
                  'title': result.title,
                  'count': '${result.totalQuestionsInTest}',
                },
              ),
        duration: AppNotifier.actionDuration,
      );
    }
  }

  Future<void> _startPublishedTest(CuetTestSummary summary) async {
    try {
      final def = await _repo.loadQuestionsForTest(
        uid: widget.uid,
        summary: summary,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MockTestRunnerScreen(
            uid: widget.uid,
            test: def,
            pointsQueue: widget.pointsQueue,
            repository: _repo,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppNotifier.showOnce(
        context,
        key: 'cuet_load_test_err_${summary.id}',
        isError: true,
        message: AppNotifier.sanitizeErrorMessage(
          e,
          fallback: 'Could not load questions for this test right now.',
        ),
        duration: AppNotifier.actionDuration,
      );
    }
  }

  Future<void> _deletePublishedTest(CuetTestSummary summary) async {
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
        title: Text('Delete "${summary.title}"?'),
        content: Text(
          'This removes this set and all ${summary.totalQuestions} questions inside it. Other sets remain untouched.',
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
    try {
      await _repo.deletePublishedTest(uid: widget.uid, summary: summary);
      if (!mounted) return;
      AppNotifier.showOnce(
        context,
        key: 'cuet_deleted_${summary.id}',
        message: 'Deleted "${summary.title}".',
        duration: AppNotifier.actionDuration,
      );
    } catch (e) {
      if (!mounted) return;
      AppNotifier.showOnce(
        context,
        key: 'cuet_delete_err_${summary.id}',
        isError: true,
        message: AppNotifier.sanitizeErrorMessage(
          e,
          fallback: 'Could not delete this test right now.',
        ),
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
      await _openImportSheet(slot: slot);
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
    final l10n = context.l10n;
    final accent = _parseHexColor(
      widget.subject.colorHex,
      context.colors.primary,
    );
    final bankIds = _bankTests.map((t) => t.id).toSet();
    final visibleSlots = _isClass12
        ? const <CuetTestSlot>[]
        : _slots.where((s) {
            final tid = s.testId ?? s.mockTest?.id;
            return tid == null || !bankIds.contains(tid);
          }).toList();
    final totalAvailable =
        _bankTests.length + visibleSlots.where((s) => s.hasTest).length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 12, 6),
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
                            widget.subject.displayName(isHindi: l10n.isHindi),
                            style: context.textStyles.headlineMedium,
                          ),
                          Text(
                            '$totalAvailable published set${totalAvailable == 1 ? '' : 's'} · 60 min each',
                            style: context.textStyles.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    if (_canUploadTests) ...[
                      IconButton(
                        tooltip: l10n.t(
                          'cuet.uploadFolder',
                          'Upload Folder / Batch JSONs',
                        ),
                        onPressed: () async {
                          final res = await FolderBatchUploadSheet.show(
                            context,
                            uid: widget.uid,
                            repository: _repo,
                            defaultExam: widget.examType,
                            defaultSubjectId: widget.subject.id,
                          );
                          if (res != null && mounted) {
                            AppNotifier.showOnce(
                              context,
                              key:
                                  'folder_batch_sub_${res.uploadedFiles}_${res.totalQuestionsUploaded}',
                              message:
                                  'Uploaded ${res.uploadedFiles} file(s) (${res.totalQuestionsUploaded} Qs)'
                                  '${res.skippedFiles > 0 ? ', ${res.skippedFiles} skipped' : ''}'
                                  '${res.failedFiles > 0 ? ', ${res.failedFiles} failed' : ''}.',
                              duration: AppNotifier.actionDuration,
                            );
                          }
                        },
                        icon: const Icon(CupertinoIcons.folder_badge_plus),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        onPressed: () => _openImportSheet(
                          initialMode: CuetImportMode.newTest,
                        ),
                        icon: const Icon(CupertinoIcons.add_circled, size: 16),
                        label: Text(
                          l10n.t('cuet.importJson', 'Import JSON'),
                        ),
                      ),
                    ],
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
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                          children: [
                            if (_isClass12 && _bankTests.isEmpty)
                              ElevatedSurfaceCard(
                                borderRadius: 22,
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  children: [
                                    Icon(
                                      CupertinoIcons.doc_text,
                                      size: 34,
                                      color: context.glass.textTertiary,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'No tests published yet',
                                      style: context.textStyles.titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _canUploadTests
                                          ? 'Tap Import JSON or Folder Upload to add Class 12th tests.'
                                          : 'New Class 12th tests will appear here automatically.',
                                      textAlign: TextAlign.center,
                                      style: context.textStyles.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            // Full dynamic real-time list of ALL imported `cuetTests` sets.
                            for (final setItem in _bankTests) ...[
                              PressScale(
                                onTap: () => _startPublishedTest(setItem),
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
                                          color: accent.withValues(
                                            alpha: context.isDark ? 0.22 : 0.12,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Icon(
                                          setItem.completed
                                              ? CupertinoIcons
                                                  .checkmark_seal_fill
                                              : CupertinoIcons.doc_text_fill,
                                          size: 20,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 13),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              setItem.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  context.textStyles.titleSmall,
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${setItem.totalQuestions} Qs · ${setItem.durationMinutes} min'
                                              '${setItem.folderName.isNotEmpty ? ' · ${setItem.folderName}' : (setItem.chapter.isNotEmpty ? ' · ${setItem.chapter}' : '')}'
                                              '${setItem.batchCount > 1 ? ' · ${setItem.batchCount} batches' : ''}'
                                              '${setItem.completed && setItem.bestScore != null ? ' · Best ${setItem.bestScore}/${setItem.bestTotal}' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  context.textStyles.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (_canUploadTests)
                                        PopupMenuButton<String>(
                                          icon: Icon(
                                            CupertinoIcons.ellipsis_vertical,
                                            size: 18,
                                            color: context.glass.textSecondary,
                                          ),
                                          onSelected: (val) {
                                            if (val == 'append') {
                                              _openImportSheet(
                                                initialMode: CuetImportMode
                                                    .appendToExisting,
                                                initialTarget: setItem,
                                              );
                                            } else if (val == 'delete') {
                                              _deletePublishedTest(setItem);
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'append',
                                              child: Text('Append JSON'),
                                            ),
                                            PopupMenuItem(
                                              value: 'delete',
                                              child: Text('Delete Set'),
                                            ),
                                          ],
                                        )
                                      else
                                        Icon(
                                          CupertinoIcons.chevron_right,
                                          size: 16,
                                          color: context.glass.textTertiary,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            // Legacy slot rows preserved for CUET backward compatibility.
                            for (final slot in visibleSlots) ...[
                              _buildSlotRow(context, slot, accent),
                              const SizedBox(height: 10),
                            ],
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

  Widget _buildSlotRow(BuildContext context, CuetTestSlot slot, Color accent) {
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
                    ? accent.withValues(alpha: context.isDark ? 0.22 : 0.12)
                    : context.glass.cardMuted,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                ready
                    ? (slot.completed
                        ? CupertinoIcons.checkmark_seal_fill
                        : CupertinoIcons.doc_text_fill)
                    : CupertinoIcons.lock_fill,
                size: 20,
                color: ready ? accent : context.glass.textTertiary,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ready ? slot.displayTitle : slot.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textStyles.titleSmall?.copyWith(
                      color: ready
                          ? context.colors.onSurface
                          : context.glass.textSecondary,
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
                    style: context.textStyles.bodySmall,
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
                    _openImportSheet(
                      slot: slot,
                      initialMode: CuetImportMode.newTest,
                    );
                  } else if (val == 'delete') {
                    _deleteSlotTest(slot);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'import',
                    child: Text('Add New Batch'),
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
  }
}
