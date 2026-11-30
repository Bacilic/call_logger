// Εγγραφές της καρτέλας Εξοπλισμού σε πραγματική βάση: διαγραφή χωρίς
// deadlock, αναίρεση που φέρνει πίσω τους κατόχους, νέο μηχάνημα με κάτοχο
// σε μία συναλλαγή.
//
//   flutter test test/features/directory/providers/equipment_directory_provider_delete_test.dart

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/features/calls/models/equipment_model.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/directory/providers/equipment_directory_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_setup.dart';

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  group('EquipmentDirectoryNotifier.deleteSelected — χωρίς deadlock', () {
    setUp(() async {
      await bindCallLoggerIsolatedTestDatabase();
    });

    test(
      'deleteSelected ολοκληρώνεται εντός ορίου και θέτει is_deleted = 1',
      () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        await container.read(lookupServiceProvider.future);

        final db = await DatabaseHelper.instance.database;
        final eqId = await db.insert('equipment', {
          'code_equipment': 'PC-DELETE-DEADLOCK',
          'is_deleted': 0,
        });

        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        notifier.toggleSelection(eqId);

        expect(
          container.read(equipmentDirectoryProvider).selectedIds,
          contains(eqId),
        );

        await notifier.deleteSelected().timeout(const Duration(seconds: 10));

        final rows = await db.query(
          'equipment',
          where: 'id = ?',
          whereArgs: [eqId],
          limit: 1,
        );
        expect(rows, hasLength(1));
        expect(rows.single['is_deleted'], 1);
      },
    );

    test(
      'με onlyIds διαγράφονται μόνο αυτά — τα υπόλοιπα μένουν επιλεγμένα',
      () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        await container.read(lookupServiceProvider.future);

        final db = await DatabaseHelper.instance.database;
        final deletedId = await db.insert('equipment', {
          'code_equipment': 'PC-GOES',
          'is_deleted': 0,
        });
        final keptId = await db.insert('equipment', {
          'code_equipment': 'PC-STAYS',
          'is_deleted': 0,
        });

        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        notifier.toggleSelection(deletedId);
        notifier.toggleSelection(keptId);

        await notifier
            .deleteSelected(onlyIds: {deletedId})
            .timeout(const Duration(seconds: 10));

        final rows = await db.query(
          'equipment',
          columns: ['id', 'is_deleted'],
          where: 'id IN (?, ?)',
          whereArgs: [deletedId, keptId],
        );
        final deletedById = {
          for (final r in rows) r['id'] as int: r['is_deleted'],
        };
        expect(deletedById[deletedId], 1);
        expect(deletedById[keptId], 0);

        // Το ✕ της προεπισκόπησης σημαίνει «αυτόν αργότερα», όχι «αυτόν ποτέ».
        expect(container.read(equipmentDirectoryProvider).selectedIds, {
          keptId,
        });
      },
    );
  });

  group('EquipmentDirectoryNotifier.undoLastDelete — ο Κατάλογος ξανά όπως ήταν', () {
    setUp(() async {
      await bindCallLoggerIsolatedTestDatabase();
    });

    Future<List<int>> ownersOf(int equipmentId) async {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query(
        'user_equipment',
        columns: ['user_id'],
        where: 'equipment_id = ?',
        whereArgs: [equipmentId],
      );
      return [for (final r in rows) r['user_id'] as int]..sort();
    }

    // Σενάριο του roadmap: ο σταθμός PR-1 ανήκει μόνο στον υπάλληλο Α·
    // διαγραφή από την καρτέλα Εξοπλισμού → «Αναίρεση».
    test(
      'μηχάνημα με έναν κάτοχο: η αναίρεση φέρνει πίσω και τον κάτοχο',
      () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);

        final db = await DatabaseHelper.instance.database;
        final ownerId = await db.insert('users', {
          'first_name': 'Άννα',
          'last_name': 'Κατόχου',
          'is_deleted': 0,
        });
        final eqId = await db.insert('equipment', {
          'code_equipment': 'PR-1',
          'is_deleted': 0,
        });
        await db.insert('user_equipment', {
          'user_id': ownerId,
          'equipment_id': eqId,
        });
        await container.read(lookupServiceProvider.future);

        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        notifier.toggleSelection(eqId);
        await notifier.deleteSelected().timeout(const Duration(seconds: 10));
        expect(
          await ownersOf(eqId),
          isEmpty,
          reason: 'η διαγραφή σβήνει τη σύνδεση',
        );

        await notifier.undoLastDelete().timeout(const Duration(seconds: 10));

        final row = (await db.query(
          'equipment',
          columns: ['is_deleted'],
          where: 'id = ?',
          whereArgs: [eqId],
        )).single;
        expect(row['is_deleted'], 0);
        expect(await ownersOf(eqId), [
          ownerId,
        ], reason: 'ο σταθμός επιστρέφει στον κάτοχό του, όχι «κανενός»');
      },
    );

    // Ο πρώτος σύνδεσμος δείχνει σε υπάλληλο που έχει διαγραφεί: η γραμμή
    // του πίνακα φαίνεται «χωρίς κάτοχο», οπότε η διαγραφή σβήνει ολόκληρο
    // το μηχάνημα μαζί με ΟΛΟΥΣ τους συνδέσμους. Η αναίρεση τους φέρνει όλους.
    test('σύνδεσμος σε διαγραμμένο υπάλληλο: η αναίρεση φέρνει όλους τους κατόχους', () async {
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      final db = await DatabaseHelper.instance.database;
      final goneId = await db.insert('users', {
        'first_name': 'Παλιός',
        'last_name': 'Διαγραμμένος',
        'is_deleted': 1,
      });
      final liveId = await db.insert('users', {
        'first_name': 'Ζωντανή',
        'last_name': 'Κάτοχος',
        'is_deleted': 0,
      });
      final eqId = await db.insert('equipment', {
        'code_equipment': 'PR-STALE',
        'is_deleted': 0,
      });
      for (final userId in [goneId, liveId]) {
        await db.insert('user_equipment', {
          'user_id': userId,
          'equipment_id': eqId,
        });
      }
      await container.read(lookupServiceProvider.future);

      final notifier = container.read(equipmentDirectoryProvider.notifier);
      await notifier.load();
      notifier.toggleSelection(eqId);
      await notifier.deleteSelected().timeout(const Duration(seconds: 10));
      expect(await ownersOf(eqId), isEmpty);

      await notifier.undoLastDelete().timeout(const Duration(seconds: 10));

      expect(await ownersOf(eqId), [goneId, liveId]..sort());
    });

    // Ο διαγραμμένος υπάλληλος δεν είναι κάτοχος: η γραμμή δείχνει τον
    // ενεργό, και η διαγραφή αποσυνδέει μόνο εκείνον — ο δεύτερος ενεργός
    // κάτοχος κρατά το μηχάνημά του.
    test('σύνδεσμος σε διαγραμμένο: η γραμμή δείχνει τον ενεργό κάτοχο και η διαγραφή μετρά μόνο ενεργούς', () async {
      final container = ProviderContainer(
        overrides: callLoggerTestProviderOverrides(),
      );
      addTearDown(container.dispose);

      final db = await DatabaseHelper.instance.database;
      final goneId = await db.insert('users', {
        'first_name': 'Παλιός',
        'last_name': 'Διαγραμμένος',
        'is_deleted': 1,
      });
      final liveId = await db.insert('users', {
        'first_name': 'Ζωντανή',
        'last_name': 'Κάτοχος',
        'is_deleted': 0,
      });
      final otherId = await db.insert('users', {
        'first_name': 'Δεύτερη',
        'last_name': 'Κάτοχος',
        'is_deleted': 0,
      });
      final eqId = await db.insert('equipment', {
        'code_equipment': 'PR-STALE2',
        'is_deleted': 0,
      });
      for (final userId in [goneId, liveId, otherId]) {
        await db.insert('user_equipment', {
          'user_id': userId,
          'equipment_id': eqId,
        });
      }
      await container.read(lookupServiceProvider.future);

      final notifier = container.read(equipmentDirectoryProvider.notifier);
      await notifier.load();
      final row = container
          .read(equipmentDirectoryProvider)
          .allItems
          .singleWhere((r) => r.$1.id == eqId);
      expect(row.$2?.id, liveId, reason: 'η γραμμή δείχνει τον ενεργό κάτοχο');

      notifier.toggleSelection(eqId);
      await notifier.deleteSelected().timeout(const Duration(seconds: 10));

      final eqRow = (await db.query(
        'equipment',
        columns: ['is_deleted'],
        where: 'id = ?',
        whereArgs: [eqId],
      )).single;
      expect(eqRow['is_deleted'], 0, reason: 'το μηχάνημα δεν σβήστηκε');
      expect(await ownersOf(eqId), contains(otherId));
      expect(await ownersOf(eqId), isNot(contains(liveId)));
    });
  });

  group(
    'EquipmentDirectoryNotifier.addEquipment — μηχάνημα και κάτοχος μαζί',
    () {
      setUp(() async {
        await bindCallLoggerIsolatedTestDatabase();
      });

      // Αν ο κάτοχος δεν γράφεται, δεν μένει πίσω μηχάνημα «κανενός»: όλα μαζί
      // ή τίποτα.
      test('αποτυχία στον κάτοχο: δεν γράφεται ούτε το μηχάνημα', () async {
        final container = ProviderContainer(
          overrides: callLoggerTestProviderOverrides(),
        );
        addTearDown(container.dispose);
        await container.read(lookupServiceProvider.future);

        final notifier = container.read(equipmentDirectoryProvider.notifier);
        await notifier.load();
        const missingUserId = 987654;
        await expectLater(
          notifier.addEquipment(
            EquipmentModel(code: 'PC-ATOMIC'),
            ownerUserId: missingUserId,
          ),
          throwsA(anything),
        );

        final db = await DatabaseHelper.instance.database;
        final rows = await db.query(
          'equipment',
          where: 'code_equipment = ?',
          whereArgs: ['PC-ATOMIC'],
        );
        expect(rows, isEmpty);
      });
    },
  );
}
