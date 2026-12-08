// Αναζήτηση «Χρέωση σε…»: όταν ένα ticket θα έφευγε χωρίς αιτούντα (π.χ.
// εργασία για τη Multilab), ο χρήστης βρίσκει σε ποιον να το χρεώσει — με
// ελληνικά ή λατινικά — ανάμεσα ΜΟΝΟ σε όσους δέχεται το Lansweeper.
//
//   flutter test test/core/services/lansweeper_requester_directory_search_test.dart

import 'package:call_logger/core/services/lansweeper_requester_directory_search.dart';
import 'package:call_logger/features/calls/models/user_model.dart';
import 'package:call_logger/features/directory/models/department_kind.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final departments = [
    DepartmentModel(id: 1, name: 'Πληροφορική'),
    DepartmentModel(
      id: 2,
      name: 'Διοίκηση',
      lansweeperUsernames:
          r'[{"username":"gnk\\dioikisi1","label":"Γραμματεία Διοίκησης"}]',
    ),
    DepartmentModel(
      id: 3,
      name: 'Multilab',
      kind: DepartmentKind.company,
      lansweeperUsernames: r'[{"username":"gnk\\multilab"}]',
    ),
  ];

  final users = [
    UserModel(
      id: 10,
      firstName: 'Ελένη',
      lastName: 'Ψαρρά',
      departmentId: 1,
      lansweeperUsername: r'gnk\epsarra',
    ),
    UserModel(
      id: 11,
      firstName: 'Γεώργιος',
      lastName: 'Ψαρράς',
      departmentId: 1,
      lansweeperUsername: r'gnk\user0042',
    ),
    UserModel(id: 12, firstName: 'Νίκος', lastName: 'Ψαρρός', departmentId: 1),
    UserModel(
      id: 13,
      firstName: 'Άννα',
      lastName: 'Ψαρρού',
      departmentId: 1,
      lansweeperUsername: r'gnk\apsarrou',
      isDeleted: true,
    ),
    UserModel(
      id: 14,
      firstName: 'Πέτρος',
      lastName: 'Ψαριανός',
      departmentId: 3,
      lansweeperUsername: r'gnk\ppsarianos',
    ),
  ];

  List<String> search(String query) => [
    for (final match in searchLansweeperRequesterDirectory(
      query: query,
      users: users,
      departments: departments,
    ))
      match.username,
  ];

  test('ελληνικά χωρίς τόνο βρίσκουν το όνομα', () {
    expect(search('ψαρρα'), [r'gnk\epsarra', r'gnk\user0042']);
  });

  test('λατινικά βρίσκουν το αναγνωριστικό', () {
    expect(search('epsar'), [r'gnk\epsarra']);
  });

  test(
    'λατινικά βρίσκουν και το όνομα όταν το αναγνωριστικό δεν του μοιάζει',
    () {
      expect(search('psarras'), [r'gnk\user0042']);
      expect(search('eleni'), [r'gnk\epsarra']);
    },
  );

  test('όνομα και επώνυμο μαζί στενεύουν την αναζήτηση', () {
    expect(search('ψαρρ ελεν'), [r'gnk\epsarra']);
  });

  test('έξω μένουν όσοι δεν έχουν αναγνωριστικό ή είναι διαγραμμένοι', () {
    final found = search('ψαρρ');
    expect(found, isNot(contains(r'gnk\apsarrou')));
    expect(found, hasLength(2));
  });

  test('έξω μένουν οι άνθρωποι και οι λογαριασμοί εξωτερικής εταιρείας', () {
    expect(search('ψαριαν'), isEmpty);
    expect(search('multilab'), isEmpty);
  });

  test('ο κοινός λογαριασμός τμήματος βρίσκεται από το όνομα του τμήματος', () {
    final matches = searchLansweeperRequesterDirectory(
      query: 'διοικ',
      users: users,
      departments: departments,
    );
    expect(matches.single.username, r'gnk\dioikisi1');
    expect(matches.single.isPerson, isFalse);
    expect(matches.single.displayText, 'Γραμματεία Διοίκησης · Διοίκηση');
  });

  test('κενή αναζήτηση δεν δείχνει κανέναν', () {
    expect(search('  '), isEmpty);
  });
}
