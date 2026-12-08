import '../../../../core/widgets/dialog_snackbar_scope.dart';
import '../../../../core/widgets/draggable_dialog_shell.dart';

import 'package:flutter/material.dart';

import '../../../../core/database/database_helper.dart';
import '../../models/category_model.dart';
import '../../providers/category_directory_provider.dart';
import 'category_undo_snackbar.dart';

enum _EditSaveChoice { cancel, rename, newRow }

enum _CategoryFormDismissChoice { keep, discard, continueEditing }

/// Διάλογος προσθήκης ή επεξεργασίας κατηγορίας.
class CategoryFormDialog extends StatefulWidget {
  const CategoryFormDialog({
    super.key,
    this.initialCategory,
    required this.notifier,
  });

  final CategoryModel? initialCategory;
  final CategoryDirectoryNotifier notifier;

  /// Ο μοναδικός τρόπος ανοίγματος της φόρμας.
  ///
  /// Το Esc του Flutter κλείνει διάλογο μόνο όταν το κλικ έξω επιτρέπεται·
  /// με κλειστό εμπόδιο το Esc δεν φτάνει ποτέ στον φρουρό της φόρμας. Γι' αυτό
  /// το εμπόδιο μένει ανοιχτό και ο φρουρός (`PopScope`) αποφασίζει: με
  /// γραμμένο κείμενο ρωτά, χωρίς κείμενο κλείνει.
  static Future<void> show(
    BuildContext context, {
    CategoryModel? initialCategory,
    required CategoryDirectoryNotifier notifier,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CategoryFormDialog(
        initialCategory: initialCategory,
        notifier: notifier,
      ),
    );
  }

  @override
  State<CategoryFormDialog> createState() => _CategoryFormDialogState();
}

class _CategoryFormDialogState extends State<CategoryFormDialog>
    with DialogSnackbarHost {
  late final TextEditingController _controller;
  late final String _initialFieldText;

  void _onControllerChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    _initialFieldText = widget.initialCategory?.name ?? '';
    _controller = TextEditingController(text: _initialFieldText);
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  bool get _isEdit => widget.initialCategory != null;

  /// Αλλαγή ονόματος σε σχέση με την αρχική τιμή (ίδια σύγκριση με `_saveEnabled`).
  bool get _isDirty => _controller.text != _initialFieldText;

  /// Νέα κατηγορία: υποχρεωτικό μη κενό «Όνομα» πριν εμφανιστεί προειδοποίηση κλεισίματος.
  bool get _createHasRequiredFields => _controller.text.trim().isNotEmpty;

  bool get _shouldConfirmDismiss =>
      _isEdit ? _isDirty : _createHasRequiredFields;

  /// Αποθήκευση σε εξέλιξη: το κουμπί και το Enter σβήνουν, ώστε ένα δεύτερο
  /// πάτημα όσο αργεί η βάση να μη στείλει δεύτερη εγγραφή.
  bool _saving = false;

  /// Ενεργή αποθήκευση μόνο αν το πεδίο διαφέρει από το αρχικό και δεν είναι κενό (μετά το trim).
  bool get _saveEnabled => !_saving && _createHasRequiredFields && _isDirty;

  List<String> _changedFieldLabels() {
    if (_isDirty) return const ['Όνομα'];
    return const [];
  }

  Future<_CategoryFormDismissChoice?> _showDismissConfirmationDialog() async {
    final changes = _changedFieldLabels();
    return showDialog<_CategoryFormDismissChoice>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Μη αποθηκευμένες αλλαγές'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Έχουν γίνει αλλαγές:'),
                const SizedBox(height: 8),
                for (final label in changes) Text('• $label'),
                const SizedBox(height: 12),
                const Text('Θέλετε να γίνει:'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(ctx)
                    .pop(_CategoryFormDismissChoice.continueEditing),
            child: const Text('Επεξεργασία'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(ctx).pop(_CategoryFormDismissChoice.discard),
            child: const Text('Ακύρωση Αλλαγών'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(_CategoryFormDismissChoice.keep),
            child: const Text('Διατήρηση'),
          ),
        ],
      ),
    );
  }

  Future<void> _requestClose() async {
    if (!_shouldConfirmDismiss) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final choice = await _showDismissConfirmationDialog();
    if (!mounted ||
        choice == null ||
        choice == _CategoryFormDismissChoice.continueEditing) {
      return;
    }
    if (choice == _CategoryFormDismissChoice.discard) {
      Navigator.of(context).pop();
      return;
    }
    await _onSave();
  }

  /// Κουμπί «Ακύρωση»: κλείσιμο χωρίς διάλογο επιβεβαίωσης (εκούσια απόρριψη).
  void _cancelAndClose() {
    if (mounted) Navigator.of(context).pop();
  }

  void _showError(String message) {
    showDialogSnackBar(SnackBar(content: Text(message)));
  }

  /// Κλείνει τον διάλογο μετά από προσθήκη. Αν η προσθήκη επανέφερε διαγραμμένη
  /// κατηγορία, το μήνυμα πάει στην οθόνη από κάτω — μέσα στον διάλογο θα
  /// χανόταν μαζί του.
  void _closeAfterAdd({required bool restored}) {
    if (restored) {
      closeDialogWithSnackBar<void>(
        SnackBar(content: Text(kCategoryRestoredFromDeletedUserMessage)),
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _onSave() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _save();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final t = _controller.text.trim();
    if (t.isEmpty) {
      _showError('Συμπληρώστε όνομα κατηγορίας.');
      return;
    }
    final init = widget.initialCategory;
    if (init == null) {
      try {
        final restored = await widget.notifier.addCategory(t);
        if (!mounted) return;
        _closeAfterAdd(restored: restored);
      } catch (e) {
        _showError('$e');
      }
      return;
    }
    final initId = init.id;
    if (initId == null) return;
    if (DatabaseHelper.normalizeCategoryNameForLookup(t) ==
        DatabaseHelper.normalizeCategoryNameForLookup(init.name)) {
      if (!mounted) return;
      Navigator.of(context).pop();
      return;
    }
    final choice = await showDialog<_EditSaveChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Τρόπος αποθήκευσης'),
        content: const Text(
          'Το όνομα άλλαξε. Μετονομασία της τρέχουσας κατηγορίας (ενημέρωση κλήσεων με το ίδιο category_id) ή δημιουργία νέας εγγραφής;',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_EditSaveChoice.cancel),
            child: const Text('Ακύρωση'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_EditSaveChoice.newRow),
            child: const Text('Νέα κατηγορία'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_EditSaveChoice.rename),
            child: const Text('Μετονομασία'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == _EditSaveChoice.cancel) {
      return;
    }
    try {
      if (choice == _EditSaveChoice.rename) {
        await widget.notifier.renameCategory(initId, t);
        if (!mounted) return;
        Navigator.of(context).pop();
      } else {
        final restored = await widget.notifier.addCategory(t);
        if (!mounted) return;
        _closeAfterAdd(restored: restored);
      }
    } catch (e) {
      if (!mounted) return;
      _showError('$e');
    }
  }

  Future<void> _onDelete() async {
    final init = widget.initialCategory;
    final id = init?.id;
    if (init == null || id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Διαγραφή κατηγορίας'),
        content: Text('Σήμανση ως διαγραμμένη την κατηγορία «${init.name}»;'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Ακύρωση'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Διαγραφή'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.notifier.deleteByIds([id]);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    if (messenger != null) {
      CategoryUndoSnackBar.show(
        messenger,
        message: 'Σημειώθηκε ως διαγραμμένη: ${init.name}',
        onUndo: () {
          widget.notifier.undoLastDelete();
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Το φύλλο μηνυμάτων κρατά τα μηνύματα της φόρμας πάνω από το σκούρο
    // φόντο, και δίνει πίσω στον φρουρό το κλικ έξω και το Esc.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _requestClose();
      },
      child: DialogSnackbarScope(
        messengerKey: dialogMessengerKey,
        child: DraggableDialogShell(
          title: Text(_isEdit ? 'Επεξεργασία κατηγορίας' : 'Νέα κατηγορία'),
          builder: (titleHandle) => AlertDialog(
            title: titleHandle,
            content: SizedBox(
              width: 400,
              child: TextField(
                controller: _controller,
                decoration: const InputDecoration(
                  labelText: 'Όνομα',
                  border: OutlineInputBorder(),
                ),
                autofocus: true,
                onSubmitted: (_) {
                  if (_saveEnabled) _onSave();
                },
              ),
            ),
            actions: [
              if (_isEdit)
                TextButton(
                  onPressed: _onDelete,
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  child: const Text('Διαγραφή'),
                ),
              TextButton(
                onPressed: _cancelAndClose,
                child: const Text('Ακύρωση'),
              ),
              FilledButton(
                onPressed: _saveEnabled ? _onSave : null,
                child: const Text('Αποθήκευση'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
