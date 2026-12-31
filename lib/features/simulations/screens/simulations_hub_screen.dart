import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_notifier.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/press_scale.dart';
import '../../../models/simulation_item.dart';
import '../../../services/simulations_class10_seed.dart';
import '../../../services/simulations_class9_11_seed.dart';
import '../../../services/simulations_repository.dart';
import '../widgets/class_selector_bar.dart';
import 'simulation_runner_screen.dart';

class _SimSubjectSpec {
  const _SimSubjectSpec({
    required this.id,
    required this.label,
    required this.icon,
    required this.accent,
  });

  final String id;
  final String label;
  final IconData icon;
  final Color accent;
}

/// Clean light iOS glassmorphic Simulations Hub:
/// - Top animated sliding class selector (`9th`, `10th`, `11th`, `12th` — default `12th`).
/// - 4 clear subject buttons: `Physics`, `Chemistry`, `Math`, and `Biology`.
/// - Offline-first seeded catalog with silent dynamic Firestore sync.
/// - Anchored ScrollController (`keepScrollOffset: true`) so switching classes
///   or subjects never jumps upward.
class SimulationsHubScreen extends StatefulWidget {
  const SimulationsHubScreen({super.key});

  @override
  State<SimulationsHubScreen> createState() => _SimulationsHubScreenState();
}

class _SimulationsHubScreenState extends State<SimulationsHubScreen> {
  final _repo = SimulationsRepository();
  final _scrollController = ScrollController(keepScrollOffset: true);

  int _selectedClass = 12;
  String _selectedSubject = 'physics';
  SimulationType? _typeFilter; // null = All
  List<SimulationItem> _allItems = const [];
  bool _loading = true;

  static const List<_SimSubjectSpec> _subjects = [
    _SimSubjectSpec(
      id: 'physics',
      label: 'Physics',
      icon: CupertinoIcons.scope,
      accent: AppColors.physics,
    ),
    _SimSubjectSpec(
      id: 'chemistry',
      label: 'Chemistry',
      icon: CupertinoIcons.lab_flask,
      accent: AppColors.chemistry,
    ),
    _SimSubjectSpec(
      id: 'math',
      label: 'Math',
      icon: CupertinoIcons.function,
      accent: AppColors.mathematics,
    ),
    _SimSubjectSpec(
      id: 'biology',
      label: 'Biology',
      icon: CupertinoIcons.leaf_arrow_circlepath,
      accent: AppColors.biology,
    ),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_loadCatalog());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<SimulationItem> _mergeWithClass10(List<SimulationItem> base) {
    final byId = <String, SimulationItem>{
      for (final item in class9SimulationsSeed) item.id: item,
      for (final item in class10SimulationsSeed) item.id: item,
      for (final item in class11SimulationsSeed) item.id: item,
      for (final item in base) item.id: item,
    };
    return byId.values.toList()..sort((a, b) => a.order.compareTo(b.order));
  }

  Future<void> _loadCatalog() async {
    try {
      final seed = await _repo.loadSeededCatalog();
      if (mounted) {
        setState(() {
          _allItems = _mergeWithClass10(seed);
          _loading = false;
        });
      }
      final synced = await _repo.syncFromFirestore();
      if (mounted) {
        setState(() => _allItems = _mergeWithClass10(synced));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        final l10n = context.readL10n;
        AppNotifier.showOnce(
          context,
          key: 'sim_catalog_load',
          isError: true,
          message: AppNotifier.sanitizeErrorMessage(
            e,
            fallback: l10n.t('sim.loadError', 'Could not load labs right now.'),
          ),
        );
      }
    }
  }

  _SimSubjectSpec get _activeSubject => _subjects.firstWhere(
        (s) => s.id == _selectedSubject,
        orElse: () => _subjects.first,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final activeSubject = _activeSubject;
    final filtered = SimulationsRepository.filter(
      items: _allItems,
      classLevel: _selectedClass,
      subjectId: _selectedSubject,
      type: _typeFilter,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Fixed-height header (never shifts when switching tabs)
                  SizedBox(
                    height: 58,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 20, 6),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: l10n.t('common.back', 'Back'),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(CupertinoIcons.chevron_back),
                          ),
                          Expanded(
                            child: Text(
                              l10n.t('sim.title', 'Interactive Labs'),
                              style: context.textStyles.headlineMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                    child: ClassSelectorBar(
                      selectedClass: _selectedClass,
                      onSelected: (level) {
                        if (level == _selectedClass) return;
                        setState(() => _selectedClass = level);
                      },
                    ),
                  ),
                  // 4 Clear Subject Buttons: Physics, Chemistry, Math, Biology
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Row(
                      children: _subjects.map((subj) {
                        final isSelected = subj.id == _selectedSubject;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: subj.id == 'biology' ? 0 : 8,
                            ),
                            child: PressScale(
                              onTap: () {
                                if (subj.id == _selectedSubject) return;
                                setState(() => _selectedSubject = subj.id);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 11,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? subj.accent
                                      : context.glass.cardSurface,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isSelected
                                        ? subj.accent
                                        : context.glass.cardBorder,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      subj.icon,
                                      size: 18,
                                      color: isSelected
                                          ? Colors.white
                                          : subj.accent,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      AppStrings.subjectShort(
                                        subj.id,
                                        l10n.languageCode,
                                        subj.label,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: isSelected
                                            ? Colors.white
                                            : context.colors.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  if (_allItems.any((e) => e.classLevel == _selectedClass))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterPill(
                              label: l10n.t('sim.filterAll', 'All'),
                              selected: _typeFilter == null,
                              accent: activeSubject.accent,
                              onTap: () => setState(() => _typeFilter = null),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: l10n.t('sim.filterPhet', 'Labs & PhET'),
                              selected: _typeFilter == SimulationType.phet,
                              accent: activeSubject.accent,
                              onTap: () => setState(
                                () => _typeFilter = SimulationType.phet,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: l10n.t(
                                'sim.filterDerivations',
                                'Derivations',
                              ),
                              selected: _typeFilter ==
                                  SimulationType.interactiveDerivation,
                              accent: activeSubject.accent,
                              onTap: () => setState(
                                () => _typeFilter =
                                    SimulationType.interactiveDerivation,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: _loading
                        ? const Center(
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          )
                        : filtered.isEmpty
                            ? (_typeFilter != null
                                ? _buildEmpty(context)
                                : _buildComingSoon(context, activeSubject))
                            : ListView.separated(
                                key: PageStorageKey(
                                  'sim_hub_${_selectedClass}_${_selectedSubject}_${_typeFilter?.name ?? "all"}',
                                ),
                                    controller: _scrollController,
                                    physics: const ClampingScrollPhysics(),
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      2,
                                      20,
                                      28,
                                    ),
                                    itemCount: filtered.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 10),
                                    itemBuilder: (context, index) {
                                      final item = filtered[index];
                                      return PressScale(
                                        onTap: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  SimulationRunnerScreen(
                                                item: item,
                                                accentColor:
                                                    activeSubject.accent,
                                              ),
                                            ),
                                          );
                                        },
                                        child: ElevatedSurfaceCard(
                                          borderRadius: 20,
                                          padding: const EdgeInsets.all(15),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 42,
                                                height: 42,
                                                decoration: BoxDecoration(
                                                  color: activeSubject.accent
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(13),
                                                ),
                                                child: Icon(
                                                  item.isDerivation
                                                      ? CupertinoIcons
                                                          .doc_text_search
                                                      : CupertinoIcons.play_fill,
                                                  size: 18,
                                                  color: activeSubject.accent,
                                                ),
                                              ),
                                              const SizedBox(width: 13),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      AppStrings.simulationTitle(
                                                        item,
                                                        l10n.languageCode,
                                                      ),
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: context
                                                          .textStyles.titleSmall
                                                          ?.copyWith(
                                                        fontSize: 14.5,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      AppStrings
                                                          .simulationSubtitle(
                                                        item,
                                                        l10n.languageCode,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: context
                                                          .textStyles.bodySmall,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Icon(
                                                CupertinoIcons.chevron_right,
                                                size: 15,
                                                color:
                                                    context.glass.textTertiary,
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildComingSoon(BuildContext context, _SimSubjectSpec subject) {
    final l10n = context.l10n;
    final subjectLabel = AppStrings.subjectName(
      subject.id,
      l10n.languageCode,
      subject.label,
    );
    return ListView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        GlassSurface(
          borderRadius: 24,
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: subject.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(subject.icon, size: 26, color: subject.accent),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.t(
                  'sim.comingSoonTitle',
                  'Class ${_selectedClass}th ${subject.label}',
                  params: {
                    'level': '$_selectedClass',
                    'subject': subjectLabel,
                  },
                ),
                style: context.textStyles.headlineSmall,
              ),
              const SizedBox(height: 6),
              Text(
                l10n.t(
                  'sim.comingSoonBody',
                  'Interactive labs for Class ${_selectedClass}th are coming soon.',
                  params: {'level': '$_selectedClass'},
                ),
                textAlign: TextAlign.center,
                style: context.textStyles.bodySmall,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => setState(() => _selectedClass = 12),
                style: FilledButton.styleFrom(backgroundColor: subject.accent),
                child: Text(
                  l10n.t('sim.exploreClass12', 'Explore Class 12th'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          context.t('sim.empty', 'No labs found in this section yet.'),
          style: context.textStyles.bodyMedium,
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.16)
              : context.glass.cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : context.glass.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? accent : context.glass.textSecondary,
          ),
        ),
      ),
    );
  }
}
