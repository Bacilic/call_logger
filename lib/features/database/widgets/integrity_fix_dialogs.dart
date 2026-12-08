import 'package:flutter/material.dart';

import '../../../core/database/lock_diagnostic_service.dart';
import '../../../core/utils/search_text_normalizer.dart';
import '../../../core/utils/user_facing_error_messages.dart';
import '../../../core/services/lookup_service.dart';
import '../../../core/widgets/raw_error_details_tile.dart';
import '../../directory/models/catalog_validation_rules.dart';
import '../../directory/screens/widgets/department_left_behind_questions.dart';
import '../../directory/screens/widgets/shared_asset_disconnect_dialog.dart'
    show SharedAssetTransferTarget;
import '../../directory/services/bulk_user_actions.dart'
    show bulkUserDisplayName;
import '../../directory/services/department_left_behind_assets.dart';
import '../models/database_integrity_finding.dart';
import '../models/integrity_fix_models.dart';
import '../providers/active_sessions_provider.dart';
import '../services/active_sessions.dart';
import '../services/integrity_fix_choices.dart';
import '../../../core/database/database_v1_schema.dart';

/// Επιβεβαίωση μονής ή μαζικής επιδιόρθωσης (confirm-only).
Future<bool> showIntegrityConfirmDialog(
  BuildContext context, {
  required String message,
  int affectedCount = 1,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        affectedCount > 1
            ? 'Μαζική επιδιόρθωση ($affectedCount)'
            : 'Επιδιόρθωση ενός ευρήματος',
      ),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Άκυρο'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Επιδιόρθωση'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Διάλογος επιλογής (αποσύνδεση ή νέα τιμή).
Future<IntegrityFixDecision?> showIntegrityChoiceDialog(
  BuildContext context,
  DatabaseIntegrityFinding finding,
) async {
  return showDialog<IntegrityFixDecision>(
    context: context,
    builder: (ctx) => _IntegrityChoiceDialog(finding: finding),
  );
}

/// Μη απορριπτικός διάλογος για PRAGMA corruption.
/// Γιατί οι «Παραβιάσεις κανόνων σχέσεων» δεν έχουν κουμπί επιδιόρθωσης.
///
/// Δεν είναι αδιέξοδο ούτε φθορά: είναι ένδειξη ότι κάποια ροή του κώδικα
/// γράφει παρακάμπτοντας τους κανόνες. Το σβήσιμο των γραμμών θα έκρυβε την
/// αιτία και θα την άφηνε να ξαναγράψει τα ίδια αύριο.
Future<void> showIntegrityForeignKeyExplanationDialog(
  BuildContext context,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Παραβιάσεις κανόνων σχέσεων'),
      content: const SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Η βάση βρήκε εγγραφές που δείχνουν σε άλλες που δεν υπάρχουν. '
              'Δεν διορθώνονται αυτόματα, και αυτό είναι σκόπιμο.',
            ),
            SizedBox(height: 12),
            Text(
              'Γιατί δεν υπάρχει κουμπί:',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 8),
            Text(
              '• Οι κανόνες ισχύουν στη βάση εδώ και καιρό, οπότε τέτοιες '
              'εγγραφές δεν θα έπρεπε να μπορούν να γραφτούν.',
            ),
            Text(
              '• Αν εμφανίστηκαν, κάποια ροή της εφαρμογής τις γράφει '
              'παρακάμπτοντας τους κανόνες — η αιτία είναι στον κώδικα.',
            ),
            Text(
              '• Σβήνοντας τις γραμμές θα έφευγε η ένδειξη, όχι η αιτία: '
              'αύριο θα ξαναγράφονταν οι ίδιες.',
            ),
            SizedBox(height: 12),
            Text(
              'Τι να κάνετε: αναφέρετέ το, μαζί με το τι κάνατε λίγο πριν '
              'εμφανιστεί. Τα δεδομένα σας δεν κινδυνεύουν στο μεταξύ.',
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Εντάξει'),
        ),
      ],
    ),
  );
}

Future<void> showIntegrityCorruptionBlockoutDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Κρίσιμο πρόβλημα ακεραιότητας βάσης'),
        content: const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Ο έλεγχος PRAGMA quick_check απέτυχε. '
                'Δεν επιτρέπεται αυτόματη επιδιόρθωση από την εφαρμογή.',
              ),
              SizedBox(height: 12),
              Text(
                'Προτεινόμενες ενέργειες:',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 8),
              Text(
                '• Εργασίες συντήρησης (VACUUM / αναδόμηση ευρετηρίων) — '
                'στην ίδια καρτέλα, πιο κάτω',
              ),
              Text('• Επαναφορά από αντίγραφο ασφαλείας (.zip)'),
              Text(
                '• Επικοινωνία με διαχειριστή IT αν το πρόβλημα επαναλαμβάνεται',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Κλείσιμο'),
          ),
        ],
      ),
    ),
  );
}

/// Retry διάλογος για SQLITE_BUSY / database locked.
Future<bool> showIntegrityLockRetryDialog(
  BuildContext context, {
  required String dbPath,
  String? message,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Η βάση είναι κλειδωμένη'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message ??
                  'Η επιδιόρθωση δεν ολοκληρώθηκε επειδή το αρχείο βάσης '
                      'χρησιμοποιείται από άλλη διεργασία.',
            ),
            const SizedBox(height: 16),
            const _OtherSessionsNotice(),
            _LockDiagnosticSection(dbPath: dbPath),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Κλείσιμο'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Επανάληψη'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class _IntegrityChoiceDialog extends StatefulWidget {
  const _IntegrityChoiceDialog({required this.finding});

  final DatabaseIntegrityFinding finding;

  @override
  State<_IntegrityChoiceDialog> createState() => _IntegrityChoiceDialogState();
}

class _IntegrityChoiceDialogState extends State<_IntegrityChoiceDialog> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _departments = const [];
  List<Map<String, dynamic>> _users = const [];
  List<String> _departmentNames = const [];
  Map<String, int> _departmentNameToId = const {};
  List<String> _userLabels = const [];
  Map<String, int> _userLabelToId = const {};

  final _departmentController = TextEditingController();
  final _departmentFocusNode = FocusNode();
  final _userController = TextEditingController();
  final _userFocusNode = FocusNode();

  int? _selectedId;
  _ChoiceMode _mode = _ChoiceMode.disconnect;

  @override
  void initState() {
    super.initState();
    if (widget.finding.checkType == IntegrityCheckType.usersWithoutDepartment ||
        widget.finding.checkType == IntegrityCheckType.usersInvalidDepartment ||
        widget.finding.checkType ==
            IntegrityCheckType.equipmentInvalidDepartment) {
      _mode = _ChoiceMode.reassign;
    }
    _loadChoices();
  }

  @override
  void dispose() {
    _departmentController.dispose();
    _departmentFocusNode.dispose();
    _userController.dispose();
    _userFocusNode.dispose();
    super.dispose();
  }

  void _clearSelectionFields() {
    _selectedId = null;
    _departmentController.clear();
    _userController.clear();
  }

  static String _userLabel(Map<String, dynamic> row) {
    final id = row['id'] as int?;
    final name = '${row['last_name'] ?? ''} ${row['first_name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
    if (id == null) return '';
    return 'Υπάλληλος #$id';
  }

  void _rebuildDepartmentIndex() {
    final names = <String>[];
    final nameToId = <String, int>{};
    for (final row in _departments) {
      final id = row['id'] as int?;
      final name = (row['name'] as String?)?.trim() ?? '';
      if (id == null || name.isEmpty) continue;
      names.add(name);
      nameToId[name] = id;
    }
    _departmentNames = names;
    _departmentNameToId = nameToId;
  }

  void _rebuildUserIndex() {
    final labels = <String>[];
    final labelToId = <String, int>{};
    for (final row in _users) {
      final id = row['id'] as int?;
      final label = _userLabel(row);
      if (id == null || label.isEmpty) continue;
      labels.add(label);
      labelToId[label] = id;
    }
    labels.sort(
      (a, b) =>
          SearchTextNormalizer.normalizeForSearch(a)
              .compareTo(SearchTextNormalizer.normalizeForSearch(b)),
    );
    _userLabels = labels;
    _userLabelToId = labelToId;
  }

  Future<void> _loadChoices() async {
    try {
      final choices = await loadIntegrityFixChoices(
        widget.finding.checkType,
        affectedId: widget.finding.affectedId,
      );
      _departments = choices.departments;
      _users = choices.users;
      _rebuildDepartmentIndex();
      _rebuildUserIndex();
      if (mounted) {
        setState(() => _loading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = humanizeUserFacingError(e);
        });
      }
    }
  }

  Iterable<String> _filterOptions(Iterable<String> source, String query) {
    final q = SearchTextNormalizer.normalizeForSearch(query);
    if (q.isEmpty) return source;
    return source.where(
      (option) => SearchTextNormalizer.matchesNormalizedQuery(option, q),
    );
  }

  Widget _autocompleteOptionsView(
    BuildContext context,
    void Function(String) onSelected,
    Iterable<String> options,
  ) {
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 220),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, index) {
              final option = options.elementAt(index);
              return ListTile(
                dense: true,
                title: Text(option),
                onTap: () => onSelected(option),
              );
            },
          ),
        ),
      ),
    );
  }

  void _syncDepartmentSelection(String text) {
    final id = _departmentNameToId[text.trim()];
    setState(() => _selectedId = id);
  }

  void _syncUserSelection(String text) {
    final id = _userLabelToId[text.trim()];
    setState(() => _selectedId = id);
  }

  IntegrityFixDecision? _buildDecision() {
    final finding = widget.finding;
    switch (finding.checkType) {
      case IntegrityCheckType.orphanPhone:
        return switch (_mode) {
          _ChoiceMode.delete => const IntegrityFixSoftDeletePhone(),
          _ChoiceMode.reassign when _selectedId != null =>
            IntegrityFixLinkPhoneToDepartment(_selectedId!),
          _ChoiceMode.linkUser when _selectedId != null =>
            IntegrityFixLinkPhoneToUser(_selectedId!),
          _ => null,
        };
      case IntegrityCheckType.usersWithoutDepartment:
        return switch (_mode) {
          _ChoiceMode.delete => const IntegrityFixSoftDeleteUser(),
          _ChoiceMode.reassign when _selectedId != null =>
            IntegrityFixAssignDepartment(_selectedId!),
          _ => null,
        };
      case IntegrityCheckType.usersInvalidDepartment:
        if (_selectedId == null) return null;
        return IntegrityFixAssignDepartment(_selectedId!);
      case IntegrityCheckType.equipmentInvalidDepartment:
        return switch (_mode) {
          _ChoiceMode.disconnect => const IntegrityFixConfirm(),
          _ChoiceMode.reassign when _selectedId != null =>
            IntegrityFixAssignDepartment(_selectedId!),
          _ => null,
        };
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final finding = widget.finding;
    return AlertDialog(
      title: const Text('Επιδιόρθωση'),
      content: SizedBox(
        width: 420,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(finding.description),
                    const SizedBox(height: 12),
                    ..._buildModeSelectors(),
                    if (_mode != _ChoiceMode.delete &&
                        _mode != _ChoiceMode.disconnect &&
                        _mode != _ChoiceMode.linkUser) ...[
                      const SizedBox(height: 8),
                      _buildDepartmentAutocomplete(),
                    ],
                    if (_mode == _ChoiceMode.linkUser) ...[
                      const SizedBox(height: 8),
                      _buildUserAutocomplete(),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Άκυρο'),
        ),
        FilledButton(
          onPressed: _loading
              ? null
              : () {
                  final decision = _buildDecision();
                  if (decision == null) return;
                  Navigator.of(context).pop(decision);
                },
          child: const Text('Εφαρμογή'),
        ),
      ],
    );
  }

  List<Widget> _buildModeSelectors() {
    final tiles = switch (widget.finding.checkType) {
      IntegrityCheckType.orphanPhone => [
        RadioListTile<_ChoiceMode>(
          title: const Text('Διαγραφή τηλεφώνου'),
          value: _ChoiceMode.delete,
        ),
        RadioListTile<_ChoiceMode>(
          title: const Text('Σύνδεση με τμήμα'),
          value: _ChoiceMode.reassign,
        ),
        RadioListTile<_ChoiceMode>(
          title: const Text('Σύνδεση με υπάλληλο'),
          value: _ChoiceMode.linkUser,
        ),
      ],
      IntegrityCheckType.usersWithoutDepartment => [
        RadioListTile<_ChoiceMode>(
          title: const Text('Μεταφορά σε τμήμα'),
          value: _ChoiceMode.reassign,
        ),
        RadioListTile<_ChoiceMode>(
          title: const Text('Διαγραφή υπαλλήλου'),
          value: _ChoiceMode.delete,
        ),
      ],
      IntegrityCheckType.usersInvalidDepartment => const <Widget>[],
      IntegrityCheckType.equipmentInvalidDepartment => [
        RadioListTile<_ChoiceMode>(
          title: const Text('Ανάθεση σε τμήμα'),
          value: _ChoiceMode.reassign,
        ),
        RadioListTile<_ChoiceMode>(
          title: const Text('Αποσύνδεση από το τμήμα'),
          subtitle: const Text(
            'Μόνο αν το μηχάνημα ανήκει ήδη σε τμήμα μέσω του κατόχου του.',
          ),
          value: _ChoiceMode.disconnect,
        ),
      ],
      _ => const <Widget>[],
    };
    if (tiles.isEmpty) return tiles;

    return [
      RadioGroup<_ChoiceMode>(
        groupValue: _mode,
        onChanged: (v) {
          if (v == null) return;
          setState(() {
            _mode = v;
            _clearSelectionFields();
          });
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: tiles,
        ),
      ),
    ];
  }

  Widget _buildDepartmentAutocomplete() {
    return RawAutocomplete<String>(
      textEditingController: _departmentController,
      focusNode: _departmentFocusNode,
      optionsBuilder: (textEditingValue) {
        return _filterOptions(_departmentNames, textEditingValue.text);
      },
      displayStringForOption: (option) => option,
      onSelected: (selection) {
        _departmentController.text = selection;
        _syncDepartmentSelection(selection);
      },
      fieldViewBuilder: (context, controller, focusNode, _) {
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          decoration: const InputDecoration(
            labelText: 'Τμήμα',
            border: OutlineInputBorder(),
            hintText: 'Πληκτρολογήστε για αναζήτηση…',
          ),
          textCapitalization: TextCapitalization.none,
          onChanged: _syncDepartmentSelection,
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return _autocompleteOptionsView(context, onSelected, options);
      },
    );
  }

  Widget _buildUserAutocomplete() {
    return RawAutocomplete<String>(
      textEditingController: _userController,
      focusNode: _userFocusNode,
      optionsBuilder: (textEditingValue) {
        return _filterOptions(_userLabels, textEditingValue.text);
      },
      displayStringForOption: (option) => option,
      onSelected: (selection) {
        _userController.text = selection;
        _syncUserSelection(selection);
      },
      fieldViewBuilder: (context, controller, focusNode, _) {
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          decoration: const InputDecoration(
            labelText: 'Υπάλληλος',
            border: OutlineInputBorder(),
            hintText: 'Πληκτρολογήστε για αναζήτηση…',
          ),
          textCapitalization: TextCapitalization.none,
          onChanged: _syncUserSelection,
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return _autocompleteOptionsView(context, onSelected, options);
      },
    );
  }
}

enum _ChoiceMode { disconnect, reassign, delete, linkUser }

class _LockDiagnosticSection extends StatefulWidget {
  const _LockDiagnosticSection({required this.dbPath});

  final String dbPath;

  @override
  State<_LockDiagnosticSection> createState() => _LockDiagnosticSectionState();
}

class _LockDiagnosticSectionState extends State<_LockDiagnosticSection> {
  late final Future<String> _future;

  @override
  void initState() {
    super.initState();
    _future = const LockDiagnosticService().detectLockingProcess(widget.dbPath);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        'Διαγνωστικό κλειδώματος',
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
      subtitle: Text(
        'Όπως στην επανεκκίνηση ελέγχου βάσης (Sysinternals handle / PowerShell).',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      children: [
        FutureBuilder<String>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      humanizeUserFacingError(snap.error!),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                    RawErrorDetailsTile(error: snap.error!),
                  ],
                ),
              );
            }
            return SelectableText(
              snap.data ?? '—',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: const ['Consolas', 'monospace'],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Ποιες **άλλες** εφαρμογές κρατούν τη βάση — η απάντηση που λείπει από το
/// τοπικό διαγνωστικό.
///
/// Το `handle` των Sysinternals βλέπει μόνο διεργασίες **αυτού** του
/// υπολογιστή, οπότε σε κοινόχρηστη βάση απαντά «κανείς» ενώ το αρχείο το
/// κρατά συνάδελφος από άλλο μηχάνημα. Τα ίχνη σύνδεσης ζουν μέσα στο ίδιο το
/// αρχείο και ταξιδεύουν μαζί του, οπότε απαντούν και για το δίκτυο.
///
/// Σιωπά όταν δεν έχει τίποτα να πει: κενή λίστα σημαίνει ότι το κλείδωμα
/// είναι πράγματι τοπικό, και η επόμενη ενότητα το ψάχνει εκεί.
class _OtherSessionsNotice extends StatefulWidget {
  const _OtherSessionsNotice();

  @override
  State<_OtherSessionsNotice> createState() => _OtherSessionsNoticeState();
}

class _OtherSessionsNoticeState extends State<_OtherSessionsNotice> {
  late final Future<List<ActiveSession>> _future;

  @override
  void initState() {
    super.initState();
    _future = loadActiveSessions();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<List<ActiveSession>>(
      future: _future,
      builder: (context, snap) {
        final sessions = snap.data;
        if (sessions == null) return const SizedBox.shrink();
        final others = otherSessions(sessions);
        if (others.isEmpty) return const SizedBox.shrink();

        final now = DateTime.now();
        final mine = myAppVersion(sessions);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Η βάση είναι ανοιχτή και από:',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              for (final session in others)
                Text(
                  describeActiveSession(
                    session,
                    now: now,
                    myAppVersion: mine,
                    databaseSchemaVersion: databaseSchemaVersionV1,
                  ),
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// «Ανάθεση σε τμήμα» υπαλλήλου χωρίς (έγκυρο) τμήμα: ό,τι **δεν** μπορεί να
/// τον ακολουθήσει ρωτιέται πριν από την εγγραφή.
///
/// Ίδιος κανόνας με κάθε άλλη μετακίνηση υπαλλήλου: τα εσωτερικά του κέντρου
/// μας δεν ακολουθούν έξω από το νοσοκομείο, και ο εξοπλισμός δεν ακολουθεί
/// σε εταιρεία. Τμήμα να «μείνουν» δεν υπάρχει — ή είναι άκυρο — οπότε η
/// ερώτηση είναι εκείνη της διαγραφής τμήματος: μεταφορά σε τμήμα ή
/// κατάργηση (απόφαση Διευθυντή 03/12/2026).
///
/// Επιστρέφει την ίδια απόφαση όταν δεν υπάρχει τίποτα να ρωτηθεί, την
/// απόφαση με τις απαντήσεις, ή `null` αν ο χρήστης διέκοψε.
Future<IntegrityFixDecision?> askIntegrityAssignLeftBehind(
  BuildContext context, {
  required DatabaseIntegrityFinding finding,
  required IntegrityFixDecision decision,
  required CatalogValidationRules rules,
}) async {
  if (decision is! IntegrityFixAssignDepartment) return decision;
  final type = finding.checkType;
  if (type != IntegrityCheckType.usersWithoutDepartment &&
      type != IntegrityCheckType.usersInvalidDepartment) {
    return decision;
  }
  int? contextInt(String key) {
    final v = finding.context[key];
    if (v is num) return v.toInt();
    return int.tryParse('$v');
  }

  final userId = contextInt('user_id') ?? finding.affectedId;
  if (userId == null) return decision;
  // Το άκυρο τμήμα δεν «κρατά» τίποτα: ό,τι είναι δικό του μετρά σαν να μην
  // το είχε κανείς.
  final invalidDepartmentId = type == IntegrityCheckType.usersInvalidDepartment
      ? contextInt('department_id')
      : null;

  final lookup = LookupService.instance;
  final candidates = findLeftBehindAssets(
    transfers: {
      userId: SharedAssetTransferTarget.existing(decision.departmentId),
    },
    deletedUserIds: const {},
    deletingDepartmentIds: {?invalidDepartmentId},
    lookup: lookup,
    rules: rules,
  );
  if (candidates.isEmpty) return decision;

  final live = [
    for (final d in lookup.departments)
      if (d.id != null &&
          d.id != decision.departmentId &&
          !d.isDeleted &&
          d.name.trim().isNotEmpty)
        d,
  ];
  final user = lookup.findUserById(userId);
  if (!context.mounted) return null;
  final leftBehind = await askDepartmentLeftBehind(
    context,
    candidates: candidates,
    sourceDepartmentId: null,
    sourceDepartmentName: null,
    // Τα εσωτερικά δεν χρειάζονται δική τους λίστα: ο επιλογέας μεταφοράς
    // κόβει μόνος του όσα τμήματα δεν είναι του νοσοκομείου.
    availableDepartments: live,
    blockedDepartmentNames: const [],
    userNames: {if (user != null) userId: bulkUserDisplayName(user)},
  );
  if (leftBehind == null) return null;
  return IntegrityFixAssignDepartment(
    decision.departmentId,
    leftBehind: leftBehind,
  );
}
