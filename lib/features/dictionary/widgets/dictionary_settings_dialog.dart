import 'dart:io';
import 'dart:typed_data';

import '../../../core/widgets/dialog_snackbar_scope.dart';
import '../../../core/widgets/settings_list_conflict_dialog.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/database/dictionary_repository.dart';
import '../../../core/providers/core_lexicon_provider.dart';
import '../../../core/providers/flow_anchor.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/spell_check_activation.dart';
import '../../../core/providers/lexicon_categories_provider.dart';
import '../../../core/providers/lexicon_language_recalc_provider.dart';
import '../../../core/providers/spell_check_provider.dart';
import '../../../core/services/core_lexicon_service.dart';
import '../../../core/services/core_lexicon_validation.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/utils/file_picker_initial_directory.dart';
import '../../../core/utils/picker_location_memory.dart';
import '../../../core/utils/file_picker_session.dart';

/// Tooltip για το κουμπί «Επανέλεγχος Γλωσσών».
const _languageRecalcInfoTooltip =
    'Διατρέχει όλες τις λέξεις του λεξικού (χειροκίνητες και πλήρους λεξικού) '
    'και ξαναορίζει τη γλώσσα κάθε λέξης: ελληνικά, αγγλικά ή μικτή.\n\n'
    'Ενημερώνονται μόνο οι εγγραφές όπου η ταξινόμηση άλλαξε. '
    'Δεν αλλάζει ορθογραφία ούτε διαγράφει λέξεις.\n\n'
    'Χρήσιμο μετά από εισαγωγή λέξεων ή όταν οι ετικέτες γλώσσας φαίνονται λανθασμένες.';

/// Tooltip για το κουμπί «Εισαγωγή από αρχείο».
const _importTxtInfoTooltip =
    'Το κουμπί εισάγει λέξεις από ένα αρχείο .txt στο Πλήρες Λεξικό '
    'δηλαδή στη λίστα της Διαχείρισης λεξικού.\n'
    'Δεν αλλάζει:\n'
    '• το Λεξικό-Πυρήνας (ορθογραφικός έλεγχος στη μνήμη)\n'
    '• το πρόχειρο Λεξικό Χρήστη\n\n'
    'Η λογική είναι: ανεβάζουμε λέξεις → τις επεξεργαζόμαστε → '
    'εξάγουμε το νέο ενημερωμένο λεξικό';

/// Διάλογος ρυθμίσεων λεξικού: διαδρομές πηγής/εξαγωγής, εισαγωγές και compile.
class DictionarySettingsDialog extends ConsumerStatefulWidget {
  const DictionarySettingsDialog({
    super.key,
    required this.onImportTxt,
    required this.onCompile,
  });

  final Future<void> Function() onImportTxt;
  final Future<void> Function() onCompile;

  @override
  ConsumerState<DictionarySettingsDialog> createState() =>
      _DictionarySettingsDialogState();
}

class _DictionarySettingsDialogState
    extends ConsumerState<DictionarySettingsDialog>
    with DialogSnackbarHost {
  final _settings = SettingsService();
  late final TextEditingController _sourcePathCtrl;
  late final TextEditingController _exportPathCtrl;
  late final TextEditingController _lexiconCategoriesCtrl;
  bool _compileBusy = false;
  String _savedSourcePath = '';
  String _savedExportPath = '';
  String _savedLexiconCategories = '';

  @override
  void initState() {
    super.initState();
    _sourcePathCtrl = TextEditingController();
    _exportPathCtrl = TextEditingController();
    _lexiconCategoriesCtrl = TextEditingController();
    _loadPaths();
  }

  Future<void> _loadPaths() async {
    final s = await _settings.catalogs.getDictionarySourcePath();
    final e = await _settings.catalogs.getDictionaryExportPath();
    final c = await _settings.catalogs.getLexiconCategoriesRaw();
    if (!mounted) return;
    _sourcePathCtrl.text = s ?? '';
    _exportPathCtrl.text = e ?? '';
    _lexiconCategoriesCtrl.text = c;
    _savedSourcePath = _sourcePathCtrl.text.trim();
    _savedExportPath = _exportPathCtrl.text.trim();
    _savedLexiconCategories = _lexiconCategoriesCtrl.text.trim();
    setState(() {});
  }

  bool get _sourcePathDirty => _sourcePathCtrl.text.trim() != _savedSourcePath;

  bool get _exportPathDirty => _exportPathCtrl.text.trim() != _savedExportPath;

  bool get _lexiconCategoriesDirty =>
      _lexiconCategoriesCtrl.text.trim() != _savedLexiconCategories;

  /// Τα πεδία με πληκτρολογημένη τιμή που δεν έχει αποθηκευτεί ακόμη.
  List<String> get _unsavedFields => [
    if (_sourcePathDirty) 'Διαδρομή πηγής',
    if (_exportPathDirty) 'Διαδρομή εξαγωγής',
    if (_lexiconCategoriesDirty) 'Κατηγορίες λεξικού',
  ];

  void _markSourcePathSaved([String? value]) {
    _savedSourcePath = (value ?? _sourcePathCtrl.text).trim();
  }

  void _markLexiconCategoriesSaved([String? value]) {
    _savedLexiconCategories = (value ?? _lexiconCategoriesCtrl.text).trim();
  }

  @override
  void dispose() {
    _sourcePathCtrl.dispose();
    _exportPathCtrl.dispose();
    _lexiconCategoriesCtrl.dispose();
    super.dispose();
  }

  /// Ο βαρύς επανυπολογισμός τρέχει στον notifier· η ακύρωση και το ξέπλυμα
  /// της αλυσίδας λεξικού γίνονται εδώ, από το widget layer, ώστε να μη μείνει
  /// «dirty» κρίκος που θα ξεπλυθεί σύγχρονα μέσα σε επόμενο build.
  Future<void> _recalculateLanguages() async {
    await ref.read(lexiconLanguageRecalcProvider.notifier).recalculate();
    if (!mounted) return;
    if (ref.read(lexiconLanguageRecalcProvider)
        is! LexiconLanguageRecalcSuccess) {
      return;
    }
    ref.invalidate(coreLexiconProvider);
    ref.invalidate(spellCheckServiceProvider);
    flushLexiconProviderChain(ref);
    ref.read(lexiconMasterDataRevisionProvider.notifier).bump();
  }

  String _formatWordCount(int n) {
    if (n >= 1000) {
      final k = (n / 1000).round();
      return '~${k}k';
    }
    return n.toString();
  }

  Widget _coreLexiconStatusPanel(ThemeData theme) {
    final core = ref.watch(coreLexiconProvider);
    final String statusText;
    if (core.loaded && core.path != null) {
      statusText =
          '${core.path}\n${_formatWordCount(core.wordCount)} λέξεις στη μνήμη';
    } else {
      statusText = 'Δεν έχει φορτωθεί λεξικό-πυρήνας';
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Λεξικό-πυρήνας (ορθογραφία)',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            SelectableText(statusText, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  /// `true` όταν η διαδρομή γράφτηκε (και, αν δεν είναι κενή, φορτώθηκε).
  Future<bool> _saveSourcePath() async {
    final t = _sourcePathCtrl.text.trim();
    // Η ρύθμιση γράφεται στη βάση· αν το παράθυρο κλείσει στο μεταξύ, η
    // εφαρμογή πρέπει να δει την αλλαγή ούτως ή άλλως (`FlowAnchor`).
    final container = FlowAnchor.of(context).container;
    if (t.isEmpty) {
      await _settings.catalogs.setDictionarySourcePath(null);
      container.read(coreLexiconProvider.notifier).unload();
      // Χωρίς πυρήνα ο έλεγχος θα υπογράμμιζε σχεδόν κάθε λέξη: ο διακόπτης
      // σβήνει μαζί με το λεξικό, αντί να μείνει αναμμένος και να φανεί σαν
      // βλάβη. Ο χρήστης μπορεί να τον ξανανάψει όποτε θέλει — προειδοποιείται,
      // δεν εμποδίζεται.
      await SpellCheckActivation.disable(_settings);
      container.invalidate(enableSpellCheckProvider);
      container.invalidate(showDictionaryNavProvider);
      if (mounted) {
        _markSourcePathSaved('');
        setState(() {});
        showDialogSnackBar(
          const SnackBar(
            content: Text(
              'Αφαιρέθηκε η διαδρομή πυρήνα λεξικού. Ο ορθογραφικός έλεγχος '
              'απενεργοποιήθηκε — μπορείτε να τον ανάψετε ξανά από τις '
              'Ρυθμίσεις.',
            ),
            duration: Duration(seconds: 6),
          ),
        );
      }
      return true;
    }

    final validation = await validateCoreDictionaryFile(t);
    if (validation != null) {
      if (mounted) {
        showDialogSnackBar(SnackBar(content: Text(validation)));
      }
      return false;
    }

    final ok = await container
        .read(coreLexiconProvider.notifier)
        .loadFromDiskPath(t);
    if (!mounted) return ok;
    if (!ok) {
      final err =
          ref.read(coreLexiconProvider).lastError ?? 'Αποτυχία φόρτωσης.';
      showDialogSnackBar(SnackBar(content: Text(err)));
      return false;
    }
    _markSourcePathSaved(t);
    setState(() {});
    showDialogSnackBar(
      const SnackBar(
        content: Text('Αποθηκεύτηκε και φορτώθηκε λεξικό-πυρήνας'),
      ),
    );
    return true;
  }

  Future<bool> _saveExportPath() async {
    final t = _exportPathCtrl.text.trim();
    await _settings.catalogs.setDictionaryExportPath(t.isEmpty ? null : t);
    _savedExportPath = t;
    if (mounted) {
      setState(() {});
      showDialogSnackBar(
        const SnackBar(content: Text('Αποθηκεύτηκε διαδρομή εξαγωγής')),
      );
    }
    return true;
  }

  /// `true` όταν οι κατηγορίες γράφτηκαν.
  Future<bool> _saveLexiconCategories() async {
    final t = _lexiconCategoriesCtrl.text.trim();
    if (t.isEmpty) {
      if (mounted) {
        showDialogSnackBar(
          const SnackBar(
            content: Text(
              'Ορίστε τουλάχιστον μία κατηγορία (χωρισμένες με κόμμα)',
            ),
          ),
        );
      }
      return false;
    }
    final container = FlowAnchor.of(context).container;
    // Η λίστα γράφεται ολόκληρη και είναι κοινή για όλα τα μηχανήματα: αν
    // κάποιος πρόλαβε, ρωτιέται ο άνθρωπος αντί να σβηστεί η δουλειά του.
    final saved = await saveSettingsListWithConflictPrompt(
      context,
      listLabel: 'λίστα κατηγοριών',
      save: ({required force}) => _settings.catalogs.setLexiconCategories(
        t,
        expected: force ? null : _savedLexiconCategories,
      ),
    );
    container.invalidate(lexiconCategoriesProvider);
    if (!mounted) return saved;
    if (!saved) {
      final fresh = await _settings.catalogs.getLexiconCategoriesRaw();
      if (!mounted) return false;
      _lexiconCategoriesCtrl.text = fresh;
      _markLexiconCategoriesSaved(fresh);
      setState(() {});
      showDialogSnackBar(
        const SnackBar(
          content: Text(
            'Η αποθήκευση ακυρώθηκε — οι κατηγορίες ανανεώθηκαν με τα '
            'τρέχοντα στοιχεία. Ελέγξτε τα και δοκιμάστε ξανά.',
          ),
        ),
      );
      return false;
    }
    _markLexiconCategoriesSaved(t);
    setState(() {});
    showDialogSnackBar(
      const SnackBar(content: Text('Αποθηκεύτηκαν κατηγορίες λεξικού')),
    );
    return true;
  }

  /// Αποθηκεύει ό,τι έχει πληκτρολογηθεί και δεν έχει γραφτεί. `false` αν
  /// κάποιο πεδίο δεν γράφτηκε — το μήνυμά του έχει ήδη φανεί.
  Future<bool> _saveUnsaved() async {
    if (_sourcePathDirty && !await _saveSourcePath()) return false;
    if (_exportPathDirty && !await _saveExportPath()) return false;
    if (_lexiconCategoriesDirty && !await _saveLexiconCategories()) {
      return false;
    }
    return true;
  }

  /// Κλείσιμο με πληκτρολογημένες τιμές που δεν αποθηκεύτηκαν: ρωτά, αντί
  /// να τις χάσει σιωπηλά.
  Future<void> _closeAskingAboutUnsaved() async {
    final navigator = Navigator.of(context);
    final fields = _unsavedFields;
    if (fields.isEmpty) {
      navigator.pop();
      return;
    }
    final choice = await showDialog<_UnsavedChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Μη αποθηκευμένες αλλαγές'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Δεν έχουν αποθηκευτεί:'),
            const SizedBox(height: 8),
            for (final f in fields) Text('• $f'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedChoice.back),
            child: const Text('Επιστροφή'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedChoice.discard),
            child: const Text('Απόρριψη αλλαγών'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedChoice.save),
            child: const Text('Αποθήκευση'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _UnsavedChoice.discard:
        navigator.pop();
      case _UnsavedChoice.save:
        if (await _saveUnsaved() && mounted) navigator.pop();
      case _UnsavedChoice.back:
      case null:
        break;
    }
  }

  Future<void> _pickSaveSourcePath() async {
    const memory = PickerLocationMemory('lexicon_txt');
    final r = (await FilePickerSession.run(
      () async => FilePicker.pickFile(
        dialogTitle: 'Αρχείο λεξικού-πυρήνα (TXT)',
        type: FileType.custom,
        allowedExtensions: const ['txt'],
        initialDirectory: await memory.initialDirectory(
          pathHint: _sourcePathCtrl.text,
        ),
      ),
    )).value;
    final p = r?.path;
    if (p == null) return;
    await memory.remember(p);
    if (!mounted) return;

    setState(() => _compileBusy = true);
    try {
      final ok = await ref
          .read(coreLexiconProvider.notifier)
          .installFromExternalFile(p);
      if (!mounted) return;
      if (ok) {
        final path = CoreLexiconService.instance.state.path ?? p;
        _sourcePathCtrl.text = path;
        _markSourcePathSaved(path);
        showDialogSnackBar(
          const SnackBar(
            content: Text('Το λεξικό-πυρήνας αντιγράφηκε και φορτώθηκε'),
          ),
        );
      } else {
        final err =
            ref.read(coreLexiconProvider).lastError ?? 'Αποτυχία εγκατάστασης.';
        showDialogSnackBar(SnackBar(content: Text(err)));
      }
    } finally {
      if (mounted) setState(() => _compileBusy = false);
    }
  }

  Future<String> _defaultExportFileName() async {
    final db = await DatabaseHelper.instance.database;
    final digram = await DictionaryRepository(db).exportLanguageDigram();
    return 'dictionary_compile_$digram.txt';
  }

  Future<String?> _exportPickerInitialDirectory() async {
    final dictDir = AppConfig.portableDictionariesDirectory;
    if (await Directory(dictDir).exists()) {
      return dictDir;
    }
    return initialDirectoryForFilePicker(_exportPathCtrl.text.trim());
  }

  Future<void> _pickSaveExportPath() async {
    final existing = _exportPathCtrl.text.trim();
    final fileName = existing.isNotEmpty
        ? existing.replaceAll(r'\', '/').split('/').last
        : await _defaultExportFileName();

    final p = (await FilePickerSession.run(
      () async => FilePicker.saveFile(
        dialogTitle: 'Αρχείο εξαγωγής Compile (TXT)',
        fileName: fileName,
        initialDirectory: await _exportPickerInitialDirectory(),
        bytes: Uint8List(0),
      ),
    )).value?.toFilePath();
    if (p == null) return;
    _exportPathCtrl.text = p;
    await _saveExportPath();
    if (mounted) setState(() {});
  }

  Future<void> _runCompile() async {
    // Η εξαγωγή διαβάζει την αποθηκευμένη διαδρομή: μια νέα πληκτρολογημένη
    // γράφεται πρώτα, ώστε το αρχείο να πάει εκεί που δείχνει το πεδίο.
    if (_exportPathDirty && !await _saveExportPath()) return;
    if (!mounted) return;
    setState(() => _compileBusy = true);
    try {
      await widget.onCompile();
    } finally {
      if (mounted) setState(() => _compileBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recalc = ref.watch(lexiconLanguageRecalcProvider);
    final recalcLoading = recalc is LexiconLanguageRecalcLoading;
    final recalcProgress = switch (recalc) {
      LexiconLanguageRecalcLoading(:final progress) => progress,
      _ => 0.0,
    };

    ref.listen<LexiconLanguageRecalcState>(lexiconLanguageRecalcProvider, (
      prev,
      next,
    ) {
      if (next is LexiconLanguageRecalcSuccess) {
        showDialogSnackBar(
          const SnackBar(content: Text('Ολοκληρώθηκε ο επανέλεγχος γλωσσών')),
        );
        ref.read(lexiconLanguageRecalcProvider.notifier).acknowledge();
      } else if (next is LexiconLanguageRecalcError) {
        showDialogSnackBar(SnackBar(content: Text(next.message)));
        ref.read(lexiconLanguageRecalcProvider.notifier).acknowledge();
      }
    });

    final theme = Theme.of(context);

    return PopScope<Object?>(
      canPop: _unsavedFields.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeAskingAboutUnsaved();
      },
      child: DialogSnackbarScope(
        messengerKey: dialogMessengerKey,
        child: Center(
          child: AlertDialog(
            title: const Text('Ρυθμίσεις λεξικού'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (recalcLoading) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: recalcProgress.clamp(0.0, 1.0),
                          minHeight: 6,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: recalcLoading
                                ? null
                                : _recalculateLanguages,
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(
                              Icons.translate_outlined,
                              size: 18,
                            ),
                            label: const Text('Επανέλεγχος Γλωσσών'),
                          ),
                          const SizedBox(width: 2),
                          Tooltip(
                            message: _languageRecalcInfoTooltip,
                            preferBelow: false,
                            waitDuration: const Duration(milliseconds: 350),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.info_outline,
                                size: 18,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _coreLexiconStatusPanel(theme),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _sourcePathCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Διαδρομή πηγής TXT (ορθογραφία)',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.folder_open),
                          onPressed: _compileBusy ? null : _pickSaveSourcePath,
                        ),
                      ),
                      onSubmitted: (_) {
                        if (_sourcePathDirty) _saveSourcePath();
                      },
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _compileBusy || !_sourcePathDirty
                            ? null
                            : _saveSourcePath,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Αποθήκευση πηγής'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _exportPathCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Διαδρομή εξαγωγής Compile (TXT)',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.save_alt),
                          onPressed: _pickSaveExportPath,
                        ),
                      ),
                      onSubmitted: (_) => _saveExportPath(),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _exportPathDirty ? _saveExportPath : null,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Αποθήκευση εξαγωγής'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _lexiconCategoriesCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Κατηγορίες λεξικού (dropdown)',
                        hintText: 'Διαχωρίστε με κόμμα, π.χ. Γενική, Τεχνικός Όρος, Όνομα',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: !_lexiconCategoriesDirty
                            ? null
                            : _saveLexiconCategories,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Αποθήκευση κατηγοριών'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.tonal(
                          onPressed: () async {
                            await widget.onImportTxt();
                          },
                          child: const Text('Εισαγωγή από αρχείο'),
                        ),
                        Tooltip(
                          message: _importTxtInfoTooltip,
                          preferBelow: false,
                          waitDuration: const Duration(milliseconds: 350),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              Icons.info_outline,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        FilledButton(
                          onPressed: _compileBusy ? null : _runCompile,
                          child: _compileBusy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Εξαγωγή / Δημιουργία'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: _closeAskingAboutUnsaved,
                child: const Text('Κλείσιμο'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _UnsavedChoice { save, discard, back }
