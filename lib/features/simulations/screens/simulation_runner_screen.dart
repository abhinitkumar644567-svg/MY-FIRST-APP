import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/math_renderer.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/simulation_item.dart';
import '../widgets/simulation_canvas.dart';

/// Unified runner supporting:
/// - `type: 'phet'` with embedded WebView + smooth hardware back navigation +
///   instant offline CustomPainter fallback.
/// - `type: 'interactive_derivation'` with live canvas, parameter slider,
///   formula highlight, and interactive step-by-step derivation cards.
class SimulationRunnerScreen extends StatefulWidget {
  const SimulationRunnerScreen({
    super.key,
    required this.item,
    required this.accentColor,
  });

  final SimulationItem item;
  final Color accentColor;

  @override
  State<SimulationRunnerScreen> createState() => _SimulationRunnerScreenState();
}

class _SimulationRunnerScreenState extends State<SimulationRunnerScreen>
    with SingleTickerProviderStateMixin {
  WebViewController? _webController;
  bool _webLoading = true;
  bool _webError = false;
  bool _showOfflineLab = false;

  late double _paramValue;
  int _activeStep = 0;
  bool _showAllSteps = false;
  late final AnimationController _animController;

  bool get _canUseWebView =>
      widget.item.hasExternalSim &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _paramValue = widget.item.parameterDefault
        .clamp(widget.item.parameterMin, widget.item.parameterMax);
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    if (_canUseWebView) {
      _initWebView();
    } else {
      _webLoading = false;
      _showOfflineLab = true;
    }
  }

  void _initWebView() {
    try {
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFFF6F9FC))
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageStarted: (_) {
              if (mounted) {
                setState(() {
                  _webLoading = true;
                  _webError = false;
                });
              }
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _webLoading = false);
            },
            onWebResourceError: (_) {
              if (mounted) {
                setState(() {
                  _webLoading = false;
                  _webError = true;
                });
                final l10n = context.readL10n;
                AppNotifier.showOnce(
                  context,
                  key: 'sim_offline_${widget.item.id}',
                  message: l10n.t(
                    'sim.offlineToast',
                    'Offline mode active — interactive visual lab ready below.',
                  ),
                );
              }
            },
          ),
        )
        ..loadRequest(Uri.parse(widget.item.url!));
      _webController = ctrl;
    } catch (_) {
      _webLoading = false;
      _webError = true;
      _showOfflineLab = true;
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _handleBackNavigation() async {
    final ctrl = _webController;
    if (!_showOfflineLab && ctrl != null) {
      try {
        if (await ctrl.canGoBack()) {
          await ctrl.goBack();
          return;
        }
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _openInBrowser() async {
    final url = widget.item.url;
    if (url == null || url.isEmpty) return;
    final l10n = context.readL10n;
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        AppNotifier.showOnce(
          context,
          key: 'sim_browser_fail',
          isError: true,
          message: l10n.t(
            'sim.browserFail',
            'Could not open external browser.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        AppNotifier.showOnce(
          context,
          key: 'sim_browser_fail',
          isError: true,
          message: l10n.t(
            'sim.browserFail',
            'Could not open external browser.',
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final useWeb = _canUseWebView && !_showOfflineLab && !_webError;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBackNavigation());
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: AmbientBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                // Fixed-height light glassmorphic top bar
                SizedBox(
                  height: 58,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: l10n.t('common.back', 'Back'),
                          onPressed: _handleBackNavigation,
                          icon: const Icon(CupertinoIcons.chevron_back),
                        ),
                        Expanded(
                          child: Text(
                            AppStrings.simulationTitle(
                              widget.item,
                              l10n.languageCode,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.titleMedium,
                          ),
                        ),
                        if (widget.item.hasExternalSim) ...[
                          IconButton(
                            tooltip: _showOfflineLab
                                ? l10n.t(
                                    'sim.openLiveTooltip',
                                    'Open live simulation',
                                  )
                                : l10n.t(
                                    'sim.openLabTooltip',
                                    'Interactive lab view',
                                  ),
                            onPressed: () {
                              setState(() {
                                _showOfflineLab = !_showOfflineLab;
                                if (!_showOfflineLab && _webError) {
                                  _webError = false;
                                  _webController?.reload();
                                }
                              });
                            },
                            icon: Icon(
                              _showOfflineLab
                                  ? CupertinoIcons.globe
                                  : CupertinoIcons.slider_horizontal_3,
                              size: 19,
                              color: widget.accentColor,
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.t(
                              'sim.browserOpenTooltip',
                              'Open in browser',
                            ),
                            onPressed: _openInBrowser,
                            icon: const Icon(
                              CupertinoIcons.arrow_up_right_square,
                              size: 19,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: useWeb
                      ? _buildWebView(context)
                      : _buildInteractiveLab(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWebView(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            if (_webController != null) WebViewWidget(controller: _webController!),
            if (_webLoading)
              const Center(
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInteractiveLab(BuildContext context) {
    final l10n = context.l10n;
    final item = widget.item;
    final hasSteps = item.steps.isNotEmpty;

    return ListView(
      key: PageStorageKey('sim_runner_${item.id}'),
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      children: [
        if (_webError && item.hasExternalSim) ...[
          GlassSurface(
            borderRadius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.wifi_slash,
                  size: 18,
                  color: context.glass.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.t(
                      'sim.offlineBanner',
                      'Showing interactive visual view while offline.',
                    ),
                    style: context.textStyles.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: _openInBrowser,
                  child: Text(l10n.t('sim.browser', 'Browser')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        AnimatedBuilder(
          animation: _animController,
          builder: (_, _) => SimulationCanvas(
            kind: item.canvasKind,
            value: _paramValue,
            min: item.parameterMin,
            max: item.parameterMax,
            accentColor: widget.accentColor,
            animationPhase: _animController.value * 6.28318,
          ),
        ),
        const SizedBox(height: 14),
        GlassSurface(
          borderRadius: 22,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.parameterLabel,
                      style: context.textStyles.titleSmall,
                    ),
                  ),
                  Text(
                    '${_paramValue.toStringAsFixed(1)}${item.unit.isEmpty ? "" : " ${item.unit}"}',
                    textDirection: TextDirection.ltr,
                    style: context.textStyles.labelMedium?.copyWith(
                      fontFamily: MathFormulaView.mathFontFamily,
                      fontFamilyFallback: MathFormulaView.mathFontFallback,
                      color: widget.accentColor,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: widget.accentColor,
                  thumbColor: widget.accentColor,
                  inactiveTrackColor: widget.accentColor.withValues(alpha: 0.18),
                ),
                child: Slider(
                  value: _paramValue,
                  min: item.parameterMin,
                  max: item.parameterMax,
                  onChanged: (v) => setState(() => _paramValue = v),
                ),
              ),
            ],
          ),
        ),
        if (item.formula != null && item.formula!.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          GlassSurface(
            borderRadius: 22,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('sim.keyRelation', 'Key Relation'),
                  style: context.textStyles.labelSmall?.copyWith(
                    color: widget.accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                // Dedicated LTR math renderer: formulas, exponents/squares,
                // brackets, matrices & determinants stay outside translation.
                MathFormulaView(
                  formula: item.formula,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: context.colors.onSurface,
                ),
              ],
            ),
          ),
        ],
        if (item.id == 'c12_math_matrix_determinant_systems_explorer') ...[
          const SizedBox(height: 14),
          GlassSurface(
            borderRadius: 22,
            padding: const EdgeInsets.all(18),
            child: Builder(
              builder: (context) {
                final a = _paramValue.round();
                const b = 2;
                const c = 1;
                const d = 3;
                final det = (a * d) - (b * c);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MathMatrixView(
                      label: 'A =',
                      rows: [
                        ['$a', '$b'],
                        ['$c', '$d'],
                      ],
                      bracketColor: widget.accentColor,
                    ),
                    const SizedBox(height: 14),
                    MathDeterminantView(
                      label: 'det(A) =',
                      rows: [
                        ['$a', '$b'],
                        ['$c', '$d'],
                      ],
                      result: '= ($a)(3) - (2)(1) = $det',
                      barColor: widget.accentColor,
                    ),
                    const SizedBox(height: 12),
                    MathFormulaView(
                      formula: det != 0
                          ? 'A^-1 = (1/$det) adj(A),  X = A^-1 B'
                          : 'det(A) = 0 => singular (no A^-1)',
                      fontSize: 14.5,
                      color: widget.accentColor,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
        if (hasSteps) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                l10n.t('sim.stepGuide', 'Step-by-Step Guide'),
                style: context.textStyles.titleMedium,
              ),
              const Spacer(),
              TextButton(
                onPressed: () =>
                    setState(() => _showAllSteps = !_showAllSteps),
                child: Text(
                  _showAllSteps
                      ? l10n.t('sim.stepper', 'Stepper')
                      : l10n.t('sim.showAll', 'Show all'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_showAllSteps)
            ...List.generate(
              item.steps.length,
              (i) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _StepCard(
                  stepNumber: i + 1,
                  total: item.steps.length,
                  text: item.steps[i],
                  accent: widget.accentColor,
                ),
              ),
            )
          else ...[
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _StepCard(
                key: ValueKey('step_$_activeStep'),
                stepNumber: _activeStep + 1,
                total: item.steps.length,
                text: item.steps[_activeStep],
                accent: widget.accentColor,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _activeStep > 0
                        ? () => setState(() => _activeStep--)
                        : null,
                    child: Text(l10n.t('sim.previous', 'Previous')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PrimaryButton(
                    label: _activeStep < item.steps.length - 1
                        ? l10n.t('sim.nextStep', 'Next Step')
                        : l10n.t('sim.restart', 'Restart'),
                    onPressed: () {
                      setState(() {
                        if (_activeStep < item.steps.length - 1) {
                          _activeStep++;
                        } else {
                          _activeStep = 0;
                        }
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    super.key,
    required this.stepNumber,
    required this.total,
    required this.text,
    required this.accent,
  });

  final int stepNumber;
  final int total;
  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ElevatedSurfaceCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              '$stepNumber',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t(
                    'sim.stepOf',
                    'Step $stepNumber of $total',
                    params: {'current': '$stepNumber', 'total': '$total'},
                  ),
                  style: context.textStyles.labelSmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: context.textStyles.bodyMedium?.copyWith(
                    color: context.colors.onSurface,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
