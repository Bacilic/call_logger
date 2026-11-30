// Μια αλλαγή θέσης τμήματος στον χάρτη κτιρίου φτάνει και στην οθόνη Κλήσεων.
//
// Η φόρμα κλήσης αποφασίζει αν θα δείξει τον μικρό χάρτη για ένα εσωτερικό
// ρωτώντας τον κατάλογο αναζήτησης: «είναι το τμήμα αυτού του τηλεφώνου στον
// χάρτη;». Αν ο κατάλογος δεν ξαναφορτωθεί μετά την αλλαγή, απαντά με την
// εικόνα της στιγμής που φορτώθηκε.
//
//   flutter test test/features/directory/building_map/building_map_calls_gate_refresh_test.dart

import 'dart:io';

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/department_repository.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/core/utils/search_text_normalizer.dart';
import 'package:call_logger/features/calls/layout/calls_map_gate.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/directory/building_map/controllers/building_map_controller.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_setup.dart';

void main() {
  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('building_map_gate_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/gate.db');
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
  });

  tearDownAll(() async {
    await releaseCallLoggerTestDatabase();
  });

  testWidgets(
    'αφαίρεση τμήματος από τον χάρτη: η φόρμα κλήσης παύει αμέσως να το '
    'θεωρεί χαρτογραφημένο',
    (tester) async {
      late int deptId;
      late Map<String, dynamic> row;
      await tester.runAsync(() async {
        final db = await DatabaseHelper.instance.database;
        await db.delete('department_phones');
        await db.delete('phones');
        await db.delete('departments');
        deptId = await db.insert('departments', {
          'name': 'Ακτινολογικό',
          'name_key': SearchTextNormalizer.normalizeForSearch('Ακτινολογικό'),
          'color': '#1976D2',
          'map_floor': '1',
          'map_x': 10.0,
          'map_y': 20.0,
          'map_width': 30.0,
          'map_height': 40.0,
          'is_deleted': 0,
        });
        final phoneId = await db.insert('phones', {
          'number': '2610',
          'department_id': deptId,
          'is_deleted': 0,
        });
        await db.insert('department_phones', {
          'department_id': deptId,
          'phone_id': phoneId,
        });
        row = (await DepartmentRepository(db).getDepartmentRowById(deptId))!;
      });

      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);
      await tester.runAsync(() => container.read(lookupServiceProvider.future));
      expect(
        CallsMapGate.phoneResolvesToMappedDepartment(
          LookupService.instance,
          '2610',
        ),
        isTrue,
        reason: 'αφετηρία: το 2610 ανήκει σε χαρτογραφημένο τμήμα',
      );

      late BuildContext ctx;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      final controller = container.read(buildingMapControllerProvider);
      late Future<void> removal;
      await tester.runAsync(() async {
        removal = controller.removeDepartmentFromFloorAfterConfirm(
          context: ctx,
          dept: DepartmentModel.fromMap(row),
          sheetStr: '1',
        );
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('Αφαίρεση'));
      await tester.pump();
      await tester.runAsync(() => removal);
      await tester.pumpAndSettle();

      expect(
        CallsMapGate.phoneResolvesToMappedDepartment(
          LookupService.instance,
          '2610',
        ),
        isFalse,
        reason:
            'το τμήμα βγήκε από τον χάρτη· η φόρμα κλήσης δεν πρέπει να '
            'περιμένει άλλη ανανέωση για να το μάθει',
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
