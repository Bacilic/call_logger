// Widget test: φόρμα εξοπλισμού — δημιουργία, επεξεργασία, απομακρυσμένη σύνδεση.
//
// Ολόκληρο αρχείο:
//   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart

import 'dart:convert';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:call_logger/core/models/floor_plan_object.dart';
import 'package:call_logger/core/models/floor_plan_object_kind.dart';
import 'package:call_logger/core/models/remote_tool.dart';
import 'package:call_logger/core/models/remote_tool_role.dart';
import 'package:call_logger/core/widgets/info_hint_icon.dart';
import 'package:call_logger/core/widgets/lexicon_spell_text_form_field.dart';
import 'package:call_logger/core/widgets/remote_tool_icon.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/models/equipment_model.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/calls/provider/remote_paths_provider.dart';
import 'package:call_logger/features/calls/utils/equipment_remote_param_key.dart';
import 'package:call_logger/features/directory/providers/catalog_validation_provider.dart';
import 'package:call_logger/features/directory/models/network_address_index.dart';
import 'package:call_logger/features/directory/providers/network_address_index_provider.dart';
import 'package:call_logger/features/directory/providers/equipment_directory_provider.dart';
import 'package:call_logger/features/directory/screens/widgets/equipment_form_dialog.dart';
import 'package:call_logger/features/directory/screens/widgets/lansweeper_asset_page_button.dart';
import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/providers/lansweeper_latest_inventory_provider.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_hints.dart';
import 'package:call_logger/features/lansweeper_inventory/widgets/lansweeper_field_hint_line.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;

import '../../../../test_reporter.dart';
import '../../../../test_setup.dart';

const _kOpenEquipmentFormButton = 'OPEN_EQUIP_FORM';
const _kNewEquipmentTitle = 'Νέος εξοπλισμός';
const _kEditEquipmentTitle = 'Επεξεργασία εξοπλισμού';
const _kUnsavedChangesPrompt = 'Θέλετε να γίνει:';
const _kNewEquipmentCode = 'EQ-CHAR-9001';
const _kRemoteVncToolName = 'UltraVNC Test';
const _kRemoteVncParamValue = '10.0.0.55';

const _kRemoteAnyDeskToolName = 'AnyDesk Test';
const _kRemoteAddressLabel =
    '$_kRemoteVncToolName - Διεύθυνση (IP ή όνομα υπολογιστή)';
const _kRemoteAnyDeskCodeLabel = 'Κωδικός AnyDesk';

RemoteTool get _kTestVncRemoteTool => RemoteTool(
  id: 1,
  name: _kRemoteVncToolName,
  role: ToolRole.vnc,
  executablePath: r'C:\vnc\viewer.exe',
  sortOrder: 1,
  isActive: true,
);

RemoteToolFormPair get _kTestVncFormPair =>
    (label: _kRemoteVncToolName, key: '1', acceptsFileParam: false);

RemoteTool get _kTestAnyDeskRemoteTool => RemoteTool(
  id: 2,
  name: _kRemoteAnyDeskToolName,
  role: ToolRole.anydesk,
  executablePath: r'C:\anydesk\ad.exe',
  sortOrder: 2,
  isActive: true,
);

RemoteToolFormPair get _kTestAnyDeskFormPair =>
    (label: _kRemoteAnyDeskToolName, key: '2', acceptsFileParam: false);

const _kRemoteIconToolName = 'VNC με εικονίδιο';

RemoteTool get _kTestRemoteToolWithIcon => RemoteTool(
  id: 10,
  name: _kRemoteIconToolName,
  role: ToolRole.vnc,
  executablePath: r'C:\vnc\viewer.exe',
  sortOrder: 1,
  isActive: true,
  iconAssetKey: 'assets/vnc_viewer.png',
);

RemoteToolFormPair get _kTestRemoteToolWithIconFormPair =>
    (label: _kRemoteIconToolName, key: '10', acceptsFileParam: false);

RemoteTool get _kTestRemoteToolWithoutIcon => RemoteTool(
  id: 11,
  name: 'Εργαλείο χωρίς εικονίδιο',
  role: ToolRole.vnc,
  executablePath: r'C:\vnc\viewer2.exe',
  sortOrder: 1,
  isActive: true,
);

RemoteToolFormPair get _kTestRemoteToolWithoutIconFormPair =>
    (label: 'Εργαλείο χωρίς εικονίδιο', key: '11', acceptsFileParam: false);

const _kRemoteRdpToolName = 'RDP Test Host';
const _kRemoteRdpAddressLabel =
    '$_kRemoteRdpToolName - Διεύθυνση (IP ή όνομα υπολογιστή)';

RemoteTool get _kTestRdpHostRemoteTool => RemoteTool(
  id: 3,
  name: _kRemoteRdpToolName,
  role: ToolRole.rdp,
  executablePath: r'C:\Windows\mstsc.exe',
  sortOrder: 3,
  isActive: true,
);

RemoteToolFormPair get _kTestRdpHostFormPair =>
    (label: _kRemoteRdpToolName, key: '3', acceptsFileParam: false);

Finder _fieldByLabel(String label) {
  return find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is InputDecorator && w.decoration.labelText == label,
    ),
    matching: find.byType(EditableText),
  );
}

Finder _codeField() => _fieldByLabel('Κωδικός *');

Finder _notesField() => _fieldByLabel('Σημειώσεις');

Finder _departmentField() => _fieldByLabel('Τμήμα');

Finder _zoneAShowInCall() =>
    find.byWidgetPredicate((w) => w is DropdownButtonFormField<int?>);

List<Override> _equipmentFormProviderOverrides({
  List<RemoteTool>? catalog,
  List<RemoteToolFormPair>? pairs,
  LansweeperInventorySnapshot? lansweeperReport,
}) {
  final base = callLoggerTestProviderOverrides(
    lansweeperReport: lansweeperReport,
  );
  final cat = catalog ?? [_kTestVncRemoteTool];
  final prs = pairs ?? [_kTestVncFormPair];
  return <Override>[
    ...base.sublist(0, 7),
    remoteToolsCatalogProvider.overrideWith((ref) async => cat),
    remoteToolsAllCatalogProvider.overrideWith((ref) async => cat),
    remoteToolFormPairsProvider.overrideWith((ref) async => prs),
    ...base.sublist(10),
  ];
}

Future<EquipmentModel> _loadEquipmentByCode(String code) async {
  final db = await DatabaseHelper.instance.database;
  final rows = await db.query(
    'equipment',
    where: 'code_equipment = ? AND COALESCE(is_deleted, 0) = 0',
    whereArgs: [code],
    limit: 1,
  );
  if (rows.isEmpty) {
    throw StateError('Equipment not found: $code');
  }
  return EquipmentModel.fromMap(rows.first);
}

Future<bool> _equipmentCodeExists(String code) async {
  final db = await DatabaseHelper.instance.database;
  final rows = await db.query(
    'equipment',
    columns: ['id'],
    where: 'code_equipment = ? AND COALESCE(is_deleted, 0) = 0',
    whereArgs: [code],
    limit: 1,
  );
  return rows.isNotEmpty;
}

/// Κάθε μηχάνημα ανήκει σε τμήμα· τα μηχανήματα των τεστ μπαίνουν στην
/// αποθήκη, ώστε η φόρμα να δέχεται την αποθήκευσή τους.
const String _kStoreDepartment = 'Αποθήκη Πληροφορικής';

Future<int> _storeDepartmentId() async {
  final db = await DatabaseHelper.instance.database;
  final rows = await db.query(
    'departments',
    columns: ['id'],
    where: 'name = ?',
    whereArgs: [_kStoreDepartment],
    limit: 1,
  );
  if (rows.isNotEmpty) return rows.first['id']! as int;
  return db.insert('departments', {
    'name': _kStoreDepartment,
    'name_key': SearchTextNormalizer.normalizeForSearch(_kStoreDepartment),
    'is_deleted': 0,
  });
}

Future<void> _seedEquipmentWithRemoteParams({
  required String code,
  required Map<String, String> remoteParams,
  String? defaultRemoteTool,
}) async {
  final db = await DatabaseHelper.instance.database;
  await db.insert('equipment', {
    'code_equipment': code,
    'remote_params': jsonEncode(remoteParams),
    'default_remote_tool': defaultRemoteTool,
    'department_id': await _storeDepartmentId(),
    'is_deleted': 0,
  });
  LookupService.instance.resetForReload();
  await LookupService.instance.loadFromDatabase();
}

/// Μηχάνημα χωρίς παραμέτρους απομακρυσμένης, όπως το γράφει η ίδια η
/// εφαρμογή (κενό, όχι «{}»). Το «{}» δεν υπάρχει σε πραγματική βάση και θα
/// έβγαζε ψεύτικη διένεξη «παράμετροι απομακρυσμένης».
Future<void> _seedPlainEquipment(String code) async {
  final db = await DatabaseHelper.instance.database;
  await db.insert('equipment', {
    'code_equipment': code,
    'department_id': await _storeDepartmentId(),
    'is_deleted': 0,
  });
  LookupService.instance.resetForReload();
  await LookupService.instance.loadFromDatabase();
}

Future<void> _openEquipmentFormInDialog(
  WidgetTester tester,
  ProviderContainer container, {
  EquipmentModel? initialEquipment,
  required EquipmentDirectoryNotifier notifier,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: true,
                  builder: (ctx) => EquipmentFormDialog(
                    initialEquipment: initialEquipment,
                    // Ο κάτοχος έρχεται από τη γραμμή του καταλόγου, όπως και
                    // στις δύο πραγματικές διαδρομές που ανοίγουν τη φόρμα.
                    // Χωρίς αυτόν η φόρμα «βλέπει» αχρέωτο εξοπλισμό και η
                    // αποθήκευση σταματά ως διένεξη — κατάσταση που δεν
                    // συμβαίνει στην εφαρμογή.
                    initialOwner: initialEquipment == null
                        ? null
                        : container
                              .read(equipmentDirectoryProvider)
                              .allItems
                              .where((row) => row.$1.id == initialEquipment.id)
                              .map((row) => row.$2)
                              .firstOrNull,
                    notifier: notifier,
                  ),
                ),
                child: const Text(_kOpenEquipmentFormButton),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text(_kOpenEquipmentFormButton));
  await pumpUntilSettledLong(tester);
}

Future<void> _pumpUntilEquipmentSaveCompletes(WidgetTester tester) {
  return pumpUntilDialogCloses(
    tester,
    isOpen: () =>
        find.text(_kNewEquipmentTitle).evaluate().isNotEmpty ||
        find.text(_kEditEquipmentTitle).evaluate().isNotEmpty,
    failMessage: 'Η φόρμα εξοπλισμού δεν έκλεισε εγκαίρως μετά την αποθήκευση',
  );
}

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  group('Φόρμα εξοπλισμού — εστίαση στο ζητούμενο πεδίο', () {
    // Διπλό κλικ σε κελί του πίνακα ανοίγει τη φόρμα ΣΤΟ πεδίο εκείνης της
    // στήλης. Ως τη διόρθωση, η φόρμα δεχόταν την παράμετρο και την αγνοούσε.
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "εστίαση"
    Future<void> expectFocusedField(
      WidgetTester tester,
      ProviderContainer container, {
      required String focusedField,
      required String expectedLabel,
    }) async {
      late EquipmentDirectoryNotifier notifier;
      late EquipmentModel existing;
      await tester.runAsync(() async {
        await container.read(lookupServiceProvider.future);
        notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        existing = container.read(equipmentDirectoryProvider).allItems.first.$1;
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => EquipmentFormDialog(
                        initialEquipment: existing,
                        notifier: notifier,
                        focusedField: focusedField,
                      ),
                    ),
                    child: const Text(_kOpenEquipmentFormButton),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(_kOpenEquipmentFormButton));
      await pumpUntilSettledLong(tester);

      final field = _fieldByLabel(expectedLabel);
      expect(
        field,
        findsOneWidget,
        reason: greekExpectMsg('Το πεδίο «$expectedLabel» πρέπει να υπάρχει'),
      );
      expect(
        tester.widget<EditableText>(field).focusNode.hasFocus,
        isTrue,
        reason: greekExpectMsg(
          'Ο κέρσορας πρέπει να βρίσκεται στο πεδίο «$expectedLabel»',
        ),
      );
    }

    testWidgets('«notes»: ο κέρσορας πάει στις Σημειώσεις', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      await expectFocusedField(
        tester,
        container,
        focusedField: 'notes',
        expectedLabel: 'Σημειώσεις',
      );
    });

    testWidgets('«code»: ο κέρσορας πάει στον Κωδικό', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      await expectFocusedField(
        tester,
        container,
        focusedField: 'code',
        expectedLabel: 'Κωδικός *',
      );
    });

    testWidgets('στήλη χωρίς πεδίο («id»): καμία κατάρρευση, καμία εστίαση', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late EquipmentDirectoryNotifier notifier;
      await tester.runAsync(() async {
        await container.read(lookupServiceProvider.future);
        notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => EquipmentFormDialog(
                        notifier: notifier,
                        focusedField: 'id',
                      ),
                    ),
                    child: const Text(_kOpenEquipmentFormButton),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(_kOpenEquipmentFormButton));
      await pumpUntilSettledLong(tester);

      expect(tester.takeException(), isNull);
      expect(find.text(_kNewEquipmentTitle), findsOneWidget);
    });
  });

  group('Φόρμα εξοπλισμού — μηνύματα απόρριψης', () {
    // Ο τοπικός ScaffoldMessenger του διαλόγου ΔΕΝ έχει Scaffold από κάτω
    // (απαγορεύεται μέσα σε DraggableDialogShell — σκοτώνει το barrier).
    // Μέχρι τη διόρθωση, κάθε μήνυμα απόρριψης έσκαγε με _AssertionError
    // «no descendant Scaffolds» και εμφανιζόταν ως δήθεν «σφάλμα βάσης».
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "διπλότυπος"
    testWidgets(
      'διπλότυπος κωδικός: εμφανίζεται μήνυμα απόρριψης, χωρίς κατάρρευση',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        late String existingCode;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          existingCode =
              (container
                          .read(equipmentDirectoryProvider)
                          .allItems
                          .first
                          .$1
                          .code ??
                      '')
                  .trim();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(
          existingCode,
          isNotEmpty,
          reason: greekExpectMsg('Το σενάριο χρειάζεται υπαρκτό κωδικό'),
        );

        await tester.enterText(_fieldByLabel('Κωδικός *'), existingCode);
        await pumpUntilSettled(tester);

        final addButton = find.widgetWithText(FilledButton, 'Προσθήκη');
        expect(
          tester.widget<FilledButton>(addButton).onPressed,
          isNotNull,
          reason: greekExpectMsg('Το κουμπί προσθήκης πρέπει να είναι ενεργό'),
        );

        // Η αποθήκευση περνά από πραγματικές async κλήσεις (βάση, κατάλογος
        // εργαλείων): ο fake χρόνος του testWidgets δεν τις προωθεί.
        await tester.tap(addButton);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await pumpUntilSettledLong(tester);

        expect(
          tester.takeException(),
          isNull,
          reason: greekExpectMsg(
            'Η απόρριψη διπλότυπου κωδικού δεν πρέπει να πετά εξαίρεση',
          ),
        );
        expect(
          find.textContaining('Υπάρχει ήδη εξοπλισμός'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Ο χρήστης πρέπει να δει γιατί απορρίφθηκε η αποθήκευση',
          ),
        );
        expect(
          find.text(_kNewEquipmentTitle),
          findsOneWidget,
          reason: greekExpectMsg('Η φόρμα μένει ανοιχτή για διόρθωση'),
        );
      },
    );
  });

  group('Φόρμα εξοπλισμού — χαρακτηρισμός (widget)', () {
    // Ο εξοπλισμός κρατά αναγνωριστικά· τα ονόματα τα ξέρει μόνο ο κατάλογος,
    // που φορτώνει ασύγχρονα. Η συμπλήρωση των δύο πεδίων δεν γίνεται πια όσο
    // ζωγραφίζεται η οθόνη, οπότε χρειάζεται δικό της τεστ.
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "γεμίζουν από τον κατάλογο"
    testWidgets(
      'άνοιγμα σε υπάρχοντα εξοπλισμό: Κάτοχος και Τμήμα γεμίζουν από τον κατάλογο',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          final notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: await _loadEquipmentByCode(kTestEquipmentCode),
            notifier: notifier,
          );
        });

        await pumpUntilSettledLong(tester);
        expect(find.text(_kEditEquipmentTitle), findsOneWidget);

        final ownerText = tester
            .widget<EditableText>(_fieldByLabel('Κάτοχος').first)
            .controller
            .text;
        expect(
          ownerText,
          contains(kTestUserLastName),
          reason: greekExpectMsg(
            'Το πεδίο Κάτοχος δείχνει τον υπάλληλο του εξοπλισμού',
          ),
        );

        final departmentText = tester
            .widget<EditableText>(_fieldByLabel('Τμήμα').first)
            .controller
            .text;
        expect(
          departmentText,
          kTestDepartmentName,
          reason: greekExpectMsg(
            'Το πεδίο Τμήμα ακολουθεί το τμήμα του κατόχου',
          ),
        );
      },
    );

    // Δύο σταθμοί: ο συνάδελφος άλλαξε την καρτέλα στο μεταξύ. «Ακύρωσε την
    // αλλαγή μου» σημαίνει ότι ΤΙΠΟΤΑ δεν γράφεται — ούτε το νέο τμήμα που
    // πληκτρολογήθηκε.
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "διένεξη με συνάδελφο"
    testWidgets(
      'διένεξη με συνάδελφο: «Ακύρωσε την αλλαγή μου» δεν δημιουργεί το νέο τμήμα',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentModel initial;
        await tester.runAsync(() async {
          await _seedPlainEquipment('EQ-CONFLICT-1');
          await container.read(lookupServiceProvider.future);
          final notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          initial = await _loadEquipmentByCode('EQ-CONFLICT-1');
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: initial,
            notifier: notifier,
          );
        });
        await pumpUntilSettledLong(tester);
        expect(find.text(_kEditEquipmentTitle), findsOneWidget);

        await tester.enterText(_fieldByLabel('Τμήμα').first, 'Ακτινολογικό');
        await pumpUntilSettled(tester);

        // Ο συνάδελφος, από άλλο σταθμό, αλλάζει τις σημειώσεις.
        await tester.runAsync(() async {
          final db = await DatabaseHelper.instance.database;
          await db.update(
            'equipment',
            {'notes': 'Αλλαγή συναδέλφου'},
            where: 'id = ?',
            whereArgs: [initial.id],
          );
        });

        final saveButton = find.widgetWithText(FilledButton, 'Αποθήκευση');
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.runAsync(() async {
          for (var i = 0; i < 60; i++) {
            if (find.text('Ακύρωσε την αλλαγή μου').evaluate().isNotEmpty) {
              return;
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump(const Duration(milliseconds: 50));
          }
        });
        expect(
          find.text('Ακύρωσε την αλλαγή μου'),
          findsOneWidget,
          reason: greekExpectMsg('Η διένεξη ρωτιέται'),
        );
        await tester.tap(find.text('Ακύρωσε την αλλαγή μου'));
        await tester.runAsync(() async {
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump(const Duration(milliseconds: 50));
          }
        });
        await flushCallLoggerSqfliteLockTimers(tester);

        final stored = await tester.runAsync(() async {
          final db = await DatabaseHelper.instance.database;
          final row = (await db.query(
            'equipment',
            where: 'id = ?',
            whereArgs: [initial.id],
          )).single;
          final newDepartment = await db.query(
            'departments',
            where: "name = 'Ακτινολογικό'",
          );
          return (row: row, newDepartment: newDepartment);
        });
        expect(stored!.row['notes'], 'Αλλαγή συναδέλφου');
        expect(
          stored.newDepartment,
          isEmpty,
          reason: greekExpectMsg(
            '«Η αποθήκευση ακυρώθηκε» σημαίνει ότι ούτε το νέο τμήμα γράφτηκε',
          ),
        );

        await flushCallLoggerSqfliteLockTimers(tester);
      },
    );

    // Μηχάνημα με ΔΥΟ κατόχους: η καρτέλα δείχνει έναν. Χωρίς να αλλάξει
    // κανείς άλλος τίποτα, η αποθήκευση δεν πρέπει να ρωτά «Κάποιος πρόλαβε».
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "δύο κατόχους"
    testWidgets('μηχάνημα με δύο κατόχους: καμία ψεύτικη διένεξη', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late EquipmentModel initial;
      await tester.runAsync(() async {
        await _seedPlainEquipment('EQ-TWO-OWNERS');
        final db = await DatabaseHelper.instance.database;
        final eqId =
            (await db.query(
                  'equipment',
                  where: "code_equipment = 'EQ-TWO-OWNERS'",
                )).single['id']
                as int;
        final dept = (await db.query('departments', limit: 1)).single['id'];
        for (final last in ['Νακαστσή', 'Διακομοπούλου']) {
          final uid = await db.insert('users', {
            'first_name': 'Μαρία',
            'last_name': last,
            'department_id': dept,
            'is_deleted': 0,
          });
          await db.insert('user_equipment', {
            'user_id': uid,
            'equipment_id': eqId,
          });
        }
        LookupService.instance.resetForReload();
        await LookupService.instance.loadFromDatabase();
        await container.read(lookupServiceProvider.future);
        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        initial = await _loadEquipmentByCode('EQ-TWO-OWNERS');
        await _openEquipmentFormInDialog(
          tester,
          container,
          initialEquipment: initial,
          notifier: notifier,
        );
      });
      await pumpUntilSettledLong(tester);

      await tester.enterText(_notesField(), 'Μόνο δική μου αλλαγή');
      await pumpUntilSettled(tester);
      final saveButton = find.widgetWithText(FilledButton, 'Αποθήκευση');
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.runAsync(() async {
        for (var i = 0; i < 60; i++) {
          if (find.text('Κάποιος πρόλαβε').evaluate().isNotEmpty) return;
          if (find.text(_kEditEquipmentTitle).evaluate().isEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      await flushCallLoggerSqfliteLockTimers(tester);

      expect(
        find.text('Κάποιος πρόλαβε'),
        findsNothing,
        reason: greekExpectMsg(
          'Κανείς άλλος δεν άλλαξε τίποτα — η ερώτηση διένεξης είναι ψεύτικη',
        ),
      );
      expect(find.text(_kEditEquipmentTitle), findsNothing);
      final stored = await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        final row = (await db.query(
          'equipment',
          where: "code_equipment = 'EQ-TWO-OWNERS'",
        )).single;
        final owners = await db.rawQuery(
          'SELECT u.last_name FROM user_equipment ue '
          'JOIN users u ON u.id = ue.user_id WHERE ue.equipment_id = ? '
          'ORDER BY u.last_name',
          [row['id']],
        );
        return (row: row, owners: owners);
      });
      expect(stored!.row['notes'], 'Μόνο δική μου αλλαγή');
      expect(
        stored.owners.map((r) => r['last_name']),
        ['Διακομοπούλου', 'Νακαστσή'],
        reason: greekExpectMsg(
          'Η καρτέλα δείχνει έναν κάτοχο — ο δεύτερος δεν χάνεται',
        ),
      );
    });

    // Κοινό μηχάνημα: ο κάτοχος που φαίνεται αλλάζει σε υπάλληλο ΑΛΛΟΥ
    // τμήματος — ρωτιέται η τύχη του μηχανήματος (απόφαση Διευθυντή 03/10).
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "κάτοχος σε άλλο τμήμα"
    Future<({int eq, int newOwner, List<int> oldOwners})> changeOwnerAcross(
      WidgetTester tester, {
      required String tag,
      required String answer,
    }) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late ({int eq, int newOwner, List<int> oldOwners}) ids;
      late String newOwnerName;
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        Future<int> department(String name) => db.insert('departments', {
          'name': name,
          'name_key': SearchTextNormalizer.normalizeForSearch(name),
          'is_deleted': 0,
        });
        final secretariat = await department('Γραμματεία $tag');
        final leaves = await department('Άδειες $tag');
        Future<int> person(String last, int dept) => db.insert('users', {
          'first_name': 'Μαρία',
          'last_name': '$last $tag',
          'department_id': dept,
          'is_deleted': 0,
        });
        final nakastsi = await person('Νακαστσή', secretariat);
        final diakomopoulou = await person('Διακομοπούλου', secretariat);
        final newOwner = await person('Κακαβελάκη', leaves);
        await _seedPlainEquipment('3140-$tag');
        final eq =
            (await db.query(
                  'equipment',
                  where: 'code_equipment = ?',
                  whereArgs: ['3140-$tag'],
                )).single['id']
                as int;
        for (final owner in [nakastsi, diakomopoulou]) {
          await db.insert('user_equipment', {
            'user_id': owner,
            'equipment_id': eq,
          });
        }
        ids = (
          eq: eq,
          newOwner: newOwner,
          oldOwners: [nakastsi, diakomopoulou],
        );
        LookupService.instance.resetForReload();
        await LookupService.instance.loadFromDatabase();
        await container.read(lookupServiceProvider.future);
        newOwnerName = LookupService.instance.findUserById(newOwner)!.name!;
        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        await _openEquipmentFormInDialog(
          tester,
          container,
          initialEquipment: await _loadEquipmentByCode('3140-$tag'),
          notifier: notifier,
        );
      });
      await pumpUntilSettledLong(tester);

      await tester.enterText(_fieldByLabel('Κάτοχος').first, newOwnerName);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpUntilSettledLong(tester);
      final saveButton = find.widgetWithText(FilledButton, 'Αποθήκευση');
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.runAsync(() async {
        for (var i = 0; i < 60; i++) {
          if (find.text('Κοινός εξοπλισμός').evaluate().isNotEmpty) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      expect(
        find.textContaining('μοιράζεται με:'),
        findsOneWidget,
        reason: greekExpectMsg('Η τύχη του κοινού μηχανήματος ρωτιέται'),
      );
      await tester.tap(find.text(answer).last);
      await tester.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      await flushCallLoggerSqfliteLockTimers(tester);
      return ids;
    }

    Future<List<Object?>> ownersOf(WidgetTester tester, int eq) async =>
        (await tester.runAsync(() async {
          final db = await DatabaseHelper.instance.database;
          return (await db.query(
            'user_equipment',
            where: 'equipment_id = ?',
            whereArgs: [eq],
            orderBy: 'user_id',
          )).map((r) => r['user_id']).toList();
        }))!;

    testWidgets('κάτοχος σε άλλο τμήμα: «Μεταφορά» κρατά μόνο τον νέο', (
      tester,
    ) async {
      final ids = await changeOwnerAcross(
        tester,
        tag: 'X1',
        answer: 'Μεταφορά',
      );
      expect(await ownersOf(tester, ids.eq), [ids.newOwner]);
      expect(find.text(_kEditEquipmentTitle), findsNothing);
    });

    testWidgets('κάτοχος σε άλλο τμήμα: «Ακύρωση» δεν γράφει τίποτα', (
      tester,
    ) async {
      final ids = await changeOwnerAcross(tester, tag: 'X2', answer: 'Ακύρωση');
      expect(await ownersOf(tester, ids.eq), ids.oldOwners);
      expect(
        find.text(_kEditEquipmentTitle),
        findsOneWidget,
        reason: greekExpectMsg('Πίσω στη φόρμα'),
      );
    });

    // Η απόρριψη διπλότυπου γίνεται πριν από κάθε εγγραφή: το νέο τμήμα που
    // γράφτηκε στη φόρμα δεν δημιουργείται για αποθήκευση που απορρίπτεται.
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "διπλότυπος κωδικός"
    testWidgets('διπλότυπος κωδικός: η απόρριψη δεν αφήνει πίσω νέο τμήμα', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late EquipmentModel initial;
      await tester.runAsync(() async {
        await _seedPlainEquipment('EQ-DUP-A');
        await _seedPlainEquipment('EQ-DUP-B');
        await container.read(lookupServiceProvider.future);
        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        initial = await _loadEquipmentByCode('EQ-DUP-A');
        await _openEquipmentFormInDialog(
          tester,
          container,
          initialEquipment: initial,
          notifier: notifier,
        );
      });
      await pumpUntilSettledLong(tester);

      await tester.enterText(_codeField(), 'EQ-DUP-B');
      await tester.enterText(_fieldByLabel('Τμήμα').first, 'Ακτινολογικό');
      await pumpUntilSettled(tester);

      final saveButton = find.widgetWithText(FilledButton, 'Αποθήκευση');
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.runAsync(() async {
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
        }
      });
      await flushCallLoggerSqfliteLockTimers(tester);

      expect(
        find.text(
          'Υπάρχει ήδη εξοπλισμός με αυτόν τον κωδικό. Διορθώστε τα δεδομένα.',
        ),
        findsOneWidget,
      );
      final newDepartment = await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        return db.query('departments', where: "name = 'Ακτινολογικό'");
      });
      expect(
        newDepartment,
        isEmpty,
        reason: greekExpectMsg(
          'Αποθήκευση που απορρίπτεται δεν αφήνει πίσω νέο τμήμα',
        ),
      );

      await flushCallLoggerSqfliteLockTimers(tester);
    });

    // «Κράτα τη δική μου αλλαγή»: η ερώτηση γίνεται μία φορά, και η
    // αποθήκευση ολοκληρώνεται χωρίς δεύτερη.
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "διένεξη με συνάδελφο"
    testWidgets(
      'διένεξη με συνάδελφο: «Κράτα τη δική μου αλλαγή» αποθηκεύει με μία ερώτηση',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentModel initial;
        await tester.runAsync(() async {
          await _seedPlainEquipment('EQ-CONFLICT-2');
          await container.read(lookupServiceProvider.future);
          final notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          initial = await _loadEquipmentByCode('EQ-CONFLICT-2');
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: initial,
            notifier: notifier,
          );
        });
        await pumpUntilSettledLong(tester);
        expect(find.text(_kEditEquipmentTitle), findsOneWidget);

        await tester.enterText(_fieldByLabel('Τμήμα').first, 'Ακτινολογικό');
        await pumpUntilSettled(tester);

        // Ο συνάδελφος, από άλλο σταθμό, αλλάζει τις σημειώσεις.
        await tester.runAsync(() async {
          final db = await DatabaseHelper.instance.database;
          await db.update(
            'equipment',
            {'notes': 'Αλλαγή συναδέλφου'},
            where: 'id = ?',
            whereArgs: [initial.id],
          );
        });

        final saveButton = find.widgetWithText(FilledButton, 'Αποθήκευση');
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.runAsync(() async {
          for (var i = 0; i < 60; i++) {
            if (find.text('Ακύρωσε την αλλαγή μου').evaluate().isNotEmpty) {
              return;
            }
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump(const Duration(milliseconds: 50));
          }
        });
        expect(
          find.text('Ακύρωσε την αλλαγή μου'),
          findsOneWidget,
          reason: greekExpectMsg('Η διένεξη ρωτιέται'),
        );
        await tester.tap(find.text('Κράτα τη δική μου αλλαγή'));
        await tester.runAsync(() async {
          for (var i = 0; i < 60; i++) {
            if (find.text(_kEditEquipmentTitle).evaluate().isEmpty) return;
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump(const Duration(milliseconds: 50));
          }
        });
        expect(
          find.text('Κράτα τη δική μου αλλαγή'),
          findsNothing,
          reason: greekExpectMsg('Η διένεξη δεν ρωτιέται δεύτερη φορά'),
        );
        expect(
          find.text(_kEditEquipmentTitle),
          findsNothing,
          reason: greekExpectMsg(
            'Η αποθήκευση ολοκληρώθηκε και η φόρμα έκλεισε',
          ),
        );
        await flushCallLoggerSqfliteLockTimers(tester);

        final stored = await tester.runAsync(() async {
          final db = await DatabaseHelper.instance.database;
          final row = (await db.query(
            'equipment',
            where: 'id = ?',
            whereArgs: [initial.id],
          )).single;
          final newDepartment = await db.query(
            'departments',
            where: "name = 'Ακτινολογικό'",
          );
          return (row: row, newDepartment: newDepartment);
        });
        expect(
          stored!.row['notes'] ?? '',
          isNot('Αλλαγή συναδέλφου'),
          reason: greekExpectMsg('Η δική μου εικόνα γράφτηκε από πάνω'),
        );
        expect(stored.newDepartment, hasLength(1));
        expect(stored.row['department_id'], stored.newDepartment.single['id']);

        await flushCallLoggerSqfliteLockTimers(tester);
      },
    );

    // Ο εγγενής ορθογραφικός έλεγχος είναι απενεργοποιημένος στα Windows· το
    // πεδίο πρέπει να χρησιμοποιεί το πεδίο-συστατικό του Λεξικού.
    //   flutter test test/features/directory/screens/widgets/equipment_form_dialog_test.dart --plain-name "Τοποθεσία"
    testWidgets('η «Τοποθεσία» έχει ορθογραφικό έλεγχο Λεξικού', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late EquipmentDirectoryNotifier notifier;
      await tester.runAsync(() async {
        await container.read(lookupServiceProvider.future);
        notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        await _openEquipmentFormInDialog(tester, container, notifier: notifier);
      });

      expect(find.text(_kNewEquipmentTitle), findsOneWidget);

      final locationField = find.ancestor(
        of: find.text('Τοποθεσία'),
        matching: find.byType(LexiconSpellTextFormField),
      );
      expect(
        locationField,
        findsOneWidget,
        reason: greekExpectMsg(
          'Η «Τοποθεσία» πρέπει να χρησιμοποιεί LexiconSpellTextFormField — ο '
          'εγγενής έλεγχος των Windows δεν λειτουργεί ποτέ',
        ),
      );

      await flushCallLoggerSqfliteLockTimers(tester);
    });

    testWidgets(
      'δημιουργία: διάλογος αποδίδεται και η αποθήκευση μπλοκάρεται χωρίς κωδικό',
      (tester) async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(find.text(_kNewEquipmentTitle), findsOneWidget);

        await tester.enterText(_notesField(), 'Σημείωση χωρίς κωδικό');
        await pumpUntilSettled(tester);

        final addButton = find.widgetWithText(FilledButton, 'Προσθήκη');
        expect(addButton, findsOneWidget);
        expect(
          tester.widget<FilledButton>(addButton).onPressed,
          isNull,
          reason: greekExpectMsg(
            'Η προσθήκη απενεργοποιείται όταν λείπει ο υποχρεωτικός κωδικός',
          ),
        );
      },
    );

    testWidgets('δημιουργία: επιτυχής αποθήκευση νέου εξοπλισμού στη βάση', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late EquipmentDirectoryNotifier notifier;
      await tester.runAsync(() async {
        await container.read(lookupServiceProvider.future);
        notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        await _openEquipmentFormInDialog(tester, container, notifier: notifier);
      });

      await tester.enterText(_codeField(), _kNewEquipmentCode);
      await tester.enterText(_departmentField(), _kStoreDepartment);
      await pumpUntilSettled(tester);

      final addButton = find.widgetWithText(FilledButton, 'Προσθήκη');
      expect(
        tester.widget<FilledButton>(addButton).onPressed,
        isNotNull,
        reason: greekExpectMsg(
          'Η προσθήκη ενεργοποιείται με συμπληρωμένο κωδικό',
        ),
      );

      await tester.tap(addButton);
      await pumpUntilSettled(tester);
      await _pumpUntilEquipmentSaveCompletes(tester);

      final exists = await tester.runAsync(
        () => _equipmentCodeExists(_kNewEquipmentCode),
      );
      expect(exists, isTrue);
    });

    testWidgets(
      'δημιουργία χωρίς τμήμα και χωρίς κάτοχο: δεν αποθηκεύεται, λέει γιατί',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        await tester.enterText(_codeField(), 'EQ-ORPHAN-9003');
        await pumpUntilSettled(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Προσθήκη'));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await pumpUntilSettledLong(tester);

        // Μέσα στη φόρμα, όχι θολό πίσω από το σκούρο φόντο του διαλόγου.
        expect(
          find.descendant(
            of: find.byType(EquipmentFormDialog),
            matching: find.text(kEquipmentWithoutDepartmentRejection),
          ),
          findsOneWidget,
        );
        final exists = await tester.runAsync(
          () => _equipmentCodeExists('EQ-ORPHAN-9003'),
        );
        expect(
          exists,
          isFalse,
          reason: greekExpectMsg(
            'Μηχάνημα που δεν ανήκει πουθενά δεν γράφεται στη βάση',
          ),
        );
      },
    );

    testWidgets(
      'δημιουργία: το αναγνωριστικό Lansweeper που πληκτρολογήθηκε γράφεται στη βάση',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        await tester.enterText(_codeField(), 'EQ-LSID-9002');
        await tester.enterText(_departmentField(), _kStoreDepartment);
        await tester.enterText(
          _fieldByLabel('Αναγνωριστικό Lansweeper'),
          'PRINTER-B2',
        );
        await pumpUntilSettled(tester);

        await tester.tap(find.widgetWithText(FilledButton, 'Προσθήκη'));
        await pumpUntilSettled(tester);
        await _pumpUntilEquipmentSaveCompletes(tester);

        final stored = await tester.runAsync(() async {
          final db = await DatabaseHelper.instance.database;
          final rows = await db.query(
            'equipment',
            columns: ['lansweeper_asset_name'],
            where: 'code_equipment = ?',
            whereArgs: ['EQ-LSID-9002'],
            limit: 1,
          );
          return rows.isEmpty
              ? null
              : rows.first['lansweeper_asset_name'] as String?;
        });
        expect(stored, 'PRINTER-B2');
      },
    );

    testWidgets('επεξεργασία: το άδειασμα Σημειώσεων γράφεται στη βάση', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      late EquipmentDirectoryNotifier notifier;
      late EquipmentModel initial;
      await tester.runAsync(() async {
        await container.read(lookupServiceProvider.future);
        notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        // Ο εξοπλισμός αποκτά σημειώσεις, ώστε το άδειασμα να έχει κάτι να
        // καθαρίσει.
        final seeded = await _loadEquipmentByCode(kTestEquipmentCode);
        final db = await DatabaseHelper.instance.database;
        await db.update(
          'equipment',
          {'notes': 'Θέλει τόνερ'},
          where: 'id = ?',
          whereArgs: [seeded.id],
        );
        await notifier.load();
        initial = await _loadEquipmentByCode(kTestEquipmentCode);
        await _openEquipmentFormInDialog(
          tester,
          container,
          initialEquipment: initial,
          notifier: notifier,
        );
      });

      await pumpUntilSettledLong(tester);
      expect(find.text(_kEditEquipmentTitle), findsOneWidget);

      await tester.enterText(_notesField(), '');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Αποθήκευση'));
      await pumpUntilSettled(tester);
      await _pumpUntilEquipmentSaveCompletes(tester);

      final row = await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        final rows = await db.query(
          'equipment',
          columns: ['notes'],
          where: 'id = ?',
          whereArgs: [initial.id],
          limit: 1,
        );
        return rows.first;
      });
      expect(
        (row!['notes'] as String?) ?? '',
        isEmpty,
        reason: greekExpectMsg('Το άδειασμα των Σημειώσεων γράφεται στη βάση'),
      );
    });

    testWidgets(
      'επεξεργασία: αλλαγή εμφανίζει διάλογο με τρεις επιλογές, χωρίς αλλαγές όχι',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        late EquipmentModel initial;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          initial = await _loadEquipmentByCode(kTestEquipmentCode);
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: initial,
            notifier: notifier,
          );
        });

        expect(find.text(_kEditEquipmentTitle), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Ακύρωση'));
        await pumpUntilSettled(tester);
        expect(find.textContaining(_kUnsavedChangesPrompt), findsNothing);
        expect(find.text(_kEditEquipmentTitle), findsNothing);

        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          await notifier.load();
          initial = await _loadEquipmentByCode(kTestEquipmentCode);
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: initial,
            notifier: notifier,
          );
        });

        await pumpUntilSettledLong(tester);
        expect(
          find.textContaining('Δεν υπάρχουν ενεργά εργαλεία'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Η φόρμα ολοκληρώνει bootstrap πριν την επεξεργασία πεδίων',
          ),
        );

        // Οι Σημειώσεις είναι πάντα ελεύθερες· η Τοποθεσία κλειδώνει όταν ο
        // εξοπλισμός έχει κάτοχο, οπότε δεν κάνει για «οποιαδήποτε αλλαγή».
        await tester.enterText(_notesField(), 'Σημείωση δοκιμής');
        await pumpUntilSettled(tester);
        final saveButton = find.widgetWithText(FilledButton, 'Αποθήκευση');
        expect(
          tester.widget<FilledButton>(saveButton).onPressed,
          isNotNull,
          reason: greekExpectMsg(
            'Η αλλαγή σημειώσεων ενεργοποιεί την αποθήκευση',
          ),
        );
        await tester.tapAt(const Offset(8, 8));
        await pumpUntilSettled(tester);

        expect(find.text('Μη αποθηκευμένες αλλαγές'), findsOneWidget);
        expect(find.textContaining(_kUnsavedChangesPrompt), findsOneWidget);
        expect(find.text('Διατήρηση'), findsOneWidget);
        expect(find.text('Ακύρωση Αλλαγών'), findsOneWidget);
        expect(find.text('Επεξεργασία'), findsOneWidget);
        expect(find.text(_kEditEquipmentTitle), findsOneWidget);
      },
    );

    testWidgets(
      'επεξεργασία: εξοπλισμός με remote_params εμφανίζει το πεδίο παραμέτρου με την τιμή',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const remoteCode = 'EQ-REMOTE-FIELD';
        await tester.runAsync(() async {
          await _seedEquipmentWithRemoteParams(
            code: remoteCode,
            remoteParams: const {'1': _kRemoteVncParamValue},
          );
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          final initial = await _loadEquipmentByCode(remoteCode);
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: initial,
            notifier: notifier,
          );
        });

        expect(find.text(_kEditEquipmentTitle), findsOneWidget);
        expect(
          find.widgetWithText(TextFormField, _kRemoteAddressLabel),
          findsOneWidget,
          reason: greekExpectMsg(
            'Το πεδίο παραμέτρου του εργαλείου εμφανίζεται πάντα (χωρίς chips)',
          ),
        );
        expect(
          find.textContaining(_kRemoteVncParamValue),
          findsOneWidget,
          reason: greekExpectMsg(
            'Η αποθηκευμένη τιμή παραμέτρου εμφανίζεται στο πεδίο',
          ),
        );
      },
    );

    testWidgets('διεύθυνση που έχει ήδη συσκευή του χάρτη: φαίνεται ποια', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const remoteCode = 'EQ-MAP-CLASH';
      // Μοναδική IP: άλλα τεστ του αρχείου αφήνουν μηχανήματα με τη δική τους.
      const mapIp = '10.99.0.77';
      await tester.runAsync(() async {
        await _seedEquipmentWithRemoteParams(
          code: remoteCode,
          remoteParams: const {'1': mapIp},
        );
      });

      const printer = FloorPlanObjectKind(
        id: 1,
        name: 'Εκτυπωτής',
        symbol: FloorPlanSymbol.printer,
      );
      final index = NetworkAddressIndex.build(
        mapDevices: const [
          FloorPlanObject(
            id: 1,
            floorId: 1,
            kindId: 1,
            center: Offset.zero,
            name: 'Εκτυπωτής Γραμματείας',
            ip: mapIp,
          ),
        ],
        kinds: const {1: printer},
        equipment: const [],
        tools: [_kTestVncRemoteTool],
      );
      final container = ProviderContainer(
        overrides: [
          ..._equipmentFormProviderOverrides(),
          networkAddressIndexProvider.overrideWith((ref) async => index),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await container.read(lookupServiceProvider.future);
        // Κανόνες και κατάλογος διευθύνσεων έτοιμοι πριν ανοίξει η φόρμα.
        container.listen(networkAddressIndexProvider, (_, _) {});
        await container.read(networkAddressIndexProvider.future);
        await container.read(catalogValidationServiceProvider.future);
        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        final initial = await _loadEquipmentByCode(remoteCode);
        await _openEquipmentFormInDialog(
          tester,
          container,
          initialEquipment: initial,
          notifier: notifier,
        );
      });
      await tester.pump();

      expect(
        find.textContaining('συσκευή «Εκτυπωτής Γραμματείας» του χάρτη'),
        findsOneWidget,
        reason: greekExpectMsg(
          'Η IP του μηχανήματος είναι ήδη μιας συσκευής του χάρτη',
        ),
      );
    });

    testWidgets(
      'αναφορά Lansweeper: γραμμή κατάστασης, κουμπί σελίδας με κενό αριθμό, '
      'και η «Συμπλήρωση» διορθώνει την IP της σύνδεσης',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.runAsync(() async {
          await _seedEquipmentWithRemoteParams(
            code: '3438',
            remoteParams: const {'1': _kRemoteVncParamValue},
          );
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(
            lansweeperReport: LansweeperInventorySnapshot(
              report: LansweeperInventoryReport(
                id: 1,
                exportedAt: DateTime(2026, 12, 8),
                importedAt: DateTime(2026, 12, 8),
                importedBy: null,
                fileName: 'report.csv',
                assetCount: 1,
              ),
              assets: const [
                LansweeperInventoryAsset(
                  assetId: 290,
                  name: 'PC3438',
                  ip: '10.10.223.24',
                  status: 'Active',
                  lastScan: '07/12/2026 10:00:00',
                ),
              ],
            ),
          ),
        );
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          await container.read(lansweeperLatestInventoryProvider.future);
          final notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: await _loadEquipmentByCode('3438'),
            notifier: notifier,
          );
        });
        await tester.pump();

        expect(
          find.textContaining('κατάσταση Active · τελευταία σάρωση 07/12/2026'),
          findsOneWidget,
        );
        expect(find.byType(LansweeperAssetPageButton), findsOneWidget);

        final ipHint = find.ancestor(
          of: find.textContaining('όχι $_kRemoteVncParamValue'),
          matching: find.byType(LansweeperFieldHintLine),
        );
        await tester.tap(
          find.descendant(of: ipHint, matching: find.text('Συμπλήρωση')),
        );
        await tester.pump();
        expect(find.textContaining('όχι $_kRemoteVncParamValue'), findsNothing);
        expect(
          find.widgetWithText(TextFormField, '10.10.223.24'),
          findsOneWidget,
        );
        // Το κουμπί της σελίδας διαβάζει τη ρύθμισή του με χρονόμετρο.
        await tester.pump(const Duration(milliseconds: 1));
      },
    );

    testWidgets(
      'αποκλειστικότητα ανά εξοπλισμό: «Μόνο ένα» αποθηκεύει __exclusive_tool__ και «Όλα» το καθαρίζει',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const code = 'EQ-EXCLUSIVE-01';
        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(
            catalog: [_kTestVncRemoteTool, _kTestAnyDeskRemoteTool],
            pairs: [_kTestVncFormPair, _kTestAnyDeskFormPair],
          ),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        await tester.enterText(_codeField(), code);
        await tester.enterText(_departmentField(), _kStoreDepartment);
        await pumpUntilSettled(tester);

        await tester.enterText(
          find.widgetWithText(TextFormField, _kRemoteAddressLabel),
          '10.0.0.55',
        );
        await pumpUntilSettled(tester);
        await tester.enterText(
          find.widgetWithText(TextFormField, _kRemoteAnyDeskCodeLabel),
          '123456789',
        );
        await pumpUntilSettled(tester);

        await tester.tap(_zoneAShowInCall());
        await pumpUntilSettled(tester);
        await tester.tap(find.text('Μόνο: $_kRemoteAnyDeskToolName').last);
        await pumpUntilSettled(tester);

        await tester.tap(find.widgetWithText(FilledButton, 'Προσθήκη'));
        await pumpUntilSettled(tester);
        await _pumpUntilEquipmentSaveCompletes(tester);

        final savedFirst = await tester.runAsync(
          () => _loadEquipmentByCode(code),
        );
        expect(savedFirst, isNotNull);
        expect(
          savedFirst!.remoteParams[EquipmentRemoteParamKey.exclusiveToolKey],
          '2',
          reason: greekExpectMsg(
            'Η επιλογή «Μόνο: AnyDesk» αποθηκεύει το αποκλειστικό εργαλείο',
          ),
        );

        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: savedFirst,
            notifier: notifier,
          );
        });

        await tester.tap(_zoneAShowInCall());
        await pumpUntilSettled(tester);
        await tester.tap(find.text('Όλα τα εργαλεία').last);
        await pumpUntilSettled(tester);

        await tester.tap(find.widgetWithText(FilledButton, 'Αποθήκευση'));
        await pumpUntilSettled(tester);
        await _pumpUntilEquipmentSaveCompletes(tester);

        final savedAfter = await tester.runAsync(
          () => _loadEquipmentByCode(code),
        );
        expect(savedAfter, isNotNull);
        expect(
          savedAfter!.remoteParams.containsKey(
            EquipmentRemoteParamKey.exclusiveToolKey,
          ),
          isFalse,
          reason: greekExpectMsg(
            'Η επιλογή «Όλα» καθαρίζει το αποκλειστικό εργαλείο',
          ),
        );
      },
    );

    testWidgets(
      'ζώνη Β: εμφανίζει InfoHintIcon στο πεδίο παραμέτρου απομακρυσμένης',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(find.text(_kNewEquipmentTitle), findsOneWidget);
        expect(
          find.byType(InfoHintIcon),
          findsWidgets,
          reason: greekExpectMsg(
            'Το επεξηγηματικό εικονίδιο (i) εμφανίζεται στο πεδίο παραμέτρου',
          ),
        );
      },
    );

    testWidgets(
      'ζώνη Β: εμφανίζει RemoteToolIcon στο πεδίο παραμέτρου όταν το εργαλείο έχει iconAssetKey',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(
            catalog: [_kTestRemoteToolWithIcon],
            pairs: [_kTestRemoteToolWithIconFormPair],
          ),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(find.text(_kNewEquipmentTitle), findsOneWidget);
        expect(
          find.byType(RemoteToolIcon),
          findsWidgets,
          reason: greekExpectMsg(
            'Το εικονίδιο εργαλείου εμφανίζεται μπροστά από το πεδίο παραμέτρου',
          ),
        );
      },
    );

    testWidgets(
      'ζώνη Β: δεν εμφανίζει RemoteToolIcon όταν το εργαλείο δεν έχει iconAssetKey',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(
            catalog: [_kTestRemoteToolWithoutIcon],
            pairs: [_kTestRemoteToolWithoutIconFormPair],
          ),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(find.text(_kNewEquipmentTitle), findsOneWidget);
        expect(
          find.byType(RemoteToolIcon),
          findsNothing,
          reason: greekExpectMsg(
            'Χωρίς iconAssetKey δεν εμφανίζεται εικονίδιο στο πεδίο παραμέτρου',
          ),
        );
      },
    );

    testWidgets(
      'ζώνη Β: VNC hint PC+κωδικός ζωντανά και νέος υπότιτλος ενότητας',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(find.text(_kNewEquipmentTitle), findsOneWidget);

        await tester.enterText(_codeField(), '1002');
        await pumpUntilSettled(tester);

        expect(
          find.byWidgetPredicate(
            (w) => w is InputDecorator && w.decoration.hintText == 'PC1002',
          ),
          findsNWidgets(2),
          reason: greekExpectMsg(
            'Δύο πεδία δείχνουν ως hint τον προεπιλεγμένο στόχο PC+κωδικό: '
            'το VNC και το «Αναγνωριστικό Lansweeper» (κοινός κανόνας)',
          ),
        );
        expect(
          find.textContaining('Αφήστε κενό για απενεργοποίηση'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Ο υπότιτλος της ενότητας παραμέτρων ενημερώνεται',
          ),
        );
        expect(
          find.text('Κενό = στέλνεται αυτόματα η τιμή PC1002'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Το κείμενο βοήθειας ονομάζει την τιμή που θα σταλεί, ώστε να '
            'φαίνεται χωρίς να χρειάζεται εστίαση στο πεδίο',
          ),
        );
      },
    );
    testWidgets(
      'επεξεργασία: αλλαγή IP VNC εμφανίζει SnackBar με παλιά → νέα τιμή',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const remoteCode = 'EQ-REMOTE-SNACK';
        const oldIp = '10.0.0.55';
        const newIp = '10.0.0.99';
        await tester.runAsync(() async {
          await _seedEquipmentWithRemoteParams(
            code: remoteCode,
            remoteParams: const {'1': oldIp},
          );
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          final initial = await _loadEquipmentByCode(remoteCode);
          await _openEquipmentFormInDialog(
            tester,
            container,
            initialEquipment: initial,
            notifier: notifier,
          );
        });

        expect(find.text(_kEditEquipmentTitle), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextFormField, _kRemoteAddressLabel),
          newIp,
        );
        await pumpUntilSettled(tester);

        await tester.tap(find.widgetWithText(FilledButton, 'Αποθήκευση'));
        await pumpUntilSettled(tester);
        await _pumpUntilEquipmentSaveCompletes(tester);
        await pumpUntilSettled(tester);

        expect(
          find.textContaining('$oldIp → $newIp'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Το SnackBar επιβεβαίωσης πρέπει να δείχνει παλιά → νέα IP',
          ),
        );
      },
    );

    testWidgets(
      'RDP host: πληκτρολόγηση «10,10,25,12» εμφανίζεται ως «10.10.25.12»',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: _equipmentFormProviderOverrides(
            catalog: [_kTestRdpHostRemoteTool],
            pairs: [_kTestRdpHostFormPair],
          ),
        );
        addTearDown(container.dispose);

        late EquipmentDirectoryNotifier notifier;
        await tester.runAsync(() async {
          await container.read(lookupServiceProvider.future);
          notifier = container.read(equipmentDirectoryProvider.notifier);
          await notifier.load();
          await _openEquipmentFormInDialog(
            tester,
            container,
            notifier: notifier,
          );
        });

        expect(find.text(_kNewEquipmentTitle), findsOneWidget);

        final rdpField = find.widgetWithText(
          TextFormField,
          _kRemoteRdpAddressLabel,
        );
        expect(rdpField, findsOneWidget);

        await tester.enterText(rdpField, '10,10,25,12');
        await pumpUntilSettled(tester);

        expect(
          find.textContaining('10.10.25.12'),
          findsOneWidget,
          reason: greekExpectMsg(
            'Το κόμμα του numpad πρέπει να μετατρέπεται σε τελεία στο πεδίο RDP',
          ),
        );
      },
    );
  });
}
