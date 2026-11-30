// Οι λίστες επιλογής της φόρμας κλήσης ακολουθούν τη μία σειρά κειμένου της
// εφαρμογής: τόνοι και κεφαλαία δεν μετρούν, αριθμοί με φυσική σειρά.
//
//   flutter test test/core/services/lookup_service_sort_test.dart

import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/models/equipment_model.dart';
import 'package:call_logger/features/calls/models/user_model.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:flutter_test/flutter_test.dart';

const _dept = 1;

UserModel _user(int id, String first, String last) =>
    UserModel(id: id, firstName: first, lastName: last, departmentId: _dept);

void _inject({
  List<UserModel> users = const [],
  List<DepartmentModel> departments = const [],
}) {
  LookupService.instance
    ..resetForReload()
    ..injectInMemoryCatalogForTests(
      users: users,
      equipment: const [],
      departmentRows: departments,
    );
}

void main() {
  test('υπάλληλοι τμήματος: η «Όλγα» μπαίνει στο Ο, όχι πρώτη', () {
    _inject(
      users: [
        _user(1, 'Όλγα', 'Ζαχαρίου'),
        _user(2, 'Ήρα', 'Κωστάκη'),
        _user(3, 'Αθανάσιος', 'Βλάχος'),
      ],
      departments: [DepartmentModel(id: _dept, name: 'Φαρμακείο')],
    );

    final names = LookupService.instance
        .getUsersByDepartment(_dept)
        .map((u) => u.firstName)
        .toList();

    expect(names, ['Αθανάσιος', 'Ήρα', 'Όλγα']);
  });

  test('τμήματα: το «Έκτακτα» μπαίνει στο Ε, όχι πριν από το Α', () {
    _inject(
      departments: [
        DepartmentModel(id: 1, name: 'Έκτακτα'),
        DepartmentModel(id: 2, name: 'Αιματολογικό'),
        DepartmentModel(id: 3, name: 'Ζ Παθολογική'),
      ],
    );

    final names = LookupService.instance
        .searchDepartments('')
        .map((d) => d.name)
        .toList();

    expect(names, ['Αιματολογικό', 'Έκτακτα', 'Ζ Παθολογική']);
  });

  test('εξοπλισμός: οι προτάσεις αγνοούν τα σύμβολα, η αναγνώριση όχι', () {
    final lookup = LookupService.instance
      ..resetForReload()
      ..injectInMemoryCatalogForTests(
        users: const [],
        equipment: [EquipmentModel(id: 1, code: 'ΕΚΤ-12')],
        departmentRows: const [],
      );

    expect(lookup.searchEquipments('ΕΚΤ12').map((e) => e.id), [1]);
    expect(lookup.findEquipmentByCode('ΕΚΤ12'), isNull);
  });

  group('«ποιο μηχάνημα είναι αυτό;» — μόνο ακριβής κωδικός', () {
    late LookupService lookup;
    setUp(
      () => lookup = LookupService.instance
        ..resetForReload()
        ..injectInMemoryCatalogForTests(
          users: const [],
          equipment: [
            EquipmentModel(id: 1, code: '5195'),
            EquipmentModel(id: 2, code: 'ΤροPC03'),
            EquipmentModel(id: 3, code: 'pc7'),
            EquipmentModel(id: 4, code: 'PC7'),
            EquipmentModel(id: 5, code: '777', isDeleted: true),
          ],
          departmentRows: const [],
        ),
    );

    test('μισός κωδικός δεν είναι μηχάνημα, ούτε όταν ταιριάζει ένα', () {
      expect(lookup.findEquipmentByCode('519'), isNull);
      expect(lookup.findEquipmentByCode(' 5195 ')?.id, 1);
      expect(lookup.searchEquipments('519').map((e) => e.id), [1]);
    });

    test('κεφαλαία και τόνοι δεν μετρούν, ο ίδιος γραπτός προηγείται', () {
      expect(lookup.findEquipmentByCode('τρόpc03')?.id, 2);
      expect(lookup.findEquipmentByCode('PC7')?.id, 4);
      expect(lookup.findEquipmentByCode('pc7')?.id, 3);
    });

    test('κενό ή διαγραμμένο: κανένα', () {
      expect(lookup.findEquipmentByCode('  '), isNull);
      expect(lookup.findEquipmentByCode('777'), isNull);
    });
  });

  group('«ποιο τμήμα είναι αυτό;» — μόνο ακριβές όνομα', () {
    setUp(
      () => _inject(
        departments: [
          DepartmentModel(id: 1, name: 'Γραμματεία ΤΕΠ'),
          DepartmentModel(id: 2, name: 'ΤΕΠ Χειρουργικής'),
          DepartmentModel(id: 3, name: 'Χειρουργική'),
          DepartmentModel(id: 4, name: 'Παλιό', isDeleted: true),
        ],
      ),
    );

    int? found(String name) =>
        LookupService.instance.findDepartmentByName(name)?.id;

    test('το όνομα που περιέχεται σε άλλο βρίσκει το δικό του τμήμα', () {
      expect(found('Χειρουργική'), 3);
      expect(found('ΤΕΠ Χειρουργικής'), 2);
    });

    test('κεφαλαία, τόνοι και κενά δεν μετρούν', () {
      expect(found('  ΧΕΙΡΟΥΡΓΙΚΗ '), 3);
      expect(found('τεπ   χειρουργικησ'), 2);
    });

    test('μισό όνομα, κενό και διαγραμμένο δεν είναι τμήμα', () {
      expect(found('ΤΕΠ'), isNull);
      expect(found('Χειρουργ'), isNull);
      expect(found('   '), isNull);
      expect(found('Παλιό'), isNull);
    });

    test('τα σύμβολα ανήκουν στο όνομα: άλλο «ΤΕΠ-Χειρουργικής»', () {
      expect(found('ΤΕΠΧειρουργικής'), isNull);
      expect(found('Χειρουργική.'), isNull);
    });

    test('η αναζήτηση συνεχίζει να βρίσκει με μισό όνομα', () {
      expect(LookupService.instance.searchDepartments('ΤΕΠ').map((d) => d.id), [
        1,
        2,
      ]);
    });
  });
}
