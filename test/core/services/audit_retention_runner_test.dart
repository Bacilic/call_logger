// Η αυτόματη εκκαθάριση Ιστορικού με λάθος ρολόι: δεν σβήνει μονομιάς τα
// περισσότερα. Η χειροκίνητη δείχνει τον αριθμό και ρωτά, οπότε μένει ως έχει.
//
//   flutter test test/core/services/audit_retention_runner_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:call_logger/core/config/audit_retention_config.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/services/audit_retention_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  late Database db;
  final realNow = DateTime(2026, 11, 5, 12);
  const config = AuditRetentionConfig(
    purgeOnAppStart: true,
    volatileMaxAgeDays: 90,
    minimumRowsFloor: 2,
    exportBeforePurge: false,
  );

  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('audit_retention_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/audit_retention.db');
    db = await DatabaseHelper.instance.database;
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
    await db.delete('audit_log');
  });

  Future<void> insertCalls(int count, {required int daysAgo}) async {
    for (var i = 0; i < count; i++) {
      await db.insert('audit_log', {
        'action': 'ΔΗΜΙΟΥΡΓΙΑ ΚΛΗΣΗΣ',
        'entity_type': 'call',
        'timestamp': realNow
            .subtract(Duration(days: daysAgo))
            .toIso8601String(),
      });
    }
  }

  const traceAction = 'ΕΚΚΑΘΑΡΙΣΗ ΠΑΛΑΙΩΝ ΕΓΓΡΑΦΩΝ AUDIT';

  /// Οι γραμμές του Ιστορικού, χωρίς το ίχνος που αφήνει η ίδια η εκκαθάριση.
  Future<int> rows() async => (await db.query(
    'audit_log',
    where: 'action != ?',
    whereArgs: [traceAction],
  )).length;

  Future<List<Map<String, Object?>>> traces() =>
      db.query('audit_log', where: 'action = ?', whereArgs: [traceAction]);

  test('ρολόι ένα χρόνο μπροστά: η αυτόματη εκκαθάριση δεν σβήνει τίποτα, και '
      'το λέει', () async {
    await insertCalls(20, daysAgo: 1);

    await expectLater(
      AuditRetentionRunner.applyWithConfig(
        config,
        now: realNow.add(const Duration(days: 365)),
      ),
      throwsA(
        isA<AuditRetentionHeldBack>().having(
          (e) => e.toString(),
          'μήνυμα',
          contains('20 από τις 20'),
        ),
      ),
    );

    expect(await rows(), 20);
  });

  test('το πάτωμα δεν κρύβει τον φρουρό: μετρά ό,τι πιάνουν τα όρια', () async {
    await insertCalls(10, daysAgo: 1);

    await expectLater(
      AuditRetentionRunner.applyWithConfig(
        const AuditRetentionConfig(
          volatileMaxAgeDays: 90,
          minimumRowsFloor: 8,
          exportBeforePurge: false,
        ),
        now: realNow.add(const Duration(days: 365)),
      ),
      throwsA(isA<AuditRetentionHeldBack>()),
    );

    expect(await rows(), 10);
  });

  test('κανονική μέρα: σβήνει τις λίγες παλιές γραμμές', () async {
    await insertCalls(4, daysAgo: 100);
    await insertCalls(16, daysAgo: 1);

    final outcome = await AuditRetentionRunner.applyWithConfig(
      config,
      now: realNow,
    );

    expect(outcome.deleted, 4);
    expect(await rows(), 16);
  });

  test('η χειροκίνητη εκκαθάριση εκτελεί το σχέδιο που εγκρίθηκε, όσο μεγάλο '
      'κι αν είναι', () async {
    await insertCalls(20, daysAgo: 100);
    await insertCalls(2, daysAgo: 1);

    final plan = await AuditRetentionRunner.buildPlan(config, now: realNow);
    final outcome = await AuditRetentionRunner.executePlan(plan, config);

    expect(outcome.deleted, 20);
    expect(await rows(), 2);
  });

  group('ίχνος στο Ιστορικό', () {
    test('η αυτόματη εκκαθάριση αφήνει μία εγγραφή με πλήθος και '
        'ημερομηνία-όριο', () async {
      await insertCalls(4, daysAgo: 100);
      await insertCalls(16, daysAgo: 1);

      await AuditRetentionRunner.applyWithConfig(config, now: realNow);

      final found = await traces();
      expect(found, hasLength(1));
      final values = jsonDecode(
        found.single['new_values_json']! as String,
      ) as Map<String, dynamic>;
      expect(values['removed'], 4);
      expect(
        values['cutoff'],
        realNow.subtract(const Duration(days: 90)).toIso8601String(),
      );
    });

    test('μόνο συμπίεση, καμία διαγραφή: κανένα ίχνος', () async {
      await insertCalls(5, daysAgo: 100);

      await AuditRetentionRunner.applyWithConfig(
        const AuditRetentionConfig(
          compactSearchTextAfterDays: 30,
          exportBeforePurge: false,
        ),
        now: realNow,
      );

      expect(await traces(), isEmpty);
    });
  });

  test('όριο πλήθους με μόνιμες εγγραφές: σβήνει ακριβώς όσες έδειξε το '
      'σχέδιο', () async {
    for (var i = 0; i < 3; i++) {
      await db.insert('audit_log', {
        'action': 'ΔΗΜΙΟΥΡΓΙΑ ΤΜΗΜΑΤΟΣ',
        'entity_type': 'department',
        'timestamp': realNow
            .subtract(const Duration(days: 1))
            .toIso8601String(),
      });
    }
    await insertCalls(10, daysAgo: 1);
    const capConfig = AuditRetentionConfig(
      maxRows: 4,
      minimumRowsFloor: 2,
      exportBeforePurge: false,
    );

    final plan = await AuditRetentionRunner.buildPlan(capConfig, now: realNow);
    expect(plan.trimRows, 6, reason: '10 αναλώσιμες, όριο 4');
    final outcome = await AuditRetentionRunner.executePlan(plan, capConfig);

    expect(outcome.deleted, 6);
    expect(
      (await db.query(
        'audit_log',
        where: 'entity_type = ?',
        whereArgs: ['call'],
      )).length,
      4,
      reason: 'Ως τώρα έμεναν 7: οι μόνιμες μετρούσαν δύο φορές.',
    );
  });

  group('το πάτωμα γραμμών μένει πάντα', () {
    // 10 γραμμές 200 ημερών και 10 γραμμές 100 ημερών· όλες πέρα από το
    // όριο των 90. Το πάτωμα κρατά 10.
    const floorConfig = AuditRetentionConfig(
      volatileMaxAgeDays: 90,
      minimumRowsFloor: 10,
      exportBeforePurge: true,
    );

    test(
      'σβήνονται ακριβώς όσες έδειξε το σχέδιο, οι πιο παλιές πρώτες',
      () async {
        await insertCalls(10, daysAgo: 200);
        await insertCalls(10, daysAgo: 100);
        final dir = await Directory.systemTemp.createTemp('audit_floor_');

        final plan = await AuditRetentionRunner.buildPlan(
          floorConfig,
          now: realNow,
        );
        expect(plan.totalRowsToDelete, 10);
        final outcome = await AuditRetentionRunner.executePlan(
          plan,
          floorConfig,
          exportDirectory: dir.path,
        );

        expect(outcome.deleted, 10);
        expect(await rows(), 10);
        final left = await db.query(
          'audit_log',
          columns: ['timestamp'],
          where: 'action != ?',
          whereArgs: [traceAction],
        );
        expect(left.map((r) => r['timestamp']).toSet(), {
          realNow.subtract(const Duration(days: 100)).toIso8601String(),
        }, reason: 'έμειναν οι νεότερες');
      },
    );

    test('η εξαγωγή γράφει μόνο όσες σβήνονται', () async {
      await insertCalls(10, daysAgo: 200);
      await insertCalls(10, daysAgo: 100);
      final dir = await Directory.systemTemp.createTemp('audit_floor_');

      final plan = await AuditRetentionRunner.buildPlan(
        floorConfig,
        now: realNow,
      );
      final outcome = await AuditRetentionRunner.executePlan(
        plan,
        floorConfig,
        exportDirectory: dir.path,
      );

      final exported =
          jsonDecode(await File(outcome.exportPath!).readAsString()) as List;
      expect(exported, hasLength(10));
    });
  });
}
