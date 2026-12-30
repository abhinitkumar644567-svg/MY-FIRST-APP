import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../models/mock_test_models.dart';
import '../../../services/cuet_json_file_helper.dart';

/// Clean light glassmorphic `.json` upload drop zone + system file manager button.
///
/// Guards `DropTarget` to platforms supporting desktop/web drag-and-drop so
/// Android builds stay completely clean while offering tap-to-pick selection.
class JsonUploadDropZone extends StatefulWidget {
  const JsonUploadDropZone({
    super.key,
    required this.onFileLoaded,
    required this.onError,
    this.enabled = true,
    this.hasSelectedFile = false,
  });

  final ValueChanged<PickedJsonPayload> onFileLoaded;
  final ValueChanged<String> onError;
  final bool enabled;
  final bool hasSelectedFile;

  static bool get supportsOsDragDrop =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  @override
  State<JsonUploadDropZone> createState() => _JsonUploadDropZoneState();
}

class _JsonUploadDropZoneState extends State<JsonUploadDropZone> {
  bool _dragging = false;
  bool _picking = false;

  Future<void> _handlePickFile() async {
    if (!widget.enabled || _picking) return;
    setState(() => _picking = true);
    try {
      final payload = await CuetJsonFileHelper.pickJsonFile();
      if (payload != null && mounted) {
        widget.onFileLoaded(payload);
      }
    } on FormatException catch (e) {
      if (mounted) widget.onError(e.message);
    } catch (_) {
      if (mounted) {
        widget.onError('Could not open the selected file. Try again.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _handleDropDone(DropDoneDetails details) async {
    if (mounted) setState(() => _dragging = false);
    if (!widget.enabled || details.files.isEmpty) return;

    final file = details.files.first;
    final name = file.name.trim().isNotEmpty ? file.name.trim() : 'dropped.json';
    if (!CuetJsonFileHelper.isSupportedJsonFileName(name)) {
      if (mounted) {
        widget.onError(
          context.readL10n.t(
            'cuet.dropInvalidType',
            'Only .json files are supported.',
          ),
        );
      }
      return;
    }

    setState(() => _picking = true);
    try {
      final bytes = await file.readAsBytes();
      final payload = CuetJsonFileHelper.decodeJsonBytes(
        bytes,
        fileName: name,
        requireJsonExtension: true,
      );
      if (mounted) widget.onFileLoaded(payload);
    } on FormatException catch (e) {
      if (mounted) widget.onError(e.message);
    } catch (_) {
      if (mounted) {
        widget.onError('Could not read the dropped JSON file.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final supportsDrop = JsonUploadDropZone.supportsOsDragDrop;
    final primary = context.colors.primary;
    final borderColor = _dragging
        ? primary
        : primary.withValues(alpha: context.isDark ? 0.35 : 0.25);

    final zoneContent = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      decoration: BoxDecoration(
        color: _dragging
            ? primary.withValues(alpha: context.isDark ? 0.18 : 0.10)
            : context.glass.cardMuted.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: borderColor,
          width: _dragging ? 2.0 : 1.3,
        ),
        boxShadow: _dragging
            ? [
                BoxShadow(
                  color: primary.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedScale(
            scale: _dragging ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 160),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: context.isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(
                _dragging
                    ? CupertinoIcons.arrow_down_doc_fill
                    : CupertinoIcons.cloud_upload_fill,
                size: 24,
                color: primary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _dragging
                ? l10n.t(
                    'cuet.dropZoneActive',
                    'Drop your .json file to preview',
                  )
                : supportsDrop
                    ? l10n.t(
                        'cuet.dropZoneHint',
                        'Drag & drop .json file here or select below',
                      )
                    : l10n.t(
                        'cuet.dropZoneMobileHint',
                        'Tap below to choose a .json file from storage',
                      ),
            textAlign: TextAlign.center,
            style: context.textStyles.bodySmall?.copyWith(
              color: _dragging ? primary : context.glass.textSecondary,
              fontWeight: _dragging ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: (widget.enabled && !_picking) ? _handlePickFile : null,
            icon: _picking
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(CupertinoIcons.doc_fill, size: 17),
            label: Text(
              widget.hasSelectedFile
                  ? l10n.t('cuet.changeJsonFile', 'Choose Another File')
                  : l10n.t('cuet.selectJsonFile', 'Select JSON File'),
            ),
          ),
        ],
      ),
    );

    final interactive = InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: (widget.enabled && !_picking) ? _handlePickFile : null,
      child: zoneContent,
    );

    if (!supportsDrop) return interactive;

    return DropTarget(
      enable: widget.enabled && !_picking,
      onDragEntered: (_) {
        if (mounted) setState(() => _dragging = true);
      },
      onDragExited: (_) {
        if (mounted) setState(() => _dragging = false);
      },
      onDragDone: (details) => unawaited(_handleDropDone(details)),
      child: interactive,
    );
  }
}

/// Compact light glassmorphic preview card displaying selected file metadata,
/// detected subject/exam, question count, and validation warnings before upload.
class JsonFilePreviewCard extends StatelessWidget {
  const JsonFilePreviewCard({
    super.key,
    required this.preview,
    required this.mode,
    this.fileName,
    this.fileSizeLabel,
    this.targetTitle,
    this.existingDuplicateIds = const [],
    this.onClear,
  });

  final CuetParsedImport preview;
  final CuetImportMode mode;
  final String? fileName;
  final String? fileSizeLabel;
  final String? targetTitle;
  final List<String> existingDuplicateIds;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final validation = preview.validation;
    final hasWarnings =
        validation.warnings.isNotEmpty || existingDuplicateIds.isNotEmpty;
    final statusColor =
        hasWarnings ? Colors.amber.shade700 : Colors.green.shade600;
    final subjectLabel =
        (validation.detectedSubject?.trim().isNotEmpty == true)
            ? validation.detectedSubject!.trim()
            : preview.definition.subjectId;
    final examLabel = validation.detectedExam.trim().isNotEmpty
        ? validation.detectedExam.trim()
        : 'CUET UG';

    return GlassSurface(
      borderRadius: 16,
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  hasWarnings
                      ? CupertinoIcons.exclamationmark_triangle_fill
                      : CupertinoIcons.checkmark_seal_fill,
                  size: 18,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileName?.isNotEmpty == true
                          ? fileName!
                          : preview.definition.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        if (fileSizeLabel != null && fileSizeLabel!.isNotEmpty)
                          fileSizeLabel!,
                        subjectLabel,
                        examLabel,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.labelSmall,
                    ),
                  ],
                ),
              ),
              if (onClear != null)
                IconButton(
                  tooltip: 'Clear',
                  onPressed: onClear,
                  icon: Icon(
                    CupertinoIcons.xmark_circle_fill,
                    size: 19,
                    color: context.glass.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              l10n.t(
                'cuet.questionsReady',
                '{count} questions ready',
                params: {'count': '${validation.questionCount}'},
              ),
              style: context.textStyles.labelSmall?.copyWith(
                color: statusColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '4-option check: ${validation.fourOptionCount}/${validation.questionCount}'
            '${existingDuplicateIds.isNotEmpty ? ' · ${existingDuplicateIds.length} duplicate ID${existingDuplicateIds.length == 1 ? '' : 's'} already in target' : ''}',
            style: context.textStyles.bodySmall,
          ),
          for (final w in validation.warnings.take(4))
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '• $w',
                style: context.textStyles.bodySmall?.copyWith(
                  color: Colors.amber.shade900,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
