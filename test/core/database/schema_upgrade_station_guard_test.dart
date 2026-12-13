// Απαγόρευση μόνιμης αναβάθμισης σχήματος όσο άλλος σταθμός κρατά τη βάση.
//
//   flutter test test/core/database/schema_upgrade_station_guard_test.dart

import 'dart:io';
import 'dart:typed_data';

import 'package:call_logger/core/database/database_file_classifier.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/database_init_result.dart';
import 'package:call_logger/core/database/database_init_runner.dart';
import 'package:call_logger/core/database/database_schema_migrations.dart';
import 'package:call_logger/core/database/database_state_notice.dart';
import 'package:call_logger/core/database/schema_upgrade_station_guard.dart';
import 'package:call_logger/core/models/operator_presence.dart';
import 'package:call_logger/core/utils/future_stamp_reference.dart';
import 'package:call_logger/core/services/session_liveness_mark.dart';
import 'package:call_logger/core/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/schema_version_test_stamps.dart';
import '../../test_setup.dart';

SessionLivenessMark _mark(String station, {required Duration ago}) {
  final now = DateTime(2026, 9, 25, 10, 0);
  return SessionLivenessMark(
    station: station,
    version: '4.1',
    startedAt: now.subtract(const Duration(hours: 1)),
    lastSeen: now.subtract(ago),
  );
}

Future<Uint8List> _bytes(String path) => File(path).readAsBytes();

Future<String> _createOldSchemaDb(Directory dir, String name) async {
  final dbPath = p.join(dir.path, name);
  await DatabaseHelper.instance.createNewDatabaseFile(dbPath);
  final db = await openDatabase(dbPath, singleInstance: false);
  await db.rawQuery('PRAGMA user_version = $kPreviousSchemaVersion');
  await db.close();
  return dbPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 9, 25, 10, 0);

  group('ποιοι σταθμοί μετρούν', () {
    test('φρέσκο ίχνος άλλου σταθμού μπλοκάρει', () {
      final holders = freshMarksFromOtherStations(
        marks: [_mark('POPINIO', ago: const Duration(seconds: 30))],
        now: now,
        myStation: 'PICINIO',
      );
      expect(holders, hasLength(1));
      expect(holders.single.station, 'POPINIO');
    });

    test('ο δικός μου σταθμός δεν μπλοκάρει τον εαυτό του', () {
      // Δύο αντίγραφα στον ίδιο υπολογιστή μοιράζονται ένα ίχνος: η
      // δοκιμαστική έκδοση δεν κλειδώνει την κανονική.
      final holders = freshMarksFromOtherStations(
        marks: [_mark('picinio', ago: const Duration(seconds: 10))],
        now: now,
        myStation: 'PICINIO',
      );
      expect(holders, isEmpty);
    });

    test('ίχνος που έπαψε να ανανεώνεται δεν μπλοκάρει', () {
      // Απότομο κλείσιμο: το φάντασμα σβήνει μόνο του, η πόρτα ξεκλειδώνει.
      final holders = freshMarksFromOtherStations(
        marks: [
          _mark('POPINIO', ago: OperatorPresence.onlineWindow),
          _mark('TEP-02', ago: const Duration(minutes: 30)),
        ],
        now: now,
        myStation: 'PICINIO',
      );
      expect(holders, isEmpty);
    });

    // Σταθμός με ρολόι δύο ώρες μπροστά καταρρέει. Το ίχνος του γράφει ώρα στο
    // μέλλον, που δεν αποδεικνύει ότι ζει: μετρά από τη στιγμή που το είδαμε
    // πρώτη φορά, και σβήνει σε 3 λεπτά όπως κάθε φάντασμα.
    test('ίχνος με ώρα στο μέλλον που δεν ανανεώνεται σβήνει σε 3 λεπτά', () {
      resetFutureStampReferenceForTests();
      final frozen = SessionLivenessMark(
        station: 'POPINIO',
        version: '4.1',
        startedAt: now,
        lastSeen: now.add(const Duration(hours: 2)),
      );
      List<SessionLivenessMark> holdersAt(DateTime at) =>
          freshMarksFromOtherStations(
            marks: [frozen],
            now: at,
            myStation: 'PICINIO',
          );

      expect(holdersAt(now), hasLength(1), reason: 'πρώτη ματιά: ίσως ζει');
      expect(
        holdersAt(now.add(const Duration(minutes: 4))),
        isEmpty,
        reason: 'δεν ανανεώθηκε επί 4 λεπτά: είναι φάντασμα',
      );
    });

    test('σταθμός με ρολόι μπροστά που ζει μένει συνδεδεμένος', () {
      resetFutureStampReferenceForTests();
      SessionLivenessMark beat(DateTime at) => SessionLivenessMark(
        station: 'POPINIO',
        version: '4.1',
        startedAt: now,
        lastSeen: at.add(const Duration(hours: 2)),
      );
      for (var minute = 0; minute <= 10; minute++) {
        final at = now.add(Duration(minutes: minute));
        expect(
          freshMarksFromOtherStations(
            marks: [beat(at)],
            now: at,
            myStation: 'PICINIO',
          ),
          hasLength(1),
          reason: 'λεπτό $minute',
        );
      }
    });

    test('άφιξη αιτήματος σε σταθμό με ρολόι μπροστά: το πολύ ένας παλμός', () {
      resetFutureStampReferenceForTests();
      final wait = shutdownRequestArrivalIn(
        SessionLivenessMark(
          station: 'POPINIO',
          version: '4.1',
          startedAt: now,
          lastSeen: now.add(const Duration(days: 365)),
          listensForShutdownRequests: true,
        ),
        now: now,
      );
      expect(wait, isNotNull);
      expect(wait! <= const Duration(minutes: 1), isTrue, reason: '$wait');
    });

    // Περιστατικό 09/12/2026: η 0.59 έμεινε στην οθόνη σφάλματος (η βάση ήταν
    // ήδη νεότερη από όσο διαβάζει) και κρατούσε έξω τη 0.74 που ξεκίνησε η
    // ίδια με το «Εκκίνηση της νεότερης εφαρμογής». Η αναβάθμιση δεν της
    // στερεί τίποτα: είναι ήδη έξω.
    test('εφαρμογή που ήδη δεν διαβάζει το αρχείο δεν μπλοκάρει', () {
      final lockedOut = SessionLivenessMark.decode(
        SessionLivenessMark(
          station: 'POPINIO',
          version: '1.2.0',
          startedAt: now,
          lastSeen: now,
          readsSchemaUpTo: 2,
        ).encode(),
      )!;
      final stillReads = SessionLivenessMark(
        station: 'TEP-02',
        version: '1.3.0',
        startedAt: now,
        lastSeen: now,
        readsSchemaUpTo: 3,
      );

      final holders = holdersStillReadingFile([
        lockedOut,
        stillReads,
      ], fileSchemaVersion: 3);

      expect(holders.map((h) => h.station), ['TEP-02']);
    });

    test('ίχνος παλιάς έκδοσης κρίνεται από τον αριθμό της έκδοσης', () {
      SessionLivenessMark legacy(String version) => SessionLivenessMark(
        station: 'PC-$version',
        version: version,
        startedAt: now,
        lastSeen: now,
      );

      final holders = holdersStillReadingFile([
        legacy('0.59.0'),
        legacy('0.74.0'),
        legacy('4.1'),
        legacy(''),
      ], fileSchemaVersion: 2);

      // Κάθε 0.x είναι από πριν την 1.0: δεν διαβάζει καμία βάση της νέας
      // αρίθμησης, άρα είναι ήδη έξω. Άγνωστη ή κενή έκδοση: η άγνοια
      // μετράει υπέρ του φρουρού.
      expect(holders.map((h) => h.version), ['4.1', '']);
    });

    test('το μήνυμα λέει ποιον σταθμό να κλείσει ο χρήστης', () {
      final text = describeStationsHoldingDatabase([
        _mark('POPINIO', ago: const Duration(minutes: 4)),
      ], now: now);
      expect(text, contains('POPINIO'));
      expect(text, contains('έκδοση 4.1'));
    });
  });

  group('ποιος πιθανότατα κρατά τη βάση', () {
    // Περιστατικό 26–27/10/2026: η εφαρμογή του PC922 έτρεχε όλη τη νύχτα με
    // νεκρή σύνδεση και κρατούσε τη βάση· οι συνάδελφοι έμεναν απέξω χωρίς να
    // ξέρουν ποιον να αναζητήσουν.
    SessionLivenessMark station(
      String name, {
      String? operator,
      DateTime? contact,
      bool dead = false,
    }) => _mark(name, ago: const Duration(seconds: 20)).seenAt(
      now.subtract(const Duration(seconds: 20)),
      operatorName: operator,
      lastDatabaseContact: contact,
      databaseConnectionDead: dead,
    );

    test('ύποπτος είναι όποιος δηλώνει ο ίδιος νεκρή σύνδεση', () {
      final stuck = station('PC922', dead: true);
      final waiting = station(
        'PC3569',
        contact: now.subtract(const Duration(hours: 2)),
      );

      expect(isSuspectedDatabaseHolder(stuck), isTrue);
      expect(
        isSuspectedDatabaseHolder(waiting),
        isFalse,
        reason:
            'Ο συνάδελφος που περιμένει πίσω από το κλείδωμα σωπαίνει κι '
            'εκείνος — η σιωπή μόνη της δεν κατηγορεί.',
      );
      expect(suspectsFirst([waiting, stuck]).first.station, 'PC922');
    });

    test('η γραμμή λέει ποιον να αναζητήσει και από πότε σωπαίνει', () {
      final text = describeStationsHoldingDatabase([
        station(
          'PC922',
          operator: 'Βλάσης',
          contact: DateTime(2026, 9, 25, 7, 2),
          dead: true,
        ),
      ], now: now);

      expect(text, contains('PC922 (Βλάσης)'));
      expect(text, contains('χωρίς επαφή με τη βάση από 25/09/2026 07:02'));
    });

    test('πρόσφατη ή άγνωστη επαφή δεν αναφέρεται', () {
      expect(
        databaseSilentSince(
          station('PC1', contact: now.subtract(const Duration(minutes: 1))),
          now: now,
        ),
        isNull,
      );
      expect(databaseSilentSince(station('PC2'), now: now), isNull);
    });
  });

  group('η αναβάθμιση της καθημερινής βάσης', () {
    late Directory tempDir;

    setUpAll(() {
      initSqfliteFfiForTests();
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await DatabaseHelper.instance.closeConnection();
      DatabaseHelper.releaseTestDatabaseBinding();
      tempDir = await Directory.systemTemp.createTemp('schema_station_guard_');
    });

    tearDown(() async {
      DatabaseHelper.instance.otherStationsProbeForTest = null;
      await DatabaseHelper.instance.closeConnection();
      DatabaseHelper.releaseTestDatabaseBinding();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<void> configure(String dbPath) async {
      final settings = SettingsService();
      await settings.setDatabasePath(dbPath);
      await settings.catalogs.setDatabaseOpenTimeoutSeconds(2);
      await settings.catalogs.setDatabaseOpenMaxAttempts(1);
    }

    test('άλλος σταθμός μέσα → η καθημερινή βάση ΔΕΝ αναβαθμίζεται', () async {
      final dbPath = await _createOldSchemaDb(tempDir, 'daily.db');
      // Η δικλείδα της καθημερινής βάσης: ίδια διαδρομή με την τελευταία που
      // άνοιξε ο σταθμός. Μέχρι τώρα περνούσε σιωπηλά.
      await SettingsService().setLastOpenedDatabasePath(dbPath);
      DatabaseHelper.instance.otherStationsProbeForTest = () async => [
        _mark('POPINIO', ago: const Duration(seconds: 20)),
      ];
      await configure(dbPath);

      final before = await _bytes(dbPath);
      final runner = await runDatabaseInitChecks(closeConnectionFirst: true);
      final after = await _bytes(dbPath);

      expect(runner.result.isSuccess, isFalse);
      expect(
        runner.result.recoveryKind,
        DatabaseInitRecoveryKind.schemaUpgradeBlockedByOtherStations,
      );
      expect(after, orderedEquals(before), reason: 'το αρχείο μένει άθικτο');
      expect(runner.result.details, contains('POPINIO'));
    });

    test('η αποθηκευμένη συγκατάθεση ΔΕΝ παρακάμπτει το μπλόκο', () async {
      final dbPath = await _createOldSchemaDb(tempDir, 'consented.db');
      await SettingsService().setLastOpenedDatabasePath(
        p.join(tempDir.path, 'other.db'),
      );
      final profile = await profileDatabaseFile(dbPath);
      await SettingsService().setSchemaUpgradeConsentIdentity(
        databaseContentIdentity(
          dbPath: dbPath,
          latestCallDate: profile.latestCallDate,
          callCount: profile.callCount,
          fileModifiedMs: File(dbPath)
              .lastModifiedSync()
              .millisecondsSinceEpoch,
        ),
      );
      DatabaseHelper.instance.otherStationsProbeForTest = () async => [
        _mark('POPINIO', ago: const Duration(seconds: 20)),
      ];
      await configure(dbPath);

      final runner = await runDatabaseInitChecks(closeConnectionFirst: true);

      expect(runner.result.isSuccess, isFalse);
      expect(
        runner.result.recoveryKind,
        DatabaseInitRecoveryKind.schemaUpgradeBlockedByOtherStations,
      );
    });

    test('μέσα μόνο εφαρμογή που ήδη δεν διαβάζει το αρχείο → η αναβάθμιση '
        'προχωρά', () async {
      final dbPath = await _createOldSchemaDb(tempDir, 'locked_out.db');
      await SettingsService().setLastOpenedDatabasePath(dbPath);
      DatabaseHelper.instance.otherStationsProbeForTest = () async => [
        SessionLivenessMark(
          station: 'PICINIO',
          version: '0.80.0',
          startedAt: now,
          lastSeen: now,
          readsSchemaUpTo: 29,
        ),
      ];
      await configure(dbPath);

      final runner = await runDatabaseInitChecks(closeConnectionFirst: true);

      expect(runner.result.isSuccess, isTrue, reason: runner.result.message);
    });

    test('κανείς άλλος μέσα → η αναβάθμιση προχωρά όπως πριν', () async {
      final dbPath = await _createOldSchemaDb(tempDir, 'alone.db');
      await SettingsService().setLastOpenedDatabasePath(dbPath);
      DatabaseHelper.instance.otherStationsProbeForTest = () async => const [];
      await configure(dbPath);

      final runner = await runDatabaseInitChecks(closeConnectionFirst: true);

      expect(runner.result.isSuccess, isTrue);
      final rows =
          await openDatabase(
            dbPath,
            readOnly: true,
            singleInstance: false,
          ).then((db) async {
            final r = await db.rawQuery('PRAGMA user_version');
            await db.close();
            return r;
          });
      expect(rows.first['user_version'], kDatabaseSchemaVersion);
    });
  }, skip: kSkipUntilPreviousSchemaVersionExists);
}
