import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/app_update_info.dart';
import '../../../services/app_update_service.dart';

/// Clean Liquid Glass Home Screen update banner supporting optional dismiss,
/// force-update lock, live download progress bar, SHA-256 check status,
/// localized labels, and Android "Install unknown apps" permission handoff.
class UpdateBannerCard extends StatelessWidget {
  const UpdateBannerCard({
    super.key,
    required this.info,
    required this.progress,
    required this.onUpdatePressed,
    required this.onDismiss,
    required this.onOpenPermissionSettings,
  });

  final AppUpdateInfo info;
  final UpdateProgress progress;
  final VoidCallback onUpdatePressed;
  final VoidCallback onDismiss;
  final VoidCallback onOpenPermissionSettings;

  String _statusMessage(BuildContext context) {
    final l10n = context.l10n;
    if (progress.stage == UpdateInstallStage.downloading) {
      if (progress.downloadedBytes <= 0) {
        return l10n.t('update.connecting', 'Connecting to release server...');
      }
      return l10n.t(
        'update.downloading',
        'Downloading ${progress.sizeLabel}...',
        params: {'size': progress.sizeLabel},
      );
    }
    return switch (progress.message) {
      'checksum_mismatch' => l10n.t(
          'update.checksumMismatch',
          'Security checksum mismatch. Please retry the download.',
        ),
      'permission_needed' => l10n.t(
          'update.permissionNeeded',
          'Allow "Install unknown apps" for AARTAV, then tap Install.',
        ),
      'launching_installer' => l10n.t(
          'update.launchingInstaller',
          'Opening Android installer — tap Update once to keep all data.',
        ),
      'confirm_installer' => l10n.t(
          'update.confirmInstaller',
          'Confirm once in Android installer to finish updating.',
        ),
      'timeout' => l10n.t(
          'update.timeout',
          'Connection timed out. Please retry.',
        ),
      'offline' => l10n.t(
          'update.offline',
          'No internet connection. Please reconnect and retry.',
        ),
      'download_failed' => l10n.t(
          'update.downloadFailed',
          'Could not download update right now. Please retry.',
        ),
      'Verifying SHA-256 checksum...' => l10n.t(
          'update.verifyingLong',
          'Verifying security checksum...',
        ),
      _ => progress.stage == UpdateInstallStage.verifying
          ? l10n.t('update.verifyingLong', 'Verifying security checksum...')
          : (progress.stage == UpdateInstallStage.failed
              ? l10n.t(
                  'update.downloadFailed',
                  'Could not download update right now. Please retry.',
                )
              : ''),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = progress.stage == UpdateInstallStage.downloading ||
        progress.stage == UpdateInstallStage.verifying;
    final needsPerm = progress.stage == UpdateInstallStage.permissionNeeded;
    final failed = progress.stage == UpdateInstallStage.failed;
    final statusMsg = _statusMessage(context);

    return GlassSurface(
      borderRadius: 22,
      padding: const EdgeInsets.all(15),
      borderColor: info.forceUpdate
          ? context.colors.error.withValues(alpha: 0.5)
          : context.colors.primary.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0EA5E9), Color(0xFF9333EA)],
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  CupertinoIcons.arrow_down_circle_fill,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.forceUpdate
                          ? l10n.t(
                              'update.requiredAvailable',
                              'Required Update Available',
                            )
                          : l10n.t(
                              'update.newAvailable',
                              'New Update Available',
                            ),
                      style: context.textStyles.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      info.displayVersion,
                      textDirection: TextDirection.ltr,
                      style: context.textStyles.labelSmall?.copyWith(
                        color: context.colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (!info.forceUpdate && !busy)
                IconButton(
                  tooltip: l10n.t('profile.later', 'Later'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onDismiss,
                  icon: Icon(
                    CupertinoIcons.xmark,
                    size: 16,
                    color: context.glass.textSecondary,
                  ),
                ),
            ],
          ),
          if (info.changelog.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              info.changelog,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.bodySmall,
            ),
          ],
          if (busy ||
              progress.stage == UpdateInstallStage.launchingInstaller ||
              needsPerm ||
              failed) ...[
            const SizedBox(height: 10),
            if (busy) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress.progress > 0 ? progress.progress : null,
                  minHeight: 6,
                  backgroundColor: context.glass.cardMuted,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    context.colors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 5),
            ],
            if (statusMsg.isNotEmpty)
              Text(
                statusMsg,
                style: context.textStyles.labelSmall?.copyWith(
                  color: failed
                      ? context.colors.error
                      : context.glass.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
          const SizedBox(height: 10),
          if (needsPerm)
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    label: l10n.t('update.openSettings', 'Open Settings'),
                    icon: CupertinoIcons.settings,
                    onPressed: onOpenPermissionSettings,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onUpdatePressed,
                  child: Text(l10n.t('update.install', 'Install')),
                ),
              ],
            )
          else
            PrimaryButton(
              label: busy
                  ? (progress.stage == UpdateInstallStage.verifying
                      ? l10n.t('update.verifying', 'Verifying...')
                      : l10n.t('update.downloadingShort', 'Downloading...'))
                  : failed
                      ? l10n.t('update.retry', 'Retry Update')
                      : l10n.t('update.updateNow', 'Update Now'),
              icon: CupertinoIcons.arrow_down_to_line,
              isLoading: busy,
              onPressed: busy ? null : onUpdatePressed,
            ),
          const SizedBox(height: 5),
          Text(
            l10n.t(
              'update.hint',
              'Your data stays intact. Android asks one tap to confirm install.',
            ),
            style: context.textStyles.labelSmall?.copyWith(fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}

/// Clean glassmorphic modal update dialog shown once on app entry when a newer
/// signed release APK is detected. Shows "Update Now", live progress bar, and
/// localized status messages with zero raw URLs or debug tags.
class UpdateDialog {
  UpdateDialog._();

  static Future<void> show({
    required BuildContext context,
    required AppUpdateInfo info,
    required Future<void> Function(ValueChanged<UpdateProgress> onProgress)
        onStartUpdate,
    required VoidCallback onDismiss,
    required VoidCallback onOpenPermissionSettings,
  }) {
    var progress = const UpdateProgress(stage: UpdateInstallStage.idle);
    return showDialog<void>(
      context: context,
      barrierDismissible: !info.forceUpdate,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDialogState) {
          final busy = progress.stage == UpdateInstallStage.downloading ||
              progress.stage == UpdateInstallStage.verifying;
          return PopScope(
            canPop: !info.forceUpdate && !busy,
            child: Dialog(
              backgroundColor: Colors.transparent,
              elevation: 0,
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              child: UpdateBannerCard(
                info: info,
                progress: progress,
                onUpdatePressed: () async {
                  await onStartUpdate((p) {
                    if (dlgCtx.mounted) {
                      setDialogState(() => progress = p);
                    }
                  });
                },
                onDismiss: () {
                  onDismiss();
                  if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
                },
                onOpenPermissionSettings: onOpenPermissionSettings,
              ),
            ),
          );
        },
      ),
    );
  }
}
