// Η ΖΩΝΤΑΝΗ σύνδεση πέθανε — ο φύλακας οφείλει να το δει.
//
// Το σενάριο του πεδίου (23/09, δίκτυο δοκιμών): στιγμιαία διακοπή, και από
// εκεί και πέρα κάθε εγγραφή της ανοιχτής σύνδεσης αποτυγχάνει με «disk I/O
// error (code 1802)» — για πάνω από είκοσι λεπτά. Το αρχείο όμως απαντούσε
// κανονικά και μια ΚΑΙΝΟΥΡΓΙΑ σύνδεση δούλευε αμέσως, οπότε ο φύλακας, που
// ρωτούσε ακριβώς αυτά τα δύο, έλεγε «όλα καλά».
//
//   flutter test test/core/database/live_connection_death_test.dart

import 'dart:async';
import 'dart:io';

import 'package:call_logger/core/database/database_reachability.dart';
import 'package:call_logger/core/database/database_reconnect.dart';
import 'package:call_logger/core/database/database_switch_success_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

/// Η νεκρή σύνδεση του πεδίου, που δεν κλείνει ποτέ.
class _NeverCloses extends Fake implements Database {
  @override
  Future<void> close() => Completer<void>().future;
}

/// Σύνδεση που απαντά ό,τι της πει το τεστ.
class _FakeConnection implements DatabaseExecutor {
  _FakeConnection(this._answer);

  final Future<List<Map<String, Object?>>> Function() _answer;
  int queries = 0;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    queries++;
    return _answer();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Τι σημαίνει ένα σφάλμα της ζωντανής σύνδεσης', () {
    test('σφάλμα εισόδου/εξόδου σημαίνει νεκρή σύνδεση', () {
      // Το ακριβές μήνυμα του πεδίου.
      expect(
        classifyLiveConnectionError(
          Exception('DatabaseException(disk I/O error (code 1802))'),
        ),
        DatabaseProbeSample.staleConnection,
      );
    });

    test('κλειδωμένη βάση ΔΕΝ είναι νεκρή σύνδεση', () {
      // Το κλείδωμα λύνεται μόνο του· η νεκρή σύνδεση όχι. Αν τα δύο
      // μπερδεύονταν, κάθε αντίγραφο ασφαλείας συναδέλφου θα έδειχνε «χάθηκε
      // η βάση» αντί για «απασχολημένη».
      expect(
        classifyLiveConnectionError(
          Exception('DatabaseException(database is locked)'),
        ),
        DatabaseProbeSample.locked,
      );
      expect(
        classifyLiveConnectionError(Exception('SQLITE_BUSY')),
        DatabaseProbeSample.locked,
      );
    });

    test('κλειστή σύνδεση σημαίνει νεκρή σύνδεση', () {
      expect(
        classifyLiveConnectionError(Exception('error database_closed')),
        DatabaseProbeSample.staleConnection,
      );
    });
  });

  group('Το ερώτημα στη ζωντανή σύνδεση', () {
    test('χωρίς ανοιχτή σύνδεση δεν λέει τίποτα', () async {
      // Η άγνοια δεν ανάβει λωρίδα: πριν ανοίξει η βάση δεν υπάρχει σύνδεση
      // να κριθεί, και οι υπόλοιποι έλεγχοι του φύλακα αναλαμβάνουν.
      expect(await probeLiveConnection(null), isNull);
    });

    test('σύνδεση που απαντά είναι εντάξει', () async {
      final db = _FakeConnection(
        () async => [
          {'data_version': 7},
        ],
      );

      expect(await probeLiveConnection(db), DatabaseProbeSample.ok);
      expect(db.queries, 1);
    });

    test('σύνδεση που πετά σφάλμα I/O κρίνεται άφταστη', () async {
      final db = _FakeConnection(
        () async => throw Exception('disk I/O error (code 1802)'),
      );

      expect(
        await probeLiveConnection(db),
        DatabaseProbeSample.staleConnection,
      );
    });

    test('σύνδεση που δεν απαντά ποτέ κρίνεται άφταστη', () async {
      // Ακριβώς το «η βάση δεν απάντησε σε 18 δευτερόλεπτα» του PICINIO.
      final db = _FakeConnection(
        () => Completer<List<Map<String, Object?>>>().future,
      );

      expect(
        await probeLiveConnection(
          db,
          timeout: const Duration(milliseconds: 50),
        ),
        DatabaseProbeSample.staleConnection,
      );
    });
  });

  group('Από το σφάλμα ως τη λωρίδα', () {
    test('δύο συνεχόμενες αποτυχίες της ζωντανής σύνδεσης ανάβουν λωρίδα', () {
      final tracker = DatabaseReachabilityTracker();

      tracker.recordSample(DatabaseProbeSample.staleConnection);
      expect(
        tracker.recordSample(DatabaseProbeSample.staleConnection),
        DatabaseReachability.staleConnection,
        reason:
            'επί είκοσι λεπτά ο χειριστής δεν έμαθε ποτέ ότι τίποτα δεν '
            'γράφεται',
      );
    });

    test('μία μόνο αποτυχία ΔΕΝ ανάβει λωρίδα', () {
      // Μια στιγμιαία αναλαμπή δεν διακόπτει τον άνθρωπο που γράφει κλήση.
      expect(
        DatabaseReachabilityTracker().recordSample(
          DatabaseProbeSample.staleConnection,
        ),
        DatabaseReachability.ok,
      );
    });

    test('η νεκρή σύνδεση ΔΕΝ εμφανίζεται ως χαμένος φάκελος', () {
      // Οι δύο καταστάσεις λένε άλλο πράγμα στον άνθρωπο: στη μία η αναμονή
      // έχει νόημα, στην άλλη μόνο το νέο άνοιγμα.
      final tracker = DatabaseReachabilityTracker()
        ..recordSample(DatabaseProbeSample.staleConnection)
        ..recordSample(DatabaseProbeSample.staleConnection);

      expect(tracker.state, isNot(DatabaseReachability.lost));
      expect(tracker.state, isNot(DatabaseReachability.busy));
    });

    test('ο χαμένος φάκελος υπερισχύει της νεκρής σύνδεσης', () {
      final tracker = DatabaseReachabilityTracker()
        ..recordSample(DatabaseProbeSample.staleConnection)
        ..recordSample(DatabaseProbeSample.staleConnection)
        ..recordSample(DatabaseProbeSample.unreachable);

      expect(
        tracker.recordSample(DatabaseProbeSample.unreachable),
        DatabaseReachability.lost,
      );
    });

    test('μία επιτυχία σβήνει αμέσως τη λωρίδα', () {
      final tracker = DatabaseReachabilityTracker()
        ..recordSample(DatabaseProbeSample.staleConnection)
        ..recordSample(DatabaseProbeSample.staleConnection);

      expect(
        tracker.recordSample(DatabaseProbeSample.ok),
        DatabaseReachability.ok,
      );
    });
  });

  group('Η διέξοδος του ανθρώπου', () {
    setUp(DatabaseReachabilitySignal.resetForTest);
    tearDown(DatabaseReachabilitySignal.resetForTest);

    test('η νεκρή σύνδεση σταματά τις άσκοπες επαναλήψεις', () {
      // Καμία επανάληψη δεν πρόκειται να πετύχει πάνω σε νεκρή σύνδεση· η
      // μόνη τους συνεισφορά θα ήταν να κρύβουν το σφάλμα πίσω από κύκλο
      // φόρτωσης, τη στιγμή που ο άνθρωπος πρέπει να δει τη λωρίδα.
      DatabaseReachabilitySignal.publish(DatabaseReachability.staleConnection);

      expect(DatabaseReachabilitySignal.isLost, isTrue);
      expect(databaseAwareRetry(1, Exception('boom')), isNull);
    });

    test('η λωρίδα της νεκρής σύνδεσης είναι ΔΙΚΗ της, όχι η κόκκινη', () {
      expect(
        topDatabaseBanner(
          showStateNotice: false,
          hasSwitchSuccess: false,
          isStaleConnection: true,
        ),
        TopDatabaseBanner.staleConnection,
      );
    });
  });

  group('Η σειρά των ελέγχων — δοκιμή πεδίου 24/09', () {
    test('επίμονη σιωπή της δικής μας σύνδεσης = ΝΕΚΡΗ ΣΥΝΔΕΣΗ', () {
      // Αυτό ακριβώς μετρήθηκε στο πεδίο: το αρχείο απαντούσε, το δίκτυο
      // είχε επανέλθει, και μόνο η δική μας σύνδεση σώπαινε.
      final tracker = DatabaseReachabilityTracker()
        ..recordSample(DatabaseProbeSample.staleConnection);

      expect(
        tracker.recordSample(DatabaseProbeSample.staleConnection),
        DatabaseReachability.staleConnection,
        reason:
            'η κίτρινη «απασχολημένη» έκρυβε την αλήθεια και ο χειριστής '
            'περίμενε επιστροφή που δεν ερχόταν ποτέ',
      );
    });

    test('το κατώφλι σιωπής αφήνει περιθώριο στο κλείδωμα συναδέλφου', () {
      // Τρία δείγματα με ρυθμό πέντε δευτερολέπτων ≈ 15''. Ένα αντίγραφο
      // ασφαλείας συναδέλφου (μετρημένο: 12'') προλαβαίνει να τελειώσει πριν
      // χαρακτηριστεί νεκρή η σύνδεση.
      expect(
        DatabaseReachabilityNotifier.silentBeatsBeforeStale,
        greaterThanOrEqualTo(3),
      );
    });

    test('κλειδωμένη από άλλον σταθμό παραμένει «απασχολημένη»', () {
      // Όσο η σιωπή είναι νεαρή, το κλείδωμα εξηγεί την καθυστέρηση και έχει
      // τη δική του, ηπιότερη λωρίδα.
      final tracker = DatabaseReachabilityTracker()
        ..recordSample(DatabaseProbeSample.locked);

      expect(
        tracker.recordSample(DatabaseProbeSample.locked),
        DatabaseReachability.busy,
      );
    });
  });

  // Σενάριο 04/12 (σπίτι): άλλη διεργασία κρατά τη βάση 90''. Η σιωπή επιμένει,
  // ανάβει η πορτοκαλί «επανεκκινήστε» — και όταν φύγει το κλείδωμα η εφαρμογή
  // γράφει κανονικά, αλλά η λωρίδα έμενε για πάντα (απόφαση 12/12/2026: ο
  // φύλακας ξαναρωτά τη σύνδεση κάθε λίγο).
  group('Η πορτοκαλί λωρίδα λέει την αλήθεια', () {
    late Directory dir;
    late String path;
    late ProviderContainer container;
    late DatabaseReachabilityNotifier guard;
    late DateTime clock;
    var answers = false;
    late _FakeConnection connection;

    setUpAll(initSqfliteFfiForTests);

    setUp(() async {
      DatabaseReachabilitySignal.resetForTest();
      dir = await Directory.systemTemp.createTemp('stale_recheck_test');
      path = p.join(dir.path, 'vasi.db');
      final db = await openDatabase(path, singleInstance: false);
      await db.execute('CREATE TABLE t (id INTEGER PRIMARY KEY)');
      await db.close();

      answers = false;
      connection = _FakeConnection(
        () async => answers
            ? [
                {'data_version': 1},
              ]
            : throw Exception('disk I/O error (code 1802)'),
      );
      clock = DateTime(2026, 12, 4, 10);
      container = ProviderContainer();
      guard = container.read(databaseReachabilityProvider.notifier)
        ..now = (() => clock)
        ..liveConnection = (() => connection)
        ..watch(path);
    });

    tearDown(() async {
      container.dispose();
      DatabaseReachabilitySignal.resetForTest();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<void> silentUntilStale() async {
      for (
        var i = 0;
        i < DatabaseReachabilityNotifier.silentBeatsBeforeStale;
        i++
      ) {
        clock = clock.add(DatabaseReachabilityNotifier.alertInterval);
        await guard.runCheckForTest();
      }
      expect(
        container.read(databaseReachabilityProvider),
        DatabaseReachability.staleConnection,
      );
    }

    test('η σύνδεση ξαναπαντά: η λωρίδα σβήνει μόνη της', () async {
      await silentUntilStale();

      answers = true;
      clock = clock.add(DatabaseReachabilityNotifier.staleRecheckInterval);
      await guard.runCheckForTest();

      expect(
        container.read(databaseReachabilityProvider),
        DatabaseReachability.ok,
        reason: 'η εφαρμογή γράφει κανονικά — «επανεκκινήστε» θα ήταν ψέμα',
      );
    });

    test('πραγματικά νεκρή σύνδεση: η λωρίδα μένει', () async {
      await silentUntilStale();

      clock = clock.add(DatabaseReachabilityNotifier.staleRecheckInterval);
      await guard.runCheckForTest();

      expect(
        container.read(databaseReachabilityProvider),
        DatabaseReachability.staleConnection,
      );
    });

    test('ανάμεσα στους επανελέγχους δεν ρωτά τη σύνδεση', () async {
      // Κάθε ερώτημα σε νεκρή σύνδεση στοιβάζεται πίσω από την πράξη που
      // κρέμεται — το πυκνό ρώτημα θα τα μάζευε ανά πέντε δευτερόλεπτα.
      await silentUntilStale();
      final before = connection.queries;

      clock = clock.add(DatabaseReachabilityNotifier.alertInterval);
      await guard.runCheckForTest();

      expect(connection.queries, before);
    });

    /// Η επανασύνδεση όπως την κάνει η εφαρμογή, πάνω στο αρχείο του τεστ.
    Future<bool> reconnect({
      Database? Function()? detach,
      Duration writeProbeTimeout = const Duration(seconds: 5),
    }) async {
      final opened = <Database>[];
      addTearDown(() async {
        for (final db in opened) {
          await db.close();
        }
      });
      return reconnectDatabase(
        guard,
        reconnect: DatabaseReconnect(
          detach: detach ?? () => null,
          open: () async {
            final db = await openDatabase(path, singleInstance: false);
            opened.add(db);
            return db;
          },
          closeTimeout: const Duration(milliseconds: 50),
          writeProbeTimeout: writeProbeTimeout,
        ),
      );
    }

    test('η επανασύνδεση σβήνει τη λωρίδα χωρίς να περιμένει τον επόμενο '
        'έλεγχο', () async {
      await silentUntilStale();

      expect(await reconnect(), isTrue);
      expect(
        container.read(databaseReachabilityProvider),
        DatabaseReachability.ok,
      );
    });

    test(
      'νεκρή σύνδεση που δεν κλείνει δεν εμποδίζει την επανασύνδεση',
      () async {
        // Το κλείσιμο στοιβάζεται πίσω από την πράξη που κρέμεται· η αναμονή
        // του θα κρατούσε τον χειριστή μπροστά σε «Επανασύνδεση…» για πάντα.
        await silentUntilStale();

        expect(await reconnect(detach: _NeverCloses.new), isTrue);
      },
    );

    test(
      'βάση που δεν δέχεται εγγραφή: αποτυχία, και η λωρίδα μένει',
      () async {
        // Η νεκρή σύνδεση μπορεί να κρατά ακόμα το αρχείο (δοκιμή πεδίου
        // 24/09): η νέα θα διάβαζε, αλλά κάθε αποθήκευση θα αποτύγχανε.
        await silentUntilStale();
        final holder = await openDatabase(path, singleInstance: false);
        await holder.execute('BEGIN EXCLUSIVE');
        addTearDown(() async {
          await holder.execute('ROLLBACK');
          await holder.close();
        });

        expect(
          await reconnect(writeProbeTimeout: const Duration(seconds: 2)),
          isFalse,
        );
        expect(
          container.read(databaseReachabilityProvider),
          DatabaseReachability.staleConnection,
        );
      },
    );
  });
}
