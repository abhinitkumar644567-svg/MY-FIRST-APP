import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/mock_test_models.dart';
import '../../../services/cuet_json_file_helper.dart';
import '../../../services/cuet_mock_test_repository.dart';

/// Glassmorphic Admin sheet for uploading an entire folder of `.json` tests
/// OR multi-selecting multiple `.json` files via `file_picker` (`allowMultiple`).
///
/// Features:
/// - Auto-detects exam (`CUET_UG` / `CLASS_12`), subject (`physics`, `chemistry`,
///   `mathematics`, `biology`, `hindi`, `english`, `gat`, `general_test`), and
///   folder name — all manually overridable before uploading.
/// - Validates every file upfront (question count preview, duplicate-ID warning,
///   skip malformed files without aborting valid uploads).
/// - Chunked Firestore `WriteBatch` commits (`<= 400` ops) with per-file AND
///   overall progress bars.
class FolderBatchUploadSheet extends StatefulWidget {
  const FolderBatchUploadSheet({
    super.key,
    required this.uid,
    required this.repository,
    this.defaultExam = TestExamType.cuetUg,
    this.defaultSubjectId = 'physics',
  });

  final String uid;
  final CuetMockTestRepository repository;
  final TestExamType defaultExam;
  final String defaultSubjectId;

  static Future<FolderUploadResult?> show(
    BuildContext context, {
    required String uid,
    required CuetMockTestRepository repository,
    TestExamType defaultExam = TestExamType.cuetUg,
    String defaultSubjectId = 'physics',
  }) {
    return showModalBottomSheet<FolderUploadResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FolderBatchUploadSheet(
        uid: uid,
        repository: repository,
        defaultExam: defaultExam,
        defaultSubjectId: defaultSubjectId,
      ),
    );
  }

  @override
  State<FolderBatchUploadSheet> createState() => _FolderBatchUploadSheetState();
}

class _FolderBatchUploadSheetState extends State<FolderBatchUploadSheet> {
  List<FolderUploadBatchItem> _items = const [];
  late TestExamType _selectedExam;
  late String _selectedSubjectId;
  bool _applyManualOverride = false;
  final _folderCtrl = TextEditingController();
  CuetDuplicateStrategy _duplicateStrategy = CuetDuplicateStrategy.skip;

  bool _picking = false;
  bool _uploading = false;
  FolderUploadProgress? _progress;
  String? _errorText;

  static const _subjectChoices = <(String, String)>[
    ('physics', 'Physics (भौतिकी)'),
    ('chemistry', 'Chemistry (रसायन विज्ञान)'),
    ('mathematics', 'Mathematics (गणित)'),
    ('biology', 'Biology (जीव विज्ञान)'),
    ('science', 'Science (विज्ञान)'),
    ('social_science', 'Social Science (सामाजिक विज्ञान)'),
    ('hindi', 'Hindi (हिन्दी)'),
    ('english', 'English (अंग्रेजी)'),
    ('gat', 'GAT (General Aptitude Test)'),
    ('general_test', 'General Test'),
    ('general_awareness', 'GK & Current Affairs'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedExam = widget.defaultExam;
    _selectedSubjectId = _subjectChoices.any((e) => e.$1 == widget.defaultSubjectId)
        ? widget.defaultSubjectId
        : 'physics';
  }

  @override
  void dispose() {
    _folderCtrl.dispose();
    super.dispose();
  }

  int get _validCount => _items.where((i) => i.isValid).length;
  int get _invalidCount => _items.where((i) => !i.isValid).length;
  int get _totalValidQuestions =>
      _items.where((i) => i.isValid).fold(0, (acc, i) => acc + i.questionCount);

  void _applyPickedItems(List<FolderUploadBatchItem> picked) {
    if (picked.isEmpty) return;
    final firstValid = picked.firstWhere(
      (i) => i.isValid,
      orElse: () => picked.first,
    );
    setState(() {
      _items = picked;
      _errorText = null;
      _selectedExam = firstValid.detectedExam;
      if (_subjectChoices.any((e) => e.$1 == firstValid.detectedSubjectId)) {
        _selectedSubjectId = firstValid.detectedSubjectId;
      }
      if (_folderCtrl.text.trim().isEmpty && firstValid.folderName.isNotEmpty) {
        _folderCtrl.text = firstValid.folderName;
      }
    });
  }

  Future<void> _pickMultipleFiles() async {
    if (_picking || _uploading) return;
    setState(() {
      _picking = true;
      _errorText = null;
    });
    try {
      final picked = await CuetJsonFileHelper.pickMultipleJsonFiles(
        fallbackExam: _selectedExam,
        fallbackSubjectId: _selectedSubjectId,
      );
      if (mounted) _applyPickedItems(picked);
    } on FormatException catch (e) {
      if (mounted) setState(() => _errorText = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _errorText = 'Could not select JSON files.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _pickFolder() async {
    if (_picking || _uploading) return;
    setState(() {
      _picking = true;
      _errorText = null;
    });
    try {
      final picked = await CuetJsonFileHelper.pickJsonFolder(
        fallbackExam: _selectedExam,
        fallbackSubjectId: _selectedSubjectId,
      );
      if (mounted) _applyPickedItems(picked);
    } on UnsupportedError catch (e) {
      if (mounted) setState(() => _errorText = e.message);
    } on FormatException catch (e) {
      if (mounted) setState(() => _errorText = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorText =
              'Could not scan folder. Try "Select Multiple JSONs" instead.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _startUpload() async {
    if (_uploading || _validCount == 0) return;
    setState(() {
      _uploading = true;
      _errorText = null;
    });
    try {
      final res = await widget.repository.importFolderBatch(
        uid: widget.uid,
        items: _items,
        examOverride: _applyManualOverride ? _selectedExam : null,
        subjectOverride: _applyManualOverride ? _selectedSubjectId : null,
        folderNameOverride: _folderCtrl.text.trim(),
        duplicateStrategy: _duplicateStrategy,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _uploading = false;
          _errorText = AppNotifier.sanitizeErrorMessage(
            e,
            fallback: 'Batch upload failed. Try smaller batches.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canPickFolder = CuetJsonFileHelper.supportsFolderPicker;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.t('cuet.uploadFolder', 'Upload Folder / Batch JSONs'),
              style: context.textStyles.headlineMedium,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.t(
                'cuet.folderSubtitle',
                'Auto-detects exam, subject & folder. Invalid files are skipped without aborting valid uploads.',
              ),
              style: context.textStyles.bodySmall,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (canPickFolder) ...[
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: (_picking || _uploading) ? null : _pickFolder,
                      icon: const Icon(CupertinoIcons.folder_fill, size: 17),
                      label: Text(
                        l10n.t('cuet.selectFolder', 'Select Folder'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed:
                        (_picking || _uploading) ? null : _pickMultipleFiles,
                    icon: const Icon(
                      CupertinoIcons.doc_on_doc_fill,
                      size: 17,
                    ),
                    label: Text(
                      l10n.t(
                        'cuet.selectMultipleFiles',
                        'Select Multiple JSONs',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GlassSurface(
              borderRadius: 16,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Manual target override',
                          style: context.textStyles.titleSmall,
                        ),
                      ),
                      Switch.adaptive(
                        value: _applyManualOverride,
                        onChanged: _uploading
                            ? null
                            : (v) => setState(() => _applyManualOverride = v),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<TestExamType>(
                          initialValue: _selectedExam,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Exam',
                            isDense: true,
                          ),
                          items: TestExamType.values
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e,
                                  child: Text(e.label),
                                ),
                              )
                              .toList(),
                          onChanged: (_uploading || !_applyManualOverride)
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setState(() => _selectedExam = v);
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedSubjectId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Subject',
                            isDense: true,
                          ),
                          items: _subjectChoices
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e.$1,
                                  child: Text(
                                    e.$2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (_uploading || !_applyManualOverride)
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setState(() => _selectedSubjectId = v);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _folderCtrl,
                    enabled: !_uploading,
                    decoration: const InputDecoration(
                      labelText: 'Folder / Batch Name (optional)',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            if (_items.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    '$_validCount valid · $_totalValidQuestions Qs'
                    '${_invalidCount > 0 ? ' · $_invalidCount skipped' : ''}',
                    style: context.textStyles.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  SegmentedButton<CuetDuplicateStrategy>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: CuetDuplicateStrategy.skip,
                        label: Text('Skip Dup'),
                      ),
                      ButtonSegment(
                        value: CuetDuplicateStrategy.overwrite,
                        label: Text('Update'),
                      ),
                    ],
                    selected: {_duplicateStrategy},
                    onSelectionChanged: _uploading
                        ? null
                        : (sel) =>
                            setState(() => _duplicateStrategy = sel.first),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final item = _items[idx];
                    final ok = item.isValid;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: ok
                            ? Colors.green.withValues(alpha: 0.08)
                            : Colors.red.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: ok
                              ? Colors.green.withValues(alpha: 0.25)
                              : Colors.red.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            ok
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.exclamationmark_circle_fill,
                            size: 18,
                            color: ok ? Colors.green.shade700 : Colors.red.shade700,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  ok
                                      ? '${item.questionCount} Qs · ${_applyManualOverride ? _selectedExam.label : item.detectedExam.label} · ${_applyManualOverride ? _selectedSubjectId : item.detectedSubjectId}'
                                          '${item.duplicateCount > 0 ? ' · ${item.duplicateCount} dup' : ''}'
                                      : (item.errorMessage ?? 'Invalid JSON'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.bodySmall?.copyWith(
                                    color: ok ? null : Colors.red.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
            if (_uploading && _progress != null) ...[
              const SizedBox(height: 12),
              Text(
                'Overall (${_progress!.currentFileIndex}/${_progress!.totalFiles}): ${_progress!.currentFileName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textStyles.labelSmall,
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: _progress!.overallFraction,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 8),
              Text(
                _progress!.phaseLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textStyles.bodySmall,
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: _progress!.currentFileFraction,
                borderRadius: BorderRadius.circular(8),
              ),
            ],
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 14),
            PrimaryButton(
              label: _uploading
                  ? l10n.t('cuet.uploading', 'Uploading...')
                  : l10n.t(
                      'cuet.uploadBatchButton',
                      'Upload {count} Valid File(s)',
                      params: {'count': '$_validCount'},
                    ),
              isLoading: _uploading,
              onPressed:
                  (_uploading || _validCount == 0) ? null : _startUpload,
            ),
          ],
        ),
      ),
    );
  }
}
