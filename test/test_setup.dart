import 'dart:io';

import 'package:call_logger/core/database/calls_repository.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/models/operator.dart';
import 'package:call_logger/core/models/remote_tool.dart';
import 'package:call_logger/core/services/current_operator.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:flutter/material.dart';
import 'package:call_logger/core/database/database_init_result.dart';
import 'package:call_logger/core/init/app_init_provider.dart';
import 'package:call_logger/core/init/app_initializer.dart';
import 'package:call_logger/core/providers/core_lexicon_provider.dart';
import 'package:call_logger/core/providers/settings_provider.dart';
import 'package:call_logger/core/services/core_lexicon_service.dart';
import 'package:call_logger/core/services/dictionary_service.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/models/call_model.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/calls/provider/remote_paths_provider.dart';
import 'package:call_logger/features/lansweeper_inventory/providers/lansweeper_latest_inventory_provider.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_hints.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'test_reporter.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Σταθερές δεδομένων δοκιμών (απομονωμένη βάση + seed).
const String kTestPhoneDigits = '2345';
const String kTestUserFirstName = 'Δοκιμή';
const String kTestUserLastName = 'Χρήστης';
const String kTestEquipmentCode = 'PC-TEST';
const String kTestDepartmentName = 'Τμήμα Δοκιμών';
const String kTestCategoryName = 'Δοκιμαστική Κατηγορία';
const String kTestHistorySearchMarker = 'TEST_ELL_MARKER';

/// Ορίζει ποιος «ενεργεί» — για ελέγχους που φυλάνε τη σφραγίδα του Ιστορικού.
///
/// Η ταυτότητα είναι καθολική, οπότε **μηδενίζεται πρώτα**: ένας έλεγχος δεν
/// επιτρέπεται να αλλάζει την αφετηρία του επόμενου.
/// Το [id] μένει προαιρετικό και **κενό από προεπιλογή**: δεκάδες έλεγχοι
/// στηρίζονται στο ότι ο δοκιμαστικός χρήστης δεν έχει αποθηκευτεί ακόμη
/// (οι προσωπικές ρυθμίσεις πέφτουν τότε στην παλιά τους θέση). Δώσ' το μόνο
/// όταν ο έλεγχος χρειάζεται χρήστη που υπάρχει στη βάση.
Operator activateTestOperator(String displayName, {int? id}) {
  CurrentOperator.reset();
  final operator = Operator(
    id: id,
    displayName: displayName,
    createdAt: DateTime(2026, 1, 1),
  );
  CurrentOperator.activate(operator);
  return operator;
}

/// Μηδενίζει την ταυτότητα — το Ιστορικό ξαναγράφει παύλα.
void resetTestOperator() => CurrentOperator.reset();

Directory? _testTempDir;

/// Λεξικό-πυρήνας που ΔΕΝ έχει φορτωθεί — η κατάσταση όπου το εικονίδιο του
/// Λεξικού φοράει θαυμαστικό.
class _UnloadedCoreLexiconNotifier extends CoreLexiconNotifier {
  @override
  CoreLexiconState build() {
    CoreLexiconService.instance.dictionaryService = DictionaryService.empty();
    CoreLexiconService.instance.state = CoreLexiconState.unloaded;
    return CoreLexiconState.unloaded;
  }
}

class _TestCoreLexiconNotifier extends CoreLexiconNotifier {
  @override
  CoreLexiconState build() {
    final dict = DictionaryService.empty();
    CoreLexiconService.instance.dictionaryService = dict;
    CoreLexiconService.instance.state = CoreLexiconState(
      loaded: true,
      path: 'test/lexicon.txt',
      wordCount: dict.wordCount,
    );
    return CoreLexiconService.instance.state;
  }
}

/// Πεδίο εσωτερικού τηλεφώνου — μοναδικό `TextInputType.number` στη γραμμή κεφαλίδας.
Finder callLoggerPhoneTextField() {
  return find.byWidgetPredicate(
    (w) => w is TextField && w.keyboardType == TextInputType.number,
  );
}

/// Πεδίο καλούντος — δεύτερο TextField στην οθόνη Κλήσεων (μετά το τηλέφωνο).
Finder callLoggerCallerTextField() {
  return find.byType(TextField).at(1);
}

/// Προώθηση UI χωρίς [pumpAndSettle]: στην οθόνη Κλήσεων το χρονόμετρο κλήσης
/// ([Timer.periodic]) κρατά πάντα pending frame, οπότε το `pumpAndSettle` θα έληγε
/// μόνο μετά το timeout (πολλαπλά δευτερόλεπτα ανά κλήση) ή θα «έδενε» τη σουίτα.
///
/// [totalSimulated] ~ συνολικός εικονικός χρόνος που δίνουμε στο binding (βήμα × επαναλήψεις).
Future<void> pumpUntilSettled(
  WidgetTester tester, {
  int steps = 30,
  Duration step = const Duration(milliseconds: 60),
}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(step);
  }
}

/// Μεγαλύτερη αναμονή μετά την πρώτη φόρτωση (async providers, debounce ~350ms).
Future<void> pumpUntilSettledLong(WidgetTester tester) async {
  await pumpUntilSettled(
    tester,
    steps: 45,
    step: const Duration(milliseconds: 60),
  );
}

/// Περιμένει να κλείσει ένας διάλογος που αποθηκεύει σε ΠΡΑΓΜΑΤΙΚΗ βάση.
///
/// Το [isOpen] απαντά «είναι ακόμη ανοιχτός;» — τυπικά με έναν finder στον
/// τίτλο. Επιστρέφει μόλις κλείσει· το [failMessage] βγαίνει μόνο αν δεν
/// κλείσει ποτέ.
///
/// **Γιατί το όριο είναι γενναίο:** εδώ ο χρόνος είναι πραγματικός, όχι
/// εικονικός — η αναμονή τρέχει με `runAsync`, οπότε ένα φορτωμένο μηχάνημα
/// την επιμηκύνει. Το όριο ΔΕΝ είναι μέτρο επίδοσης: υπάρχει μόνο για να μην
/// κρεμάσει η σουίτα. Ένα τεστ που περνά τερματίζει μόλις κλείσει ο διάλογος
/// και δεν πληρώνει τίποτα από αυτό.
///
/// Μετρημένο 10/09/2026: η φόρμα τμήματος θέλει **35 από 40** προσπάθειες σε
/// ήσυχο μηχάνημα — περιθώριο 250ms. Με φόρτο ξεπερνούσε το όριο και το τεστ
/// κοκκίνιζε χωρίς να φταίει η δουλειά της ημέρας.
Future<void> pumpUntilDialogCloses(
  WidgetTester tester, {
  required bool Function() isOpen,
  required String failMessage,
  Duration step = const Duration(milliseconds: 50),
  Duration timeout = const Duration(seconds: 10),
}) async {
  final maxAttempts = timeout.inMilliseconds ~/ step.inMilliseconds;
  for (var i = 0; i < maxAttempts; i++) {
    if (!isOpen()) return;
    await tester.runAsync(() async {
      await Future<void>.delayed(step);
    });
    await tester.pump(step);
  }
  fail(greekExpectMsg(failMessage));
}

/// Περιμένει ολοκλήρωση lookup cache (πραγματικό async I/O).
Future<void> awaitCallLoggerLookupLoaded(WidgetTester tester) async {
  await tester.runAsync(() async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container.read(lookupServiceProvider.future);
  });
  await tester.pump();
}

/// Ξεπερνά pending sqflite lock timers (~10s) στο fake clock του binding.
Future<void> flushCallLoggerSqfliteLockTimers(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
}

/// Αρχικοποίηση sqflite FFI (υποχρεωτικό για desktop/unit tests).
void initSqfliteFfiForTests() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
}

/// Εκτελεί το [body] με τους κανόνες σχέσεων σβηστούς.
///
/// Απαραίτητο **μόνο** για τεστ που στήνουν επίτηδες σπασμένες αναφορές — π.χ.
/// τηλέφωνο σε ανύπαρκτο τμήμα — για να ελέγξουν ότι ο Έλεγχος Ακεραιότητας τις
/// βρίσκει. Από την v38 η ίδια η βάση τις απορρίπτει, οπότε το στήσιμο του
/// σεναρίου πρέπει να παρακάμψει τον κανόνα που το σενάριο παραβιάζει.
///
/// Ο κώδικας παραγωγής **δεν** το χρησιμοποιεί ποτέ: εκεί μια απόρριψη σημαίνει
/// ότι κάποιος πάει να γράψει δεσμό που δεν στέκει.
Future<T> withForeignKeysDisabled<T>(
  DatabaseExecutor db,
  Future<T> Function() body,
) async {
  await db.execute('PRAGMA foreign_keys = OFF');
  try {
    return await body();
  } finally {
    await db.execute('PRAGMA foreign_keys = ON');
  }
}

/// Δημιουργεί πίνακα τμημάτων αν λείπει (νέα κενή βάση από `_onCreate`).
Future<void> _ensureDepartmentsTable() async {
  final db = await DatabaseHelper.instance.database;
  await db.execute('''
    CREATE TABLE IF NOT EXISTS departments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT UNIQUE NOT NULL,
      building TEXT,
      color TEXT DEFAULT '#1976D2',
      notes TEXT,
      map_floor TEXT,
      map_x REAL DEFAULT 0.0,
      map_y REAL DEFAULT 0.0,
      map_width REAL DEFAULT 0.0,
      map_height REAL DEFAULT 0.0,
      is_deleted INTEGER DEFAULT 0
    )
  ''');
}

/// Γεμίζει την απομονωμένη βάση με ελάχιστο κατάλογο για ροές κλήσεων/ιστορικού.
Future<void> seedIsolatedTestDatabase() async {
  final db = await DatabaseHelper.instance.database;
  await _ensureDepartmentsTable();
  await db.delete('tasks');
  await db.delete('calls');
  try {
    await db.delete('user_equipment');
  } catch (_) {
    // Παλιά απομονωμένα αρχεία πριν το Milestone 1 (M2M).
  }
  try {
    await db.delete('user_phones');
  } catch (_) {
    // Παλιά απομονωμένα αρχεία πριν το Milestone 2 (M2M τηλεφώνων).
  }
  try {
    await db.delete('phones');
  } catch (_) {}
  await db.delete('equipment');
  await db.delete('users');
  await db.delete('categories');
  await db.delete('departments');

  final deptId = await db.insert('departments', {
    'name': kTestDepartmentName,
    'name_key': SearchTextNormalizer.normalizeForSearch(kTestDepartmentName),
    'building': '',
    'is_deleted': 0,
  });

  final userId = await db.insert('users', {
    'first_name': kTestUserFirstName,
    'last_name': kTestUserLastName,
    'department_id': deptId,
    'is_deleted': 0,
  });
  final phoneId = await db.insert('phones', {'number': kTestPhoneDigits});
  await db.insert('user_phones', {'user_id': userId, 'phone_id': phoneId});

  final equipmentId = await db.insert('equipment', {
    'code_equipment': kTestEquipmentCode,
    'is_deleted': 0,
  });
  await db.insert('user_equipment', {
    'user_id': userId,
    'equipment_id': equipmentId,
  });

  await db.insert('categories', {'name': kTestCategoryName, 'is_deleted': 0});

  LookupService.instance.resetForReload();
  await LookupService.instance.loadFromDatabase();
}

/// Επιπλέον εγγραφή κλήσης για δοκιμές αναζήτησης στο Ιστορικό (μετά το [seedIsolatedTestDatabase]).
Future<void> seedTestCallRowForHistorySearch() async {
  final db = await DatabaseHelper.instance.database;
  await CallsRepository(db).insertCall(
    CallModel(
      phoneText: kTestPhoneDigits,
      issue: '$kTestHistorySearchMarker ιστορικό αναζήτηση',
      status: 'completed',
    ),
  );
}

/// Δεσμεύει προσωρινό αρχείο SQLite και ανοίγει απομονωμένη βάση.
Future<void> bindCallLoggerIsolatedTestDatabase() async {
  initSqfliteFfiForTests();
  _testTempDir ??= await Directory.systemTemp.createTemp('call_logger_test_');
  final dbPath = p.join(_testTempDir!.path, 'isolated_test.db');
  await DatabaseHelper.bindTestDatabaseFile(dbPath);
  await DatabaseHelper.instance.database;
  await seedIsolatedTestDatabase();
}

/// Καθαρισμός μετά την ομάδα δοκιμών.
Future<void> releaseCallLoggerTestDatabase() async {
  await DatabaseHelper.instance.closeConnection();
  DatabaseHelper.releaseTestDatabaseBinding();
  try {
    if (_testTempDir != null && await _testTempDir!.exists()) {
      await _testTempDir!.delete(recursive: true);
    }
  } catch (_) {}
  _testTempDir = null;
}

/// Κοινά overrides Riverpod για τεστ με πραγματική απομονωμένη βάση.
/// Επιστρέφει λίστα overrides για [ProviderScope].
///
/// Το [showDatabaseNav] επιτρέπει σε τεστ πλοήγησης να κρύψουν το κουμπί της
/// βάσης· διπλό override του ίδιου provider στο ίδιο container πετάει σφάλμα.
List<Override> callLoggerTestProviderOverrides({
  bool showDatabaseNav = true,
  bool showDictionaryNav = true,
  bool coreLexiconLoaded = true,
  LansweeperInventorySnapshot? lansweeperReport,
}) {
  return <Override>[
    appInitProvider.overrideWith(
      (ref) async => AppInitResult(
        result: DatabaseInitResult.success(),
        isLocalDevMode: true,
        spellCheckReady: true,
      ),
    ),
    lookupServiceProvider.overrideWith((ref) async {
      final service = LookupService.instance;
      service.resetForReload();
      await service.loadFromDatabase();
      return LookupLoadResult(service: service);
    }),
    showActiveTimerProvider.overrideWith((ref) async => true),
    showTasksBadgeProvider.overrideWith((ref) async => true),
    showDatabaseNavProvider.overrideWith((ref) async => showDatabaseNav),
    showDictionaryNavProvider.overrideWith((ref) async => showDictionaryNav),
    coreLexiconProvider.overrideWith(
      () => coreLexiconLoaded
          ? _TestCoreLexiconNotifier()
          : _UnloadedCoreLexiconNotifier(),
    ),
    // Αποφυγή επιπλέον async queries στο `remote_tools` κατά widget tests (locks / timers).
    remoteToolsCatalogProvider.overrideWith(
      (ref) async => const <RemoteTool>[],
    ),
    remoteToolsAllCatalogProvider.overrideWith(
      (ref) async => const <RemoteTool>[],
    ),
    remoteToolFormPairsProvider.overrideWith(
      (ref) async => const <RemoteToolFormPair>[],
    ),
    validRemoteToolPathsByIdProvider.overrideWith(
      (ref) async => <int, String?>{},
    ),
    remoteLauncherStatusesByIdProvider.overrideWith(
      (ref) async => <int, LauncherStatus>{},
    ),
    callsRemoteUiConfigProvider.overrideWith(
      (ref) async => (
        primaryToolId: null,
        showSecondaryInOverflow: true,
        showEmptyRemoteLaunchers: true,
      ),
    ),
    // Η αναφορά Lansweeper των υποδείξεων: διαβάζει τη βάση όσο είναι ανοιχτή
    // μια φόρμα εξοπλισμού, και με ψεύτικο ρολόι το ερώτημα μένει εκκρεμές.
    // Στο τέλος: κάποια τεστ κόβουν αυτή τη λίστα ανά θέση.
    lansweeperLatestInventoryProvider.overrideWith(
      (ref) async => lansweeperReport,
    ),
  ];
}

/// Οι πίνακες ρυθμίσεων της απομονωμένης βάσης: κοινές (`app_settings`) και
/// προσωπικές ανά χρήστη (`operator_settings`).
const _settingsTables = ['app_settings', 'operator_settings'];

/// Οι ρυθμίσεις όπως ήταν πριν από το πρώτο τεστ του αρχείου — μετά το
/// στήσιμο της βάσης και κάθε `setUpAll` του ίδιου του αρχείου.
Map<String, List<Map<String, Object?>>>? _settingsBaseline;

/// Κάθε τεστ ξεκινά από τις ίδιες ρυθμίσεις (Κ5 του CLAUDE.md): η βάση
/// στήνεται μία φορά ανά αρχείο, οπότε ό,τι αποθήκευε ένα τεστ το έβρισκε
/// έτοιμο το επόμενο. Το πρώτο τεστ κρατά τη φωτογραφία· τα επόμενα την
/// επαναφέρουν.
Future<void> _restoreSettingsBaseline() async {
  final db = DatabaseHelper.instance.openDatabaseOrNull;
  if (db == null) return;
  final baseline = _settingsBaseline;
  if (baseline == null) {
    _settingsBaseline = {
      for (final table in _settingsTables) table: await db.query(table),
    };
    return;
  }
  await db.transaction((txn) async {
    for (final table in _settingsTables) {
      await txn.delete(table);
      for (final row in baseline[table]!) {
        await txn.insert(table, row);
      }
    }
  });
}

/// `setUpAll` / `tearDownAll` για αρχεία που χρειάζονται απομονωμένη βάση.
/// Πριν από κάθε τεστ οι ρυθμίσεις γυρίζουν όπως ήταν στην αρχή του αρχείου.
void registerCallLoggerIsolatedDatabaseHooks() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await bindCallLoggerIsolatedTestDatabase();
  });
  setUp(_restoreSettingsBaseline);
  tearDown(() async {
    // Το sqflite χρησιμοποιεί Timer 10s σε lock retry· χωρίς pump το τεστ αποτυγχάνει στο dispose.
    // Μετά από αποτυχημένο expect/fail το binding δεν είναι πλέον inTest — αποφυγή δεύτερου σφάλματος.
    final binding = TestWidgetsFlutterBinding.instance;
    if (binding.inTest) {
      await binding.pump(const Duration(seconds: 11));
    }
  });
  tearDownAll(() async {
    _settingsBaseline = null;
    await releaseCallLoggerTestDatabase();
  });
}
