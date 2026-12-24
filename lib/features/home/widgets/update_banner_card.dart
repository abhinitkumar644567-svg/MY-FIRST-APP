import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/app_update_info.dart';
import '../../../services/app_update_service.dart';

/// Clean Liquid Glass Home Screen update banner supporting optional dismiss,
/// force-update lock, live download progress bar, SHA-256 check status, and
/// Android "Install unknown apps" permission handoff.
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

  @override
  Widget build(BuildContext context) {
    final busy = progress.stage == UpdateInstallStage.downloading ||
        progress.stage == UpdateInstallStage.verifying;
    final needsPerm = progress.stage == UpdateInstallStage.permissionNeeded;
    final failed = progress.stage == UpdateInstallStage.failed;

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
                          ? 'Required Update Available'
                          : 'New Update Available',
                      style: context.textStyles.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      info.displayVersion,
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
                  tooltip: 'Later',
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
            Text(
              progress.stage == UpdateInstallStage.downloading
                  ? 'Downloading ${progress.sizeLabel}...'
                  : (progress.message ?? ''),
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
                    label: 'Open Settings',
                    icon: CupertinoIcons.settings,
                    onPressed: onOpenPermissionSettings,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onUpdatePressed,
                  child: const Text('Install'),
                ),
              ],
            )
          else
            PrimaryButton(
              label: busy
                  ? (progress.stage == UpdateInstallStage.verifying
                      ? 'Verifying...'
                      : 'Downloading...')
                  : failed
                      ? 'Retry Update'
                      : 'Update Now',
              icon: CupertinoIcons.arrow_down_to_line,
              isLoading: busy,
              onPressed: busy ? null : onUpdatePressed,
            ),
          const SizedBox(height: 5),
          Text(
            'Your data stays intact. Android asks one tap to confirm install.',
            style: context.textStyles.labelSmall?.copyWith(fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}
