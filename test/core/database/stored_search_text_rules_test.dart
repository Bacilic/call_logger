// Συναγερμός: τρία κείμενα αναζήτησης αποθηκεύονται ΜΙΑ φορά, τη στιγμή της
// εγγραφής, και δεν ξαναχτίζονται ποτέ μόνα τους — το ευρετήριο της Βάσης
// Γνώσης, το κείμενο αναζήτησης του Ιστορικού, και η κανονική μορφή και τα
// πλήθη γραμμάτων των λέξεων του Λεξικού.
//
// Αν κοκκινίσει ένα τεστ εδώ, ΑΛΛΑΞΕ ο κανόνας με τον οποίο χτίζονται. Τότε οι
// εγγραφές που υπάρχουν ήδη στη βάση είναι γραμμένες με τον ΠΑΛΙΟ κανόνα, και η
// αναζήτηση θα σταματήσει σιωπηλά να τις βρίσκει. Μην ενημερώσεις απλώς την
// αναμενόμενη τιμή: πρώτα γράψε μετάπτωση που τα ξαναχτίζει όλα (όπως η v63
// για τη Βάση Γνώσης), και μετά ενημέρωσε το τεστ.
//
//   flutter test test/core/database/stored_search_text_rules_test.dart

import 'package:call_logger/core/database/audit_service.dart';
import 'package:call_logger/core/database/knowledge_base_repository.dart';
import 'package:call_logger/core/services/dictionary_service.dart';
import 'package:call_logger/core/utils/lexicon_word_metrics.dart';
import 'package:call_logger/features/knowledge/models/knowledge_article.dart';
import 'package:flutter_test/flutter_test.dart';

const _rebuildHint =
    'Άλλαξε ο κανόνας ενός αποθηκευμένου κειμένου αναζήτησης: γράψε πρώτα '
    'μετάπτωση που ξαναχτίζει τις υπάρχουσες εγγραφές, και μετά ενημέρωσε '
    'την αναμενόμενη τιμή.';

void main() {
  test('Βάση Γνώσης: το ευρετήριο αναζήτησης ενός άρθρου', () {
    const article = KnowledgeArticle(
      title: 'Δεν Τυπώνει ο Εκτυπωτής PC-12',
      symptom: 'Μήνυμα «Χαρτί;» στην οθόνη',
      solution: 'Επανεκκίνηση  του spooler.',
      tags: 'ΤΕΠ, εκτυπωτής',
    );

    expect(
      KnowledgeBaseRepository.buildSearchIndex(article),
      'δεν τυπωνει ο εκτυπωτησ pc-12 μηνυμα «χαρτι;» στην οθονη '
      'επανεκκινηση του spooler. τεπ, εκτυπωτησ',
      reason: _rebuildHint,
    );
  });

  test('Ιστορικό: το κείμενο αναζήτησης μιας εγγραφής', () {
    final row = <String, dynamic>{
      'details': 'Αλλαγή Τμήματος σε «Γραμματεία ΤΕΠ»',
      'entity_type': 'Υπάλληλος',
      'entity_name': 'Ψαρρά Ελένη',
      'old_values_json': '{"phone":"2565"}',
      'new_values_json': '{"phone":"2534","department":"Γραμματεία ΤΕΠ"}',
    };

    expect(
      AuditService.rebuildSearchTextForRow(row),
      'ψαρρα ελενη αλλαγη τμηματοσ σε «γραμματεια τεπ» department '
      'γραμματεια τεπ προσθηκη department γραμματεια τεπ τηλεφωνο 2565 2534 '
      'αλλαγη τηλεφωνο απο 2565 σε 2534',
      reason: _rebuildHint,
    );
  });

  test('Λεξικό: κανονική μορφή και πλήθη γραμμάτων μιας λέξης', () {
    const word = 'Ακτινολογικό';
    final metrics = LexiconWordMetrics.compute(word);

    expect(
      (
        DictionaryService.canonicalLexiconKey(word),
        metrics.lettersCount,
        metrics.diacriticMarkCount,
      ),
      ('ακτινολογικο', 12, 1),
      reason: _rebuildHint,
    );
  });
}
