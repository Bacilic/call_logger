import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/database/database_busy_timeout.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/utils/background_task.dart';
import '../../../core/widgets/info_hint_icon.dart';

/// Η επεξήγηση (i) της ενότητας «Αναμονή βάσης δεδομένων».
const String _databaseWaitExplanation =
    'Όταν η εφαρμογή ανοίγει τη βάση δεδομένων και τη βρίσκει πιασμένη '
    '(π.χ. την κρατά συνάδελφος που αποθηκεύει εκείνη τη στιγμή), περιμένει '
    'να ελευθερωθεί αντί να τα παρατήσει.\n'
    'Αναμονή: πόσα δευτερόλεπτα περιμένει σε κάθε προσπάθεια.\n'
    'Προσπάθειες: πόσες φορές ξαναδοκιμάζει πριν δείξει μήνυμα σφάλματος.\n'
    'Μεγαλύτερες τιμές βοηθούν σε αργό δίκτυο ή όταν πολλοί σταθμοί δουλεύουν '
    'μαζί· μικρότερες δείχνουν νωρίτερα το σφάλμα όταν η βάση πραγματικά δεν '
    'απαντά.';

/// Πόσο περιμένει η εφαρμογή μια πιασμένη βάση, και πόσες φορές ξαναδοκιμάζει.
///
/// Ζει στην καρτέλα του **αρχείου** των ρυθμίσεων βάσης: εκεί οδηγεί το
/// κουμπί της κόκκινης λωρίδας όταν η βάση δεν ανοίγει, δηλαδή ακριβώς τη
/// στιγμή που κάποιος θα ήθελε να αυξήσει την αναμονή.
///
/// Η ρύθμιση φυλάγεται σε αυτόν τον υπολογιστή και όχι μέσα στη βάση: τη
/// χρειάζεται η εφαρμογή *πριν* ανοίξει η βάση, και ένας σταθμός σε αργό
/// δίκτυο μπορεί να θέλει άλλες τιμές από τους υπόλοιπους.
class DatabaseOpenWaitSettingSection extends StatefulWidget {
  const DatabaseOpenWaitSettingSection({super.key});

  @override
  State<DatabaseOpenWaitSettingSection> createState() =>
      _DatabaseOpenWaitSettingSectionState();
}

class _DatabaseOpenWaitSettingSectionState
    extends State<DatabaseOpenWaitSettingSection> {
  final SettingsService _settings = SettingsService();

  int _timeoutSeconds = AppConfig.databaseOpenTimeoutSeconds;
  int _maxAttempts = AppConfig.databaseOpenMaxAttempts;
  String _databasePath = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    runBackgroundTask(_load());
  }

  Future<void> _load() async {
    final timeout = await _settings.catalogs.getDatabaseOpenTimeoutSeconds();
    final attempts = await _settings.catalogs.getDatabaseOpenMaxAttempts();
    final path = await _settings.getDatabasePath();
    if (!mounted) return;
    setState(() {
      _timeoutSeconds = timeout;
      _maxAttempts = attempts;
      _databasePath = path;
      _loading = false;
    });
  }

  Future<void> _save(int timeout, int attempts) async {
    await _settings.catalogs.setDatabaseOpenTimeoutSeconds(timeout);
    await _settings.catalogs.setDatabaseOpenMaxAttempts(attempts);
    if (!mounted) return;
    setState(() {
      _timeoutSeconds = timeout;
      _maxAttempts = attempts;
    });
  }

  Future<void> _edit() async {
    final saved = await showDatabaseOpenWaitDialog(
      context,
      timeoutSeconds: _timeoutSeconds,
      maxAttempts: _maxAttempts,
      onSave: _save,
    );
    if (saved != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Οι ρυθμίσεις ανοίγματος βάσης αποθηκεύτηκαν.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Αναμονή βάσης δεδομένων',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            const InfoHintIcon(message: _databaseWaitExplanation),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Ισχύει μόνο σε αυτόν τον υπολογιστή.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.timer_outlined, color: theme.colorScheme.primary),
          title: const Text('Αναμονή και Προσπάθειες'),
          subtitle: Text(
            _loading
                ? '…'
                : '${databaseOpenWaitLabel(_databasePath, configuredSeconds: _timeoutSeconds)} '
                      '• Προσπάθειες: $_maxAttempts',
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _loading ? null : _edit,
        ),
      ],
    );
  }
}

/// Ο διάλογος επεξεργασίας της αναμονής. Επιστρέφει `true` όταν αποθηκεύτηκε
/// κάτι (και η «Επαναφορά προεπιλογών» μετράει ως αποθήκευση).
Future<bool?> showDatabaseOpenWaitDialog(
  BuildContext context, {
  required int timeoutSeconds,
  required int maxAttempts,
  required Future<void> Function(int timeout, int attempts) onSave,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _DatabaseOpenWaitDialog(
      timeoutSeconds: timeoutSeconds,
      maxAttempts: maxAttempts,
      onSave: onSave,
    ),
  );
}

/// Τα πεδία ζουν όσο ζει ο διάλογος: κλείνουν μαζί του και όχι μόλις
/// επιστρέψει το `showDialog`, όσο ακόμη σβήνει στην οθόνη.
class _DatabaseOpenWaitDialog extends StatefulWidget {
  const _DatabaseOpenWaitDialog({
    required this.timeoutSeconds,
    required this.maxAttempts,
    required this.onSave,
  });

  final int timeoutSeconds;
  final int maxAttempts;
  final Future<void> Function(int timeout, int attempts) onSave;

  @override
  State<_DatabaseOpenWaitDialog> createState() =>
      _DatabaseOpenWaitDialogState();
}

class _DatabaseOpenWaitDialogState extends State<_DatabaseOpenWaitDialog> {
  late final TextEditingController _timeoutController = TextEditingController(
    text: '${widget.timeoutSeconds}',
  );
  late final TextEditingController _attemptsController = TextEditingController(
    text: '${widget.maxAttempts}',
  );
  String? _timeoutError;
  String? _attemptsError;

  final int _minTimeout = minimumDatabaseOpenTimeoutSeconds(network: false);
  final int _minNetworkTimeout = minimumDatabaseOpenTimeoutSeconds(
    network: true,
  );

  @override
  void dispose() {
    _timeoutController.dispose();
    _attemptsController.dispose();
    super.dispose();
  }

  Future<void> _saveAndClose(int timeout, int attempts) async {
    await widget.onSave(timeout, attempts);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _submit() async {
    final timeout = int.tryParse(_timeoutController.text.trim());
    final attempts = int.tryParse(_attemptsController.text.trim());
    final timeoutError =
        timeout == null || timeout < _minTimeout || timeout > 60
        ? 'Δώστε έγκυρη τιμή $_minTimeout-60 δευτερόλεπτα.'
        : null;
    final attemptsError = attempts == null || attempts < 1 || attempts > 5
        ? 'Δώστε έγκυρο πλήθος 1-5.'
        : null;
    if (timeoutError != null || attemptsError != null) {
      setState(() {
        _timeoutError = timeoutError;
        _attemptsError = attemptsError;
      });
      return;
    }
    await _saveAndClose(timeout!, attempts!);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Αναμονή βάσης δεδομένων'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _timeoutController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Αναμονή σε δευτερόλεπτα',
              helperText:
                  'Εύρος: $_minTimeout-60. Προεπιλογή: ${AppConfig.databaseOpenTimeoutSeconds}. '
                  'Σε βάση δικτύου η αναμονή είναι τουλάχιστον '
                  '$_minNetworkTimeout δευτερόλεπτα, ώστε να προλαβαίνει '
                  'όταν τη βάση την κρατά συνάδελφος.',
              helperMaxLines: 4,
              errorText: _timeoutError,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _attemptsController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Μέγιστες προσπάθειες',
              helperText:
                  'Εύρος: 1-5. Προεπιλογή: ${AppConfig.databaseOpenMaxAttempts}',
              errorText: _attemptsError,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => _saveAndClose(
            AppConfig.databaseOpenTimeoutSeconds,
            AppConfig.databaseOpenMaxAttempts,
          ),
          child: const Text('Επαναφορά προεπιλογών'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Ακύρωση'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Αποθήκευση')),
      ],
    );
  }
}
