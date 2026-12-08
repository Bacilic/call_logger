// Widget test: snackbar διαγραφής DepartmentsTab — κλείσιμο με Χ μετά dispose του tab.
//
// Ολόκληρο αρχείο:
//   flutter test test/features/directory/screens/widgets/departments_tab_snackbar_test.dart

import 'package:call_logger/core/models/building_map_floor.dart';
import 'package:call_logger/features/directory/building_map/providers/building_map_providers.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:call_logger/features/directory/providers/department_directory_provider.dart';
import 'package:call_logger/features/directory/screens/widgets/departments_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../test_setup.dart';
import '../../../../helpers/mass_deletion_confirm.dart';

class _FakeDepartmentDirectoryNotifier extends DepartmentDirectoryNotifier {
  _FakeDepartmentDirectoryNotifier(this._initialState);

  final DepartmentDirectoryState _initialState;

  @override
  DepartmentDirectoryState build() => _initialState;

  @override
  Future<void> loadDepartments() async {}

  @override
  Future<void> undoLastDelete() async {
    state = DepartmentDirectoryState(
      allDepartments: state.allDepartments,
      filteredDepartments: state.filteredDepartments,
      searchQuery: state.searchQuery,
      sortColumn: state.sortColumn,
      sortAscending: state.sortAscending,
      selectedIds: state.selectedIds,
      lastDeleted: null,
      focusedRowIndex: state.focusedRowIndex,
      columnOrder: state.columnOrder,
      visibleColumnKeys: state.visibleColumnKeys,
    );
  }
}

class _DepartmentsTabHost extends StatefulWidget {
  const _DepartmentsTabHost();

  @override
  State<_DepartmentsTabHost> createState() => _DepartmentsTabHostState();
}

class _DepartmentsTabHostState extends State<_DepartmentsTabHost> {
  bool _showTab = true;

  void removeTab() => setState(() => _showTab = false);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _showTab ? const DepartmentsTab() : const SizedBox.shrink(),
    );
  }
}

/// Διαγράφει την επιλεγμένη εγγραφή από την καρτέλα και περιμένει το μήνυμα
/// της διαγραφής, με το κουμπί «Αναίρεση».
Future<void> _deleteAndWaitForSnackBar(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  const deptId = 9002;
  final department = DepartmentModel(id: deptId, name: 'Snack Τμήμα');
  final initial = DepartmentDirectoryState(
    allDepartments: [department],
    filteredDepartments: [department],
    selectedIds: {deptId},
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...callLoggerTestProviderOverrides(),
        departmentDirectoryProvider.overrideWith(
          () => _FakeDepartmentDirectoryNotifier(initial),
        ),
        buildingMapFloorsCatalogProvider.overrideWith(
          (ref) async => const <BuildingMapFloor>[],
        ),
      ],
      child: const MaterialApp(home: _DepartmentsTabHost()),
    ),
  );
  await tester.pumpAndSettle();

  expect(find.text('Διαγραφή'), findsOneWidget);
  await tester.tap(find.text('Διαγραφή'));
  await tester.pumpAndSettle();
  await typeWholeCatalogConfirmWord(tester);

  await tester.tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Διαγραφή'),
    ),
  );
  for (var i = 0; i < 60 && find.byType(SnackBar).evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  expect(find.byType(SnackBar), findsOneWidget);
  // Έλεγχος ότι είναι το snackbar της διαγραφής, ΧΩΡΙΣ καθήλωση στο ακριβές
  // κείμενο: η σύνοψη ονομάζει πάντα το τμήμα, ενώ η διατύπωση γύρω του
  // (ενικός/πληθυντικός, μεταφορές στοιχείων) αλλάζει νόμιμα.
  expect(
    find.descendant(
      of: find.byType(SnackBar),
      matching: find.textContaining('Snack Τμήμα'),
    ),
    findsOneWidget,
  );
}

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  testWidgets(
    'DepartmentsTab: πάτημα Χ στο snackbar διαγραφής μετά dispose του tab δεν ρίχνει εξαίρεση',
    (tester) async {
      await _deleteAndWaitForSnackBar(tester);

      final hostState = tester.state(
        find.byType(_DepartmentsTabHost),
      ) as _DepartmentsTabHostState;
      hostState.removeTab();
      await tester.pump();

      expect(find.byType(DepartmentsTab), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);

      final closeIcon = find.descendant(
        of: find.byType(SnackBar),
        matching: find.byIcon(Icons.close),
      );
      expect(closeIcon, findsOneWidget);
      final closeButtonFinder = find.ancestor(
        of: closeIcon,
        matching: find.byType(IconButton),
      );
      expect(closeButtonFinder, findsOneWidget);
      final closeButton = tester.widget<IconButton>(closeButtonFinder);
      expect(closeButton.onPressed, isNotNull);
      closeButton.onPressed!();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);

      await flushCallLoggerSqfliteLockTimers(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  // Δ9, απόφαση Διευθυντή 06/12/2026: τα 5″ δεν έφταναν για να διαβαστεί το
  // μήνυμα και να πατηθεί η «Αναίρεση». Η αναίρεση μένει προσωρινή (σε
  // αντίθεση με τη μόνιμη μπάρα των μαζικών ενεργειών), αλλά ζει 11″.
  //   flutter test test/features/directory/screens/widgets/departments_tab_snackbar_test.dart --plain-name "11"
  testWidgets('η «Αναίρεση» της διαγραφής τμήματος μένει διαθέσιμη 11″', (
    tester,
  ) async {
    await _deleteAndWaitForSnackBar(tester);
    // Το χρονόμετρο ξεκινά όταν ολοκληρωθεί η είσοδος του μηνύματος.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    for (var second = 0; second < 9; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      find.widgetWithText(SnackBarAction, 'Αναίρεση'),
      findsOneWidget,
      reason: 'στα 9″ ο χρήστης προλαβαίνει ακόμη να αναιρέσει',
    );

    for (var second = 0; second < 3; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SnackBar), findsNothing);

    await flushCallLoggerSqfliteLockTimers(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
