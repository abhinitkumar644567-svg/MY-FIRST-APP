import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_subjects.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_surface.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../models/study_models.dart';
import '../../../services/firestore_service.dart';
import '../../../services/points_queue_service.dart';

/// Full Firestore CRUD notes manager scoped to `users/{uid}/notes`.
class NotesScreen extends StatefulWidget {
  const NotesScreen({
    super.key,
    required this.uid,
    this.initialSubjectId,
  });

  final String uid;
  final String? initialSubjectId;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _pointsQueue = const PointsQueueService();
  String? _filterSubjectId;
  Set<String> _claimedNoteEvents = const {};

  @override
  void initState() {
    super.initState();
    _filterSubjectId = widget.initialSubjectId;
    _loadClaimedNotes();
  }

  Future<void> _loadClaimedNotes() async {
    final ids = await _pointsQueue.loadClaimedIds(widget.uid);
    if (mounted) setState(() => _claimedNoteEvents = ids);
  }

  Future<void> _markNoteComplete(StudyNote note) async {
    final l10n = context.readL10n;
    final ok = await _pointsQueue.claimNoteComplete(
      uid: widget.uid,
      noteId: note.id,
    );
    if (!mounted) return;
    if (ok) {
      setState(() {
        _claimedNoteEvents = {..._claimedNoteEvents, 'note_${note.id}'};
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.t(
              'notes.bonusToast',
              '+10 bonus pts earned & queued for Leaderboard!',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _openEditor({StudyNote? existing}) async {
    final l10n = context.readL10n;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final bodyCtrl = TextEditingController(text: existing?.content ?? '');
    var subjectId =
        existing?.subjectId ?? _filterSubjectId ?? AppSubjects.all.first.id;
    var saving = false;
    final firestore = context.read<FirestoreService>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                6,
                20,
                MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null
                          ? l10n.t('notes.newNote', 'New Note')
                          : l10n.t('notes.editNote', 'Edit Note'),
                      style: sheetCtx.textStyles.headlineMedium,
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: subjectId,
                      decoration: InputDecoration(
                        labelText: l10n.t('notes.subject', 'Subject'),
                        prefixIcon: const Icon(CupertinoIcons.book, size: 18),
                      ),
                      items: AppSubjects.all
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                AppStrings.subjectName(
                                  s.id,
                                  l10n.languageCode,
                                  s.name,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setSheetState(() => subjectId = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: l10n.t('notes.titleLabel', 'Title'),
                        hintText: l10n.t(
                          'notes.titleHint',
                          'Key formulas for Rotational Motion',
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: bodyCtrl,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: l10n.t('notes.contentLabel', 'Note content'),
                        hintText: l10n.t(
                          'notes.contentHint',
                          'Write summaries, proofs, or reminders...',
                        ),
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 18),
                    PrimaryButton(
                      label: existing == null
                          ? l10n.t('notes.saveNote', 'Save Note')
                          : l10n.t('notes.updateNote', 'Update Note'),
                      isLoading: saving,
                      onPressed: () async {
                        final title = titleCtrl.text.trim();
                        final body = bodyCtrl.text.trim();
                        if (title.isEmpty || body.isEmpty) {
                          ScaffoldMessenger.of(sheetCtx).showSnackBar(
                            SnackBar(
                              content: Text(
                                l10n.t(
                                  'notes.validationError',
                                  'Please enter a title and content.',
                                ),
                              ),
                            ),
                          );
                          return;
                        }
                        setSheetState(() => saving = true);
                        try {
                          if (existing == null) {
                            await firestore.createNote(
                              uid: widget.uid,
                              subjectId: subjectId,
                              title: title,
                              content: body,
                            );
                          } else {
                            await firestore.updateNote(
                              uid: widget.uid,
                              noteId: existing.id,
                              subjectId: subjectId,
                              title: title,
                              content: body,
                            );
                          }
                          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        } catch (_) {
                          if (sheetCtx.mounted) {
                            setSheetState(() => saving = false);
                            ScaffoldMessenger.of(sheetCtx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  l10n.t(
                                    'notes.saveFailed',
                                    'Failed to save note.',
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    titleCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _confirmDelete(StudyNote note) async {
    final l10n = context.readL10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Text(l10n.t('notes.deleteTitle', 'Delete note?')),
        content: Text(
          l10n.t(
            'notes.deleteBody',
            'Remove "${note.title}" from your saved notes?',
            params: {'title': note.title},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: Text(l10n.t('common.cancel', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              l10n.t('common.delete', 'Delete'),
              style: TextStyle(color: context.colors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<FirestoreService>().deleteNote(
            uid: widget.uid,
            noteId: note.id,
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l10n.t('notes.deletedToast', 'Note deleted.')),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 5),
              persist: false,
            ),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final firestore = context.read<FirestoreService>();
    final l10n = context.l10n;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        backgroundColor: context.colors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(CupertinoIcons.plus),
        label: Text(l10n.t('notes.newNote', 'New Note')),
      ),
      body: AmbientBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(CupertinoIcons.chevron_back),
                    ),
                    Text(
                      l10n.t('notes.title', 'Notes'),
                      style: context.textStyles.headlineMedium,
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    _FilterChipItem(
                      label: l10n.t('common.all', 'All'),
                      selected: _filterSubjectId == null,
                      onTap: () => setState(() => _filterSubjectId = null),
                    ),
                    ...AppSubjects.all.map(
                      (s) => _FilterChipItem(
                        label: AppStrings.subjectName(
                          s.id,
                          l10n.languageCode,
                          s.name,
                        ),
                        selected: _filterSubjectId == s.id,
                        onTap: () => setState(() => _filterSubjectId = s.id),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: StreamBuilder<List<StudyNote>>(
                  stream: firestore.streamNotes(
                    widget.uid,
                    subjectId: _filterSubjectId,
                  ),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      );
                    }
                    final notes = snapshot.data ?? const [];
                    if (notes.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.doc_text,
                                size: 42,
                                color: context.glass.textTertiary,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                l10n.t('notes.emptyTitle', 'No notes yet'),
                                style: context.textStyles.titleMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                l10n.t(
                                  'notes.emptyBody',
                                  'Tap "New Note" to save revision summaries directly to Cloud Firestore.',
                                ),
                                textAlign: TextAlign.center,
                                style: context.textStyles.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
                      itemCount: notes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        final subject = AppSubjects.byId(note.subjectId);
                        final accent = context.isDark
                            ? Color.lerp(subject.accentColor, Colors.white, 0.2)!
                            : subject.accentColor;

                        return ElevatedSurfaceCard(
                          borderRadius: 20,
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: subject.accentColor.withValues(
                                        alpha: context.isDark ? 0.2 : 0.11,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      AppStrings.subjectName(
                                        subject.id,
                                        l10n.languageCode,
                                        subject.name,
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    DateFormat('MMM d')
                                        .format(note.updatedAt),
                                    style: context.textStyles.labelSmall,
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(
                                      CupertinoIcons.pencil,
                                      size: 16,
                                      color: context.glass.textSecondary,
                                    ),
                                    onPressed: () => _openEditor(existing: note),
                                  ),
                                  const SizedBox(width: 10),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(
                                      CupertinoIcons.trash,
                                      size: 16,
                                      color: context.colors.error,
                                    ),
                                    onPressed: () => _confirmDelete(note),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                note.title,
                                style: context.textStyles.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                note.content,
                                style: context.textStyles.bodyMedium,
                              ),
                              const SizedBox(height: 10),
                              Builder(
                                builder: (_) {
                                  final claimed = _claimedNoteEvents
                                      .contains('note_${note.id}');
                                  return Align(
                                    alignment: Alignment.centerRight,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: claimed
                                          ? null
                                          : () => _markNoteComplete(note),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: claimed
                                              ? context.glass.success
                                                  .withValues(alpha: 0.14)
                                              : context.glass.accentSoft,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              claimed
                                                  ? CupertinoIcons
                                                      .checkmark_circle_fill
                                                  : CupertinoIcons.rosette,
                                              size: 13,
                                              color: claimed
                                                  ? context.glass.success
                                                  : context.colors.primary,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              claimed
                                                  ? l10n.t(
                                                      'notes.completed',
                                                      'Completed (+10)',
                                                    )
                                                  : l10n.t(
                                                      'notes.markDone',
                                                      'Mark Done (+10 pts)',
                                                    ),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: claimed
                                                    ? context.glass.success
                                                    : context.colors.primary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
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

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        selectedColor: context.colors.primary,
        backgroundColor: context.glass.cardSurface,
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : context.colors.onSurface,
        ),
        side: BorderSide(
          color: selected ? context.colors.primary : context.glass.cardBorder,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
