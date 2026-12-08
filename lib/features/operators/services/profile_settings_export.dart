import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/operator_settings_repository.dart';
import '../../../core/database/settings_secret_sealing.dart';
import '../../../core/services/current_operator.dart';
import '../../../core/services/overridable_settings.dart';
import '../../../core/services/profile_settings.dart';
import '../../../core/utils/json_document.dart';
import '../../../core/utils/file_picker_session.dart';

/// Επιλογή θέσης αποθήκευσης — αντικαθίσταται στα τεστ.
typedef ProfileExportSavePathPicker = Future<String?> Function(
  String suggestedFileName,
);

Future<String?> _pickSavePathWithSystemDialog(String suggestedFileName) async {
  final uri = (await FilePickerSession.run(
    () async => FilePicker.saveFile(
      dialogTitle: 'Αντίγραφο των ρυθμίσεών μου',
      fileName: suggestedFileName,
      bytes: Uint8List(0),
    ),
  )).value;
  return uri?.toFilePath();
}

/// Αποτέλεσμα εξαγωγής: πού γράφτηκε το αρχείο, ή γιατί δεν γράφτηκε.
class ProfileSettingsExportResult {
  const ProfileSettingsExportResult._({this.path, this.error});

  const ProfileSettingsExportResult.saved(String path) : this._(path: path);
  const ProfileSettingsExportResult.cancelled() : this._();
  const ProfileSettingsExportResult.failed(String error) : this._(error: error);

  final String? path;
  final String? error;

  bool get isSaved => path != null;
}

/// Πώς λέγεται κάθε προσωπικό μυστικό στον χρήστη.
///
/// Ποια ρύθμιση **είναι** μυστικό δεν αποφασίζεται εδώ: το λέει ο κατάλογος
/// [kSealedOperatorSettingKeys], ο ίδιος που κρατά το σφράγισμα στη βάση. Ένα
/// νέο μυστικό που δηλώνεται εκεί καλύπτεται αυτόματα από τον διακόπτη του
/// αντιγράφου και την ερώτηση της επαναφοράς· εδώ απλώς αποκτά όνομα.
final Map<String, String> _secretLabels = {
  OverridableSettingKeys.geminiApiKey.key: 'Προσωπικό κλειδί ΤΝ',
};

String _secretLabelOf(String key) => _secretLabels[key] ?? 'Μυστικό «$key»';

List<String> _secretLabelsIn(Iterable<String> keys) => [
  for (final key in keys)
    if (kSealedOperatorSettingKeys.contains(key)) _secretLabelOf(key),
];

/// Τα προσωπικά μυστικά που έχει δηλώσει ο συνδεδεμένος χρήστης, με τα
/// ονόματά τους — κενή λίστα όταν δεν έχει κανένα (και τότε δεν υπάρχει τι να
/// ρωτηθεί πριν από το αντίγραφο).
Future<List<String>> activeOperatorSecretLabels() async {
  final operatorId = CurrentOperator.active?.id;
  if (operatorId == null) return const [];
  final db = await DatabaseHelper.instance.database;
  final settings = await OperatorSettingsRepository(db)
      .getAllForOperator(operatorId);
  return _secretLabelsIn(settings.keys);
}

/// «Αντίγραφο μόνο του προφίλ μου» — το αντίγραφο του απλού χρήστη
/// (κλειδωμένη απόφαση Φάσης 0: το πλήρες αντίγραφο βάσης είναι μόνο του
/// διαχειριστή).
///
/// Γράφει σε αρχείο JSON τις προσωπικές ρυθμίσεις του συνδεδεμένου χρήστη,
/// όπως ζουν στη βάση. Τα προσωπικά μυστικά (κλειδιά, κωδικοί) μπαίνουν
/// **μόνο** με [includeSecrets], και τότε στη σφραγισμένη τους μορφή: το
/// αρχείο ταξιδεύει (στικάκι, email, συνάδελφος) και το μυστικό δεν φεύγει
/// από τη βάση χωρίς ρητή επιλογή. Επιστρέφει τη διαδρομή, ή «ακύρωση»/σφάλμα
/// σε απλά ελληνικά.
Future<ProfileSettingsExportResult> exportActiveOperatorSettings({
  ProfileExportSavePathPicker pickSavePath = _pickSavePathWithSystemDialog,
  DateTime? now,
  bool includeSecrets = false,
}) async {
  final operator = CurrentOperator.active;
  if (operator?.id == null) {
    return const ProfileSettingsExportResult.failed(
      'Δεν υπάρχει συνδεδεμένος χρήστης — δεν υπάρχουν προσωπικές ρυθμίσεις '
      'προς αποθήκευση.',
    );
  }

  try {
    final db = await DatabaseHelper.instance.database;
    final settings = await OperatorSettingsRepository(db)
        .getAllForOperator(operator!.id!);
    if (!includeSecrets) {
      settings.removeWhere(
        (key, _) => kSealedOperatorSettingKeys.contains(key),
      );
    } else {
      // Παλιά εγγραφή, γραμμένη πριν μπει το σφράγισμα, μπορεί να είναι ακόμη
      // ανοιχτή στη βάση· στο αρχείο βγαίνει πάντα σφραγισμένη.
      for (final key in kSealedOperatorSettingKeys) {
        final stored = settings[key];
        if (stored != null && !isSealedSettingValue(stored)) {
          settings[key] = sealSettingValue(stored);
        }
      }
    }

    final safeName = operator.displayName.trim().replaceAll(
      RegExp(r'[<>:"/\\|?*]'),
      '_',
    );
    final path = await pickSavePath('ρυθμίσεις_$safeName.json');
    if (path == null || path.trim().isEmpty) {
      return const ProfileSettingsExportResult.cancelled();
    }

    final payload = encodeJsonDocument({
      'user': operator.displayName,
      'exported_at': (now ?? DateTime.now()).toIso8601String(),
      'settings': settings,
    });
    await File(path.trim()).writeAsString(payload, encoding: utf8);
    return ProfileSettingsExportResult.saved(path.trim());
  } catch (e) {
    return ProfileSettingsExportResult.failed(
      'Η αποθήκευση δεν ολοκληρώθηκε: $e',
    );
  }
}

/// Επιλογή αρχείου προς ανάγνωση — αντικαθίσταται στα τεστ.
typedef ProfileImportOpenPathPicker = Future<String?> Function();

Future<String?> _pickOpenPathWithSystemDialog() async {
  final file = (await FilePickerSession.run(
    () async => FilePicker.pickFile(
      dialogTitle: 'Επαναφορά των ρυθμίσεών μου',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    ),
  )).value;
  return file?.path;
}

/// Τι έγινε με τα προσωπικά μυστικά του αρχείου κατά την επαναφορά.
enum ProfileSecretsOutcome {
  /// Το αρχείο δεν είχε μυστικά — φτιάχτηκε χωρίς αυτά.
  notInFile,

  /// Ο χρήστης τα δέχτηκε και μπήκαν στο προφίλ του.
  restored,

  /// Ο χρήστης αρνήθηκε· οι υπόλοιπες ρυθμίσεις επανήλθαν κανονικά.
  declined,

  /// Ο χρήστης τα δέχτηκε, αλλά η τιμή στο αρχείο ήταν αλλοιωμένη.
  unreadable,
}

/// Η ερώτηση πριν μπουν ξένα (ή δικά μας) μυστικά στο προφίλ.
class ProfileSecretsOffer {
  const ProfileSecretsOffer({required this.ownerName, required this.labels});

  /// Ποιος έφτιαξε το αρχείο, όπως γράφεται μέσα του.
  final String ownerName;

  /// Τα ονόματα των μυστικών που περιέχει.
  final List<String> labels;
}

/// Ρωτά τον χρήστη αν θα μπουν τα μυστικά του αρχείου στο προφίλ του.
typedef ProfileSecretsConfirmer = Future<bool> Function(
  ProfileSecretsOffer offer,
);

/// Αποτέλεσμα εισαγωγής: πόσες ρυθμίσεις επανήλθαν, ή γιατί δεν έγινε.
class ProfileSettingsImportResult {
  const ProfileSettingsImportResult._({
    this.restoredCount,
    this.error,
    this.secrets = ProfileSecretsOutcome.notInFile,
    this.secretLabels = const [],
  });

  const ProfileSettingsImportResult.restored(
    int count, {
    ProfileSecretsOutcome secrets = ProfileSecretsOutcome.notInFile,
    List<String> secretLabels = const [],
  }) : this._(
         restoredCount: count,
         secrets: secrets,
         secretLabels: secretLabels,
       );
  const ProfileSettingsImportResult.cancelled() : this._();
  const ProfileSettingsImportResult.failed(String error) : this._(error: error);

  final int? restoredCount;
  final String? error;

  /// Τι έγινε με τα μυστικά του αρχείου.
  final ProfileSecretsOutcome secrets;

  /// Τα ονόματα των μυστικών του αρχείου (κενή όταν δεν είχε).
  final List<String> secretLabels;

  bool get isRestored => restoredCount != null;
}

/// Η φράση του μηνύματος επαναφοράς για τα μυστικά — ώστε ο χρήστης να ξέρει
/// πάντα αν το κλειδί του επανήλθε, αντί να το ανακαλύψει όταν η ΤΝ αρχίσει
/// να χρησιμοποιεί σιωπηλά το κοινό κλειδί.
String restoredSecretsSentence(ProfileSettingsImportResult result) {
  final labels = result.secretLabels.join(', ');
  return switch (result.secrets) {
    ProfileSecretsOutcome.notInFile =>
      'Το αντίγραφο δεν περιείχε προσωπικά κλειδιά. Αν είχατε δικό σας, '
          'δηλώστε το ξανά.',
    ProfileSecretsOutcome.restored => 'Επανήλθε και: $labels.',
    ProfileSecretsOutcome.declined => 'Δεν μπήκε στο προφίλ σας: $labels.',
    ProfileSecretsOutcome.unreadable =>
      'Δεν επανήλθε, γιατί στο αρχείο ήταν αλλοιωμένο: $labels. Δηλώστε το '
          'ξανά.',
  };
}

/// Επαναφέρει τις προσωπικές ρυθμίσεις του συνδεδεμένου χρήστη από αρχείο που
/// είχε παραχθεί με την [exportActiveOperatorSettings].
///
/// Οι τιμές γράφονται **στο προφίλ εκείνου που είναι συνδεδεμένος τώρα** — όχι
/// σε αυτόν που αναγράφεται στο αρχείο. Έτσι ο συνάδελφος μπορεί να πάρει τις
/// ρυθμίσεις ενός άλλου ως αφετηρία, χωρίς να πειράξει το προφίλ του.
///
/// Ρυθμίσεις που δεν αναγνωρίζονται (π.χ. από παλαιότερη έκδοση) αγνοούνται
/// σιωπηλά: ένα άγνωστο κλειδί δεν είναι λόγος να χαθεί όλη η επαναφορά.
///
/// **Μυστικά:** αν το αρχείο περιέχει προσωπικά μυστικά, μπαίνουν μόνο αν το
/// [confirmSecrets] απαντήσει «ναι» — αλλιώς ο συνάδελφος που παίρνει το
/// αρχείο ως αφετηρία θα αποκτούσε σιωπηλά το κλειδί (και τη χρέωση) του
/// άλλου. Χωρίς [confirmSecrets] η απάντηση είναι «όχι».
Future<ProfileSettingsImportResult> importActiveOperatorSettings({
  ProfileImportOpenPathPicker pickOpenPath = _pickOpenPathWithSystemDialog,
  ProfileSecretsConfirmer? confirmSecrets,
}) async {
  final operator = CurrentOperator.active;
  if (operator?.id == null) {
    return const ProfileSettingsImportResult.failed(
      'Δεν υπάρχει συνδεδεμένος χρήστης — δεν ξέρουμε πού να επαναφερθούν οι '
      'ρυθμίσεις.',
    );
  }

  try {
    final path = await pickOpenPath();
    if (path == null || path.trim().isEmpty) {
      return const ProfileSettingsImportResult.cancelled();
    }

    final file = File(path.trim());
    if (!await file.exists()) {
      return const ProfileSettingsImportResult.failed('Το αρχείο δεν βρέθηκε.');
    }

    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      return const ProfileSettingsImportResult.failed(
        'Το αρχείο δεν είναι αντίγραφο ρυθμίσεων.',
      );
    }
    final settings = decoded['settings'];
    if (settings is! Map<String, dynamic>) {
      return const ProfileSettingsImportResult.failed(
        'Το αρχείο δεν περιέχει ρυθμίσεις.',
      );
    }

    // Η ερώτηση γίνεται ΠΡΙΝ γραφτεί οτιδήποτε: η απάντηση αλλάζει μόνο τα
    // μυστικά, αλλά μια επαναφορά που σταματά στη μέση για να ρωτήσει θα
    // άφηνε το προφίλ μισογραμμένο.
    final secretKeys = [
      for (final key in settings.keys)
        if (kSealedOperatorSettingKeys.contains(key)) key,
    ];
    final secretLabels = _secretLabelsIn(secretKeys);
    var secretsOutcome = ProfileSecretsOutcome.notInFile;
    if (secretKeys.isNotEmpty) {
      final owner = decoded['user'];
      final accepted =
          await confirmSecrets?.call(
            ProfileSecretsOffer(
              ownerName: owner is String ? owner : '',
              labels: secretLabels,
            ),
          ) ??
          false;
      secretsOutcome = accepted
          ? ProfileSecretsOutcome.restored
          : ProfileSecretsOutcome.declined;
    }

    // Μόνο κλειδιά που η τρέχουσα έκδοση αναγνωρίζει ως προσωπικά.
    final known = {for (final k in ProfileSettingKeys.all) k.key};
    final db = await DatabaseHelper.instance.database;
    final repository = OperatorSettingsRepository(db);
    var restored = 0;
    for (final entry in settings.entries) {
      final isSecret = kSealedOperatorSettingKeys.contains(entry.key);
      if (isSecret) {
        if (secretsOutcome != ProfileSecretsOutcome.restored) continue;
      } else if (!known.contains(entry.key)) {
        continue;
      }
      final value = entry.value;
      if (value == null) {
        await repository.deleteValue(operator!.id!, entry.key);
      } else if (isSecret) {
        // Στο αρχείο το μυστικό είναι σφραγισμένο, και η εγγραφή σφραγίζει
        // ξανά: χωρίς ξεσφράγισμα εδώ θα έμενε διπλοσφραγισμένο, δηλαδή
        // άχρηστο, με την οθόνη να δείχνει ότι «υπάρχει κλειδί».
        final plain = unsealSettingValue(value.toString());
        if (plain == null) {
          secretsOutcome = ProfileSecretsOutcome.unreadable;
          continue;
        }
        await repository.setValue(operator!.id!, entry.key, plain);
      } else {
        await repository.setValue(operator!.id!, entry.key, value.toString());
      }
      restored++;
    }
    return ProfileSettingsImportResult.restored(
      restored,
      secrets: secretsOutcome,
      secretLabels: secretLabels,
    );
  } catch (e) {
    return ProfileSettingsImportResult.failed(
      'Η επαναφορά δεν ολοκληρώθηκε: $e',
    );
  }
}
