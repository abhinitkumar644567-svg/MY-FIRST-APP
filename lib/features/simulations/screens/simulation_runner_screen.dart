import 'dart:async';
import 'dart:io';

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

enum SimLoadState {
  loading,
  online,
  transientError,
  offline,
}

/// Pure helper: ignores subresource/asset errors so one slow font, favicon,
/// or analytics request never marks an online user as offline.
bool isFatalSimulationError({required bool? isForMainFrame}) {
  return isForMainFrame == true;
}

/// Maps a confirmed main-frame load error + real connectivity check result to
/// either [SimLoadState.offline] (truly no internet) or
/// [SimLoadState.transientError] (online, retry directly inside WebView).
SimLoadState resolveSimulationFailureState({required bool hasInternet}) {
  return hasInternet ? SimLoadState.transientError : SimLoadState.offline;
}

/// Unified runner supporting:
/// - `type: 'phet'` online-first inside embedded WebView: ignores subresource
///   errors, verifies real internet connectivity on main-frame failure, shows
///   an inline Retry card on transient errors (never kicks to browser), and
///   only activates offline lab fallback when truly offline.
/// - `type: 'interactive_derivation'` with live canvas, parameter slider,
///   formula highlight, and interactive step-by-step derivation cards.
class SimulationRunnerScreen extends StatefulWidget {
  const SimulationRunnerScreen({
    super.key,
    required this.item,
    required this.accentColor,
    this.connectivityProbe,
  });

  final SimulationItem item;
  final Color accentColor;
  final Future<bool> Function()? connectivityProbe;

  @override
  State<SimulationRunnerScreen> createState() => _SimulationRunnerScreenState();
}

class _SimulationRunnerScreenState extends State<SimulationRunnerScreen>
    with SingleTickerProviderStateMixin {
  WebViewController? _webController;
  final _labScrollController = ScrollController(keepScrollOffset: true);

  SimLoadState _simState = SimLoadState.loading;
  bool _showOfflineLab = false;
  bool _checkingConnectivity = false;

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
      _simState = SimLoadState.online;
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
                setState(() => _simState = SimLoadState.loading);
              }
            },
            onPageFinished: (_) {
              if (mounted && _simState == SimLoadState.loading) {
                setState(() => _simState = SimLoadState.online);
              }
            },
            onWebResourceError: (error) {
              // Ignore subresource failures (fonts, favicons, analytics, CDN hiccups)
              // so an online user is never falsely marked offline!
              if (!isFatalSimulationError(isForMainFrame: error.isForMainFrame)) {
                return;
              }
              unawaited(_handleMainFrameFailure());
            },
          ),
        )
        ..loadRequest(Uri.parse(widget.item.url!));
      _webController = ctrl;
    } catch (_) {
      _simState = SimLoadState.transientError;
    }
  }

  Future<bool> _hasInternetConnection() async {
    final override = widget.connectivityProbe;
    if (override != null) return override();
    if (kIsWeb) return true;
    for (final host in const ['phet.colorado.edu', 'dns.google']) {
      try {
        final result = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 3));
        if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {
        // Try fallback host before declaring device offline.
      }
    }
    return false;
  }

  Future<void> _handleMainFrameFailure() async {
    if (!mounted || _checkingConnectivity) return;
    _checkingConnectivity = true;
    try {
      final hasInternet = await _hasInternetConnection();
      if (!mounted) return;
      final nextState = resolveSimulationFailureState(hasInternet: hasInternet);
      setState(() => _simState = nextState);

      final l10n = context.readL10n;
      if (nextState == SimLoadState.offline) {
        AppNotifier.showOnce(
          context,
          key: 'sim_offline_${widget.item.id}',
          message: l10n.t(
            'sim.offlineToast',
            'No internet connection — interactive visual lab ready below.',
          ),
          cooldown: const Duration(seconds: 20),
        );
      } else {
        AppNotifier.showOnce(
          context,
          key: 'sim_transient_${widget.item.id}',
          message: l10n.t(
            'sim.transientToast',
            'Simulation took too long to load. Tap Retry to reload.',
          ),
          cooldown: const Duration(seconds: 20),
        );
      }
    } finally {
      _checkingConnectivity = false;
    }
  }

  Future<void> _retryLiveSimulation() async {
    final url = widget.item.url;
    if (url == null || url.isEmpty) return;
    setState(() {
      _showOfflineLab = false;
      _simState = SimLoadState.loading;
    });
    final ctrl = _webController;
    if (ctrl != null) {
      await ctrl.loadRequest(Uri.parse(url));
    } else {
      _initWebView();
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    _labScrollController.dispose();
    super.dispose();
  }

  Future<void> _handleBackNavigation() async {
    final ctrl = _webController;
    if (!_showOfflineLab && _simState != SimLoadState.offline && ctrl != null) {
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
    final useWeb = _canUseWebView &&
        !_showOfflineLab &&
        _simState != SimLoadState.offline;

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
                            tooltip: (_showOfflineLab ||
                                    _simState == SimLoadState.offline)
                                ? l10n.t(
                                    'sim.openLiveTooltip',
                                    'Open live simulation',
                                  )
                                : l10n.t(
                                    'sim.openLabTooltip',
                                    'Interactive lab view',
                                  ),
                            onPressed: () {
                              if (_showOfflineLab ||
                                  _simState == SimLoadState.offline) {
                                unawaited(_retryLiveSimulation());
                              } else {
                                setState(() => _showOfflineLab = true);
                              }
                            },
                            icon: Icon(
                              (_showOfflineLab ||
                                      _simState == SimLoadState.offline)
                                  ? CupertinoIcons.globe
                                  : CupertinoIcons.slider_horizontal_3,
                              size: 19,
                              color: widget.accentColor,
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.t(
                              'sim.browserOpenTooltip',
                              'Browse / External',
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
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            if (_webController != null)
              WebViewWidget(controller: _webController!),
            if (_simState == SimLoadState.loading)
              const Center(
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            if (_simState == SimLoadState.transientError)
              Positioned.fill(
                child: Container(
                  color: context.colors.surface.withValues(alpha: 0.94),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(24),
                  child: GlassSurface(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.exclamationmark_circle,
                          size: 36,
                          color: widget.accentColor,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.t(
                            'sim.loadRetryTitle',
                            'Simulation could not finish loading',
                          ),
                          textAlign: TextAlign.center,
                          style: context.textStyles.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.t(
                            'sim.loadRetryBody',
                            'You appear to be online. Retry inside the app or switch to the interactive visual lab.',
                          ),
                          textAlign: TextAlign.center,
                          style: context.textStyles.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        PrimaryButton(
                          label: l10n.t('common.retry', 'Retry'),
                          icon: CupertinoIcons.refresh,
                          onPressed: () => unawaited(_retryLiveSimulation()),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TextButton(
                              onPressed: () =>
                                  setState(() => _showOfflineLab = true),
                              child: Text(
                                l10n.t('sim.interactiveLab', 'Interactive Lab'),
                              ),
                            ),
                            TextButton(
                              onPressed: _openInBrowser,
                              child: Text(l10n.t('sim.browser', 'Browser')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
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
      controller: _labScrollController,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      children: [
        if (_simState == SimLoadState.offline && item.hasExternalSim) ...[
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
                      'No internet connection. Showing interactive visual view.',
                    ),
                    style: context.textStyles.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(_retryLiveSimulation()),
                  child: Text(l10n.t('common.retry', 'Retry')),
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
    return GlassSurface(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Step $stepNumber of $total',
              style: context.textStyles.labelSmall?.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            text,
            style: context.textStyles.bodyMedium?.copyWith(
              color: context.colors.onSurface,
              height: 1.48,
            ),
          ),
        ],
      ),
    );
  }
}
