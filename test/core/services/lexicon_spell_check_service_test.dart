import 'dart:io';

import 'package:call_logger/core/services/dictionary_service.dart';
import 'package:call_logger/core/services/spell_check_service.dart';
import 'package:flutter_test/flutter_test.dart';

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
