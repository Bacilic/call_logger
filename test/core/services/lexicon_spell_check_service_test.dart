import 'dart:io';

import 'package:call_logger/core/database/dictionary_repository.dart';
import 'package:call_logger/core/services/crash_log_service.dart';
import 'package:call_logger/core/services/dictionary_service.dart';
import 'package:call_logger/core/services/log_record.dart';
import 'package:call_logger/core/services/spell_check_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('LexiconSpellCheckService variants', () {
    late LexiconSpellCheckService spell;

    setUp(() async {
      spell = LexiconSpellCheckService();
      await spell.init(
        lexiconVariants: {
          'αιτημα': {'αίτημα', 'αίτημά'},
          'γωγω': {'Γωγώ'},
        },
      );
    });

    test('accepts any registered surface with tonos', () {
      expect(spell.isCorrect('αίτημα'), isTrue);
      expect(spell.isCorrect('αίτημά'), isTrue);
      expect(spell.isCorrect('Γωγώ'), isTrue);
    });

    test('rejects unaccented input when accented variants exist', () {
      expect(spell.isCorrect('αιτημα'), isFalse);
      expect(spell.isCorrect('γωγω'), isFalse);
    });

    test(
      'accepts unaccented input when lexicon has only unaccented forms',
      () async {
        final plain = LexiconSpellCheckService();
        await plain.init(
          lexiconVariants: {
            'γωγω': {'γωγω'},
          },
        );
        expect(plain.isCorrect('γωγω'), isTrue);
        expect(plain.isCorrect('ΓΩΓΩ'), isTrue);
      },
    );

    test('rejects wrong tonos placement', () {
      expect(spell.isCorrect('αιτήμα'), isFalse);
    });

    test('suggestions use primary display form', () {
      final sug = spell.getSuggestions('αιτημ');
      expect(sug, isNotEmpty);
      expect(
        sug.first,
        DictionaryService.primaryDisplayForVariants('αιτημα', {
          'αίτημα',
          'αίτημά',
        }),
      );
    });
  });

  group('DictionaryService variants', () {
    test('ingests multiple surface forms per key', () async {
      final dir = await Directory.systemTemp.createTemp('dict_variants_');
      final file = File('${dir.path}/lexicon.txt');
      await file.writeAsString('αίτημα\nαίτημά\n');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final s = DictionaryService();
      await s.loadFromFile(file.path);
      final variants = s.stripKeyToVariantsMap['αιτημα'];
      expect(variants, isNotNull);
      expect(variants, containsAll(['αίτημα', 'αίτημά']));
    });
  });

  // «Προσθήκη στο λεξικό μου» τη στιγμή που η βάση δεν απαντά: εδώ δεν έχει
  // στηθεί καμία βάση, οπότε κάθε εγγραφή αποτυγχάνει.
  group('Προσθήκη λέξης όταν η βάση δεν απαντά', () {
    test('η αποτυχία φτάνει στον καλούντα και η λέξη μένει άγνωστη', () async {
      final spell = LexiconSpellCheckService();
      await spell.init(lexiconVariants: const {});

      await expectLater(
        spell.insertUserWord('Ζαχαρίου'),
        throwsA(anything),
        reason: 'το μενού πρέπει να μάθει ότι η λέξη δεν γράφτηκε',
      );
      expect(
        spell.isCorrect('Ζαχαρίου'),
        isFalse,
        reason: 'η υπογράμμιση δεν φεύγει σαν να αποθηκεύτηκε',
      );
      spell.dispose();
    });
  });

  // Ο ορθογράφος ξεκινά τη στιγμή που η βάση στο δίκτυο δεν απαντά: όλες οι
  // λέξεις του «λεξικού μου» θα υπογραμμίζονταν ως λάθος χωρίς κανένα ίχνος.
  group('Ανάγνωση του λεξικού μου όταν η βάση δεν απαντά', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('spell_lexicon_read_');
      await CrashLogService.initialize(
        databasePath: p.join(dir.path, 'vasi.db'),
        appVersion: 'test',
        retentionCount: 14,
      );
    });

    tearDown(() async {
      CrashLogService.resetForTest();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    test('η αποτυχία γράφεται στο αρχείο σφαλμάτων', () async {
      // Εδώ δεν έχει στηθεί καμία βάση, οπότε η ανάγνωση αποτυγχάνει.
      final spell = LexiconSpellCheckService();
      await spell.init(lexiconVariants: const {});
      await CrashLogService.instance.pendingWrites;

      final logs = Directory(p.join(dir.path, 'logs'));
      final errors = [
        for (final file in logs.listSync().whereType<File>())
          for (final line in file.readAsLinesSync())
            if (LogRecord.tryParse(line) case final r?
                when r.kind == LogKind.error)
              r,
      ];
      expect(errors, hasLength(1));
      expect(
        spell.isInitialized,
        isTrue,
        reason: 'ο ορθογράφος δουλεύει με το βασικό λεξικό',
      );
      spell.dispose();
    });

    test('ξαναδοκιμάζει μόνος του και οι λέξεις επανέρχονται', () {
      fakeAsync((async) {
        var answers = false;
        var asked = 0;
        final spell = LexiconSpellCheckService(
          retryInterval: const Duration(seconds: 30),
          userWordsReader: () async {
            asked++;
            if (!answers) throw const FileSystemException('disk I/O error');
            return const [
              UserLexiconEntry(
                normalizedKey: 'ζαχαριου',
                displayWord: 'Ζαχαρίου',
              ),
            ];
          },
        );
        spell.init(lexiconVariants: const {});
        async.flushMicrotasks();
        expect(spell.isCorrect('Ζαχαρίου'), isFalse);

        async.elapse(const Duration(seconds: 30));
        expect(asked, 2, reason: 'μία νέα ερώτηση ανά μισό λεπτό');
        expect(spell.isCorrect('Ζαχαρίου'), isFalse);

        answers = true;
        async.elapse(const Duration(seconds: 30));
        expect(spell.isCorrect('Ζαχαρίου'), isTrue);

        async.elapse(const Duration(minutes: 5));
        expect(asked, 3, reason: 'μόλις διαβάσει, σταματά να ρωτά');
        spell.dispose();
      });
    });

    test('ο ορθογράφος που αντικαταστάθηκε σταματά να ρωτά', () {
      fakeAsync((async) {
        var asked = 0;
        final spell = LexiconSpellCheckService(
          userWordsReader: () async {
            asked++;
            throw const FileSystemException('disk I/O error');
          },
        );
        spell.init(lexiconVariants: const {});
        async.flushMicrotasks();
        spell.dispose();

        async.elapse(const Duration(minutes: 5));
        expect(asked, 1);
      });
    });
  });

  // Τα ελληνικά κεφαλαία δεν παίρνουν τόνο, και το τελικό σίγμα με κεφαλαίο
  // είναι το ίδιο γράμμα με το μεσαίο.
  group('Λέξη ολόκληρη με κεφαλαία', () {
    late LexiconSpellCheckService spell;

    setUp(() async {
      spell = LexiconSpellCheckService();
      await spell.init(
        lexiconVariants: {
          'τελευταια': {'τελευταία'},
          'εκτυπωτης': {'εκτυπωτής'},
        },
      );
    });

    test('κρίνεται χωρίς τόνο', () {
      expect(spell.isCorrect('ΤΕΛΕΥΤΑΙΑ'), isTrue);
    });

    test('κρίνεται χωρίς διάκριση τελικού σίγμα', () {
      expect(spell.isCorrect('ΕΚΤΥΠΩΤΗΣ'), isTrue);
      expect(spell.isCorrect('ΕΚΤΥΠΩΤΉΣ'), isTrue);
    });

    test('με πεζά ο τόνος εξακολουθεί να μετρά', () {
      expect(spell.isCorrect('τελευταια'), isFalse);
      expect(spell.isCorrect('Τελευταια'), isFalse);
    });

    test('άγνωστη λέξη με κεφαλαία μένει λάθος', () {
      expect(spell.isCorrect('ΕΚΤΥΠΩΤΕΣ'), isFalse);
    });
  });
}
