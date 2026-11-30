// Unit test: LansweeperReportItemMapper — καθαρή λογική στοιχείων αναφοράς.
//
//   flutter test test/features/history/lansweeper_report_item_mapper_test.dart

import 'package:call_logger/features/calls/models/call_model.dart';
import 'package:call_logger/features/history/models/lansweeper_sync_state.dart';
import 'package:call_logger/features/history/widgets/lansweeper/lansweeper_report_item_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

CallModel _call({
  int? id,
  String? callerText,
  String? issue,
  String? solution,
  String? equipmentText,
  String? departmentText,
  String? category,
  String? date,
  String? time,
  int? duration,
  String? lansweeperState,
  String? phoneText,
}) {
  return CallModel(
    id: id,
    phoneText: phoneText,
    callerText: callerText,
    issue: issue,
    solution: solution,
    equipmentText: equipmentText,
    departmentText: departmentText,
    category: category,
    date: date,
    time: time,
    duration: duration,
    lansweeperState: lansweeperState,
  );
}

ReportCallItem _item({
  required String key,
  required CallModel call,
  String caller = 'Καλών',
  String notes = 'Σημείωση',
  String details = '',
  int durationSeconds = 0,
}) {
  return ReportCallItem(
    key: key,
    call: call,
    caller: caller,
    notes: notes,
    details: details,
    durationSeconds: durationSeconds,
  );
}

void main() {
  group('LansweeperReportItemMapper.callerLabel / notes / details', () {
    test('επιστρέφει παύλα όταν τα πεδία είναι κενά', () {
      final call = _call();
      expect(LansweeperReportItemMapper.callerLabel(call), '-');
      expect(LansweeperReportItemMapper.notes(call), '-');
      expect(LansweeperReportItemMapper.details(call), '');
    });

    test('επιστρέφει τιμές όταν τα πεδία είναι γεμάτα', () {
      final call = _call(
        callerText: '  Γιάννης  ',
        issue: '  Πρόβλημα δικτύου  ',
        equipmentText: 'PC-01',
        departmentText: 'IT',
        category: 'Hardware',
      );
      expect(LansweeperReportItemMapper.callerLabel(call), 'Γιάννης');
      expect(LansweeperReportItemMapper.notes(call), 'Πρόβλημα δικτύου');
      expect(
        LansweeperReportItemMapper.details(call),
        'Κωδικός εξοπλισμού: PC-01 • Τμήμα: IT • Κατηγορία προβλήματος: Hardware',
      );
    });
  });

  group('LansweeperReportItemMapper.durationLabel / totalDurationLabel', () {
    test('durationLabel χωρίς ώρες: λεπτά:δευτερόλεπτα', () {
      expect(LansweeperReportItemMapper.durationLabel(125), '02:05');
      expect(LansweeperReportItemMapper.durationLabel(-5), '00:00');
    });

    // Μία ώρα και ένα λεπτό έγραφαν και τα δύο «01:00».
    test('durationLabel με ώρες: ώρες:λεπτά:δευτερόλεπτα', () {
      expect(LansweeperReportItemMapper.durationLabel(3661), '01:01:01');
      expect(LansweeperReportItemMapper.durationLabel(3600), '01:00:00');
      expect(LansweeperReportItemMapper.durationLabel(60), '01:00');
    });

    test('totalDurationLabel στρογγυλοποίηση προς τα πάνω και όριο 60 λ', () {
      expect(LansweeperReportItemMapper.totalDurationLabel(59), '1 λ');
      expect(LansweeperReportItemMapper.totalDurationLabel(3600), '1 ώρ 00 λ');
      expect(LansweeperReportItemMapper.totalDurationLabel(3599), '1 ώρ 00 λ');
      expect(LansweeperReportItemMapper.totalDurationLabel(3660), '1 ώρ 01 λ');
    });
  });

  group('LansweeperReportItemMapper.toItems', () {
    test('κλειδί id_<id> όταν υπάρχει id, αλλιώς idx_<i>', () {
      final items = LansweeperReportItemMapper.toItems(<CallModel>[
        _call(id: 42, callerText: 'Α', issue: 'x'),
        _call(callerText: 'Β', issue: 'y'),
      ]);

      expect(items, hasLength(2));
      expect(items[0].key, 'id_42');
      expect(items[1].key, 'idx_1');
      expect(items[0].caller, 'Α');
      expect(items[0].notes, 'x');
    });
  });

  group('LansweeperReportItemMapper.groupByCaller', () {
    test('ομαδοποιεί ανά καλούντα', () {
      final items = <ReportCallItem>[
        _item(key: 'a', call: _call(), caller: 'Γιάννης'),
        _item(key: 'b', call: _call(), caller: 'Μαρία'),
        _item(key: 'c', call: _call(), caller: 'Γιάννης'),
      ];

      final grouped = LansweeperReportItemMapper.groupByCaller(items);

      expect(grouped.keys, containsAll(<String>['Γιάννης', 'Μαρία']));
      expect(grouped['Γιάννης'], hasLength(2));
      expect(grouped['Μαρία'], hasLength(1));
    });
  });

  group('LansweeperReportItemMapper.groupByDay', () {
    final now = DateTime(2026, 10, 21, 15);

    test('η πιο πρόσφατη ημέρα πρώτη, και μέσα στην ημέρα η πιο πρόσφατη κλήση πρώτη', () {
      final items = <ReportCallItem>[
        _item(
          key: 'tue',
          call: _call(date: '2026-10-20', time: '09:00'),
        ),
        _item(
          key: 'wedEarly',
          call: _call(date: '2026-10-21', time: '08:00'),
        ),
        _item(
          key: 'sat',
          call: _call(date: '2026-10-17', time: '10:00'),
        ),
        _item(
          key: 'wedLate',
          call: _call(date: '2026-10-21', time: '11:00'),
        ),
        _item(
          key: 'lastYear',
          call: _call(date: '2025-10-21', time: '10:00'),
        ),
      ];

      final grouped = LansweeperReportItemMapper.groupByDay(items, now: now);

      expect(grouped.keys.toList(), [
        'Σήμερα · Τετάρτη 21/10',
        'Χθες · Τρίτη 20/10',
        'Σάββατο 17/10',
        'Τρίτη 21/10/2025',
      ]);
      expect(grouped['Σήμερα · Τετάρτη 21/10']!.map((e) => e.key).toList(), [
        'wedLate',
        'wedEarly',
      ]);
    });

    test('η κάρτα λέει ώρα, καλούντα και τηλέφωνο — η ημέρα είναι στην επικεφαλίδα', () {
      final item = _item(
        key: 'a',
        caller: 'Ειρήνη Καρυώτη',
        call: _call(date: '2026-10-21', time: '11:42', phoneText: '2835'),
      );

      expect(
        LansweeperReportItemMapper.dayRowLabel(item),
        '11:42 · Ειρήνη Καρυώτη · 2835',
      );
    });

    test('οι δύο προβολές δείχνουν ακριβώς τις ίδιες κλήσεις', () {
      final items = <ReportCallItem>[
        _item(
          key: 'a',
          caller: 'Α',
          call: _call(date: '2026-10-21', time: '10:00'),
        ),
        _item(
          key: 'b',
          caller: 'Β',
          call: _call(date: '2026-10-20', time: '10:00'),
        ),
        _item(
          key: 'c',
          caller: 'Α',
          call: _call(date: '2026-10-19', time: '10:00'),
        ),
      ];
      Set<String> keysOf(Map<String, List<ReportCallItem>> grouped) => {
        for (final group in grouped.values) ...group.map((e) => e.key),
      };

      expect(
        keysOf(LansweeperReportItemMapper.groupByDay(items, now: now)),
        keysOf(LansweeperReportItemMapper.groupByCaller(items)),
        reason:
            'Η αλλαγή προβολής δεν κρύβει ούτε προσθέτει κλήσεις — οι '
            'επιλεγμένες μένουν όλες ορατές',
      );
    });
  });

  group('LansweeperReportItemMapper.combinedSelectedNotes', () {
    test('μονή επιλογή: επιστρέφει τις σημειώσεις ως έχουν', () {
      final selected = <ReportCallItem>[
        _item(key: 'a', call: _call(), notes: 'Μόνη σημείωση'),
      ];
      expect(
        LansweeperReportItemMapper.combinedSelectedNotes(selected),
        'Μόνη σημείωση',
      );
    });

    test('πολλαπλή επιλογή: πρόθεμα ημερομηνίας ανά γραμμή', () {
      final selected = <ReportCallItem>[
        _item(
          key: 'a',
          call: _call(date: '2026-03-15', time: '10:30:00'),
          caller: 'Γιάννης',
          notes: 'Πρώτο',
          details: 'Λεπτομέρεια Α',
        ),
        _item(
          key: 'b',
          call: _call(date: '2026-03-16', time: '11:00:00'),
          caller: 'Μαρία',
          notes: 'Δεύτερο',
        ),
      ];

      final combined = LansweeperReportItemMapper.combinedSelectedNotes(
        selected,
      );

      expect(
        combined,
        contains('[15/03/2026 10:30] Γιάννης: Πρώτο • Λεπτομέρεια Α'),
      );
      expect(combined, contains('[16/03/2026 11:00] Μαρία: Δεύτερο'));
      expect(combined.split('\n'), hasLength(2));
    });
  });

  // Η λύση της κλήσης ήταν καρφωτά κενή στη φόρμα: λύση γραμμένη στην καρτέλα
  // επεξεργασίας δεν έφτανε ποτέ στο ticket, και το «Αποθήκευση ως γνώση» έμενε
  // ανενεργό επειδή έβλεπε άδειο πεδίο.
  group('LansweeperReportItemMapper.combinedSelectedSolutions', () {
    test('μονή επιλογή: επιστρέφει τη λύση ως έχει', () {
      final selected = <ReportCallItem>[
        _item(
          key: 'a',
          call: _call(solution: '  Επανεκκίνηση οδηγών.  '),
        ),
      ];
      expect(
        LansweeperReportItemMapper.combinedSelectedSolutions(selected),
        'Επανεκκίνηση οδηγών.',
      );
    });

    test('κλήση χωρίς λύση δίνει κενό — όχι παύλα', () {
      final selected = <ReportCallItem>[_item(key: 'a', call: _call())];
      expect(
        LansweeperReportItemMapper.combinedSelectedSolutions(selected),
        isEmpty,
      );
    });

    test('πολλαπλή επιλογή: αθροίζει με πρόθεμα, όπως οι περιγραφές', () {
      final selected = <ReportCallItem>[
        _item(
          key: 'a',
          call: _call(
            date: '2026-03-15',
            time: '10:30:00',
            solution: 'Επανεκκίνηση οδηγών.',
          ),
          caller: 'Γιάννης',
        ),
        _item(
          key: 'b',
          call: _call(
            date: '2026-03-16',
            time: '11:00:00',
            solution: 'Αντικατάσταση καλωδίου.',
          ),
          caller: 'Μαρία',
        ),
      ];

      final combined = LansweeperReportItemMapper.combinedSelectedSolutions(
        selected,
      );

      expect(
        combined,
        contains('[15/03/2026 10:30] Γιάννης: Επανεκκίνηση οδηγών.'),
      );
      expect(
        combined,
        contains('[16/03/2026 11:00] Μαρία: Αντικατάσταση καλωδίου.'),
      );
      expect(combined.split('\n'), hasLength(2));
    });

    test('οι κλήσεις χωρίς λύση παραλείπονται από το άθροισμα', () {
      final selected = <ReportCallItem>[
        _item(
          key: 'a',
          call: _call(date: '2026-03-15', time: '10:30:00'),
          caller: 'Γιάννης',
        ),
        _item(
          key: 'b',
          call: _call(
            date: '2026-03-16',
            time: '11:00:00',
            solution: 'Αντικατάσταση καλωδίου.',
          ),
          caller: 'Μαρία',
        ),
      ];

      final combined = LansweeperReportItemMapper.combinedSelectedSolutions(
        selected,
      );

      expect(combined, isNot(contains('Γιάννης')));
      expect(combined.split('\n'), hasLength(1));
    });

    test('καμία λύση σε πολλές κλήσεις δίνει κενό', () {
      final selected = <ReportCallItem>[
        _item(
          key: 'a',
          call: _call(date: '2026-03-15', time: '10:30:00'),
        ),
        _item(
          key: 'b',
          call: _call(date: '2026-03-16', time: '11:00:00'),
        ),
      ];
      expect(
        LansweeperReportItemMapper.combinedSelectedSolutions(selected),
        isEmpty,
      );
    });
  });

  group('LansweeperReportItemMapper.combinedUniqueCallField', () {
    test('μοναδικές μη κενές τιμές, join με κόμμα', () {
      final selected = <ReportCallItem>[
        _item(
          key: 'a',
          call: _call(departmentText: ' IT '),
        ),
        _item(
          key: 'b',
          call: _call(departmentText: 'IT'),
        ),
        _item(
          key: 'c',
          call: _call(departmentText: '  '),
        ),
        _item(
          key: 'd',
          call: _call(departmentText: 'HR'),
        ),
      ];

      expect(
        LansweeperReportItemMapper.combinedUniqueCallField(
          selected,
          (call) => call.departmentText,
        ),
        'IT, HR',
      );
    });
  });

  group('LansweeperReportItemMapper normalized state helpers', () {
    test('κενή κατάσταση -> unsent', () {
      final item = _item(key: 'a', call: _call(lansweeperState: null));
      expect(
        LansweeperReportItemMapper.normalizedLansweeperState(item),
        LansweeperSyncState.unsent,
      );
      expect(LansweeperReportItemMapper.isRegisteredCall(item), isFalse);
      expect(LansweeperReportItemMapper.isFailedCall(item), isFalse);
    });

    test('sent και failed αναγνωρίζονται σωστά', () {
      final sent = _item(
        key: 's',
        call: _call(lansweeperState: LansweeperSyncState.sent),
      );
      final failed = _item(
        key: 'f',
        call: _call(lansweeperState: LansweeperSyncState.failed),
      );

      expect(LansweeperReportItemMapper.isRegisteredCall(sent), isTrue);
      expect(LansweeperReportItemMapper.isRegisteredCall(failed), isFalse);
      expect(LansweeperReportItemMapper.isFailedCall(failed), isTrue);
      expect(LansweeperReportItemMapper.isFailedCall(sent), isFalse);
    });
  });
}
