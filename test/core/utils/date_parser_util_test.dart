// Ο κοινός ελεγκτής ημερομηνιών: μία ημερομηνία από πεδίο που δέχεται μόνο
// ημερομηνία.
//
//   flutter test test/core/utils/date_parser_util_test.dart

import 'package:call_logger/core/utils/date_parser_util.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DateParserUtil.parseSingleDate', () {
    test('η μορφή αποθήκευσης διαβάζεται', () {
      expect(
        DateParserUtil.parseSingleDate('2026-03-05').$1,
        DateTime(2026, 3, 5),
      );
    });

    test('ελληνική γραφή με πλήρες ή σύντομο έτος', () {
      expect(
        DateParserUtil.parseSingleDate('5/3/2024').$1,
        DateTime(2024, 3, 5),
      );
      expect(DateParserUtil.parseSingleDate('5/3/24').$1, DateTime(2024, 3, 5));
    });

    test('χωρίς έτος: το τρέχον έτος', () {
      final year = DateTime.now().year;
      expect(DateParserUtil.parseSingleDate('5/3').$1, DateTime(year, 3, 5));
    });

    test('ημερομηνία που δεν υπάρχει: μήνυμα, ποτέ 3 Μαρτίου', () {
      expect(DateParserUtil.parseSingleDate('31/02/2026'), (
        null,
        'Δεν υπάρχει αυτή η μέρα',
      ));
      expect(DateParserUtil.parseSingleDate('2026-02-31'), (
        null,
        'Δεν υπάρχει αυτή η μέρα',
      ));
    });

    test('κείμενο ή σκέτος αριθμός δεν είναι ημερομηνία', () {
      for (final text in ['abc', 'αύριο', '5', '1/2/3/4']) {
        expect(DateParserUtil.parseSingleDate(text), (
          null,
          DateParserUtil.invalidDateMessage,
        ), reason: text);
      }
    });

    test('κενό: καμία ημερομηνία, κανένα μήνυμα', () {
      expect(DateParserUtil.parseSingleDate('  '), (null, null));
    });
  });

  group('DateParserUtil.parseSmartInput — πεδίο «Ημερομηνίες» των φίλτρων', () {
    DateTime day((DateTimeRange?, String?) r) {
      expect(r.$2, isNull);
      expect(r.$1!.start, r.$1!.end, reason: 'μία μέρα, όχι εύρος');
      return r.$1!.start;
    }

    test('«7»: η 7η του τρέχοντος μήνα, όπως υπόσχεται η υπόδειξη', () {
      final now = DateTime.now();

      expect(
        day(DateParserUtil.parseSmartInput('7')),
        DateTime(now.year, now.month, 7),
      );
    });

    test('η μορφή αποθήκευσης «2026-03-05» διαβάζεται', () {
      expect(
        day(DateParserUtil.parseSmartInput('2026-03-05')),
        DateTime(2026, 3, 5),
      );
    });

    test('«5-3-2026» διαβάζεται όπως το «5/3/2026»', () {
      expect(
        day(DateParserUtil.parseSmartInput('5-3-2026')),
        DateTime(2026, 3, 5),
      );
    });

    test('κείμενο που δεν είναι ημερομηνία φέρνει μήνυμα, όχι σιωπή', () {
      final (range, message) = DateParserUtil.parseSmartInput('abc');

      expect(range, isNull);
      expect(message, DateParserUtil.invalidDateMessage);
    });

    test('η 31η μέρα σε μήνα 30 ημερών δεν περνά σιωπηλά', () {
      final (range, message) = DateParserUtil.parseSmartInput('31/4/2026');

      expect(range, isNull);
      expect(message, isNotNull);
    });

    test('το εύρος «1/1 έως 5/1» δουλεύει όπως πριν', () {
      final (range, message) = DateParserUtil.parseSmartInput(
        '1/1/26 έως 5/1/26',
      );

      expect(message, isNull);
      expect(range!.start, DateTime(2026, 1, 1));
      expect(range.end, DateTime(2026, 1, 5));
    });
  });

  group('αποφάσεις χρήστη 28/11/2026 για τα πεδία ημερομηνίας', () {
    test('εύρος χωρίς κενά «1/1/2026-5/1/2026» διαβάζεται ως εύρος', () {
      final (range, message) = DateParserUtil.parseSmartInput(
        '1/1/2026-5/1/2026',
      );

      expect(message, isNull);
      expect(range!.start, DateTime(2026, 1, 1));
      expect(range.end, DateTime(2026, 1, 5));
    });

    test('έτος «0000» απορρίπτεται και στα δύο πεδία', () {
      expect(DateParserUtil.parseSmartInput('5/3/0000').$1, isNull);
      expect(DateParserUtil.parseSmartInput('5/3/0000').$2, isNotNull);
      expect(DateParserUtil.parseSingleDate('0000-03-05').$1, isNull);
      expect(DateParserUtil.parseSingleDate('5/3/0000').$1, isNull);
    });

    test('μονοψήφιο έτος: η τρέχουσα δεκαετία, όχι πάντα 2020–2029', () {
      final decade = DateTime.now().year ~/ 10 * 10;
      final (range, message) = DateParserUtil.parseSmartInput('5/3/7');

      expect(message, isNull);
      expect(range!.start.year, decade + 7);
    });
  });
}
