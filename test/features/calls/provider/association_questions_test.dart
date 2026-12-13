// Το «+» της φόρμας κλήσης: τι απογίνονται τα τηλέφωνα του καλούντα όταν
// αλλάζει τμήμα.
//
// Ο κανόνας: ένα τετραψήφιο εσωτερικό του κέντρου μας δεν ακολουθεί ποτέ
// άνθρωπο σε εταιρεία ή εξωτερική μονάδα — ούτε όταν ο καλών δεν είχε τμήμα
// (η καρτέλα υπαλλήλου ρωτά και τότε), ούτε όταν η οθόνη έκλεισε στο
// ενδιάμεσο και δεν υπάρχει ποιον να ρωτήσουμε.
//
// Ολόκληρο αρχείο (από ρίζα έργου):
//   flutter test test/features/calls/provider/association_questions_test.dart

import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/models/user_model.dart';
import 'package:call_logger/features/calls/provider/association_questions.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/directory/models/catalog_validation_rules.dart';
import 'package:call_logger/features/directory/models/department_kind.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:call_logger/features/directory/providers/catalog_validation_provider.dart';
import 'package:call_logger/features/directory/services/phone_transfer_split.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const int _kCardiologyId = 10;
const int _kDataMedId = 70;

final _questionsProvider = Provider((ref) => AssociationQuestions(ref));

void main() {
  late ProviderContainer container;

  Future<AssociationQuestions> setUpQuestions(UserModel caller) async {
    final service = LookupService.forTest();
    service.injectInMemoryCatalogForTests(
      users: [caller],
      equipment: const [],
      departmentRows: [
        DepartmentModel(id: _kCardiologyId, name: 'Καρδιολογική'),
        DepartmentModel(
          id: _kDataMedId,
          name: 'DataMed',
          kind: DepartmentKind.company,
        ),
      ],
    );
    container = ProviderContainer(
      overrides: [
        lookupServiceProvider.overrideWith(
          (ref) async => LookupLoadResult(service: service),
        ),
        catalogValidationRulesProvider.overrideWith(
          (ref) async => const CatalogValidationRules(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(lookupServiceProvider.future);
    await container.read(catalogValidationRulesProvider.future);
    return container.read(_questionsProvider);
  }

  group('Εσωτερικό του κέντρου μας, καλών που πάει στην DataMed', () {
    test('καλών χωρίς τμήμα: το 2534 δεν τον ακολουθεί', () async {
      final questions = await setUpQuestions(
        UserModel(
          id: 1,
          firstName: 'Νίκος',
          lastName: 'Ζαχαρίου',
          phones: ['2534'],
        ),
      );

      final answer = await questions.confirmAssetsOnDepartmentChange(
        context: null,
        caller: container
            .read(lookupServiceProvider)
            .value!
            .service
            .findUserById(1)!,
        targetDepartmentId: _kDataMedId,
        fallbackTargetDepartmentName: 'DataMed',
      );

      expect(answer, isNotNull);
      expect(answer!.phones, {
        '2534',
      }, reason: 'το εσωτερικό μένει πίσω, όπως και από την καρτέλα υπαλλήλου');
    });

    test('καλών με τμήμα, χωρίς οθόνη για ερώτηση: το 2534 μένει', () async {
      final questions = await setUpQuestions(
        UserModel(
          id: 1,
          firstName: 'Νίκος',
          lastName: 'Ζαχαρίου',
          departmentId: _kCardiologyId,
          phones: ['2534'],
        ),
      );

      final answer = await questions.confirmAssetsOnDepartmentChange(
        context: null,
        caller: container
            .read(lookupServiceProvider)
            .value!
            .service
            .findUserById(1)!,
        targetDepartmentId: _kDataMedId,
        fallbackTargetDepartmentName: 'DataMed',
      );

      expect(
        answer!.phones,
        {'2534'},
        reason:
            'οι προεπιλογές «όλα ακολουθούν» δεν παρακάμπτουν τον κανόνα '
            'του εσωτερικού',
      );
    });

    test('εξωτερικός αριθμός ακολουθεί κανονικά', () async {
      final questions = await setUpQuestions(
        UserModel(
          id: 1,
          firstName: 'Νίκος',
          lastName: 'Ζαχαρίου',
          departmentId: _kCardiologyId,
          phones: ['2108056700'],
        ),
      );

      final answer = await questions.confirmAssetsOnDepartmentChange(
        context: null,
        caller: container
            .read(lookupServiceProvider)
            .value!
            .service
            .findUserById(1)!,
        targetDepartmentId: _kDataMedId,
        fallbackTargetDepartmentName: 'DataMed',
      );

      expect(answer!.phones, isEmpty);
    });
  });

  // Σενάριο 04/12: ο Δαμωράκης της DataMed καλεί από το 2534 μιας κλινικής.
  // Το «+» δεν δίνει το εσωτερικό στην εταιρεία — ούτε με ερώτηση (απόφαση
  // 12/12/2026) — και το λέει ονομαστικά.
  group('Το «+» δεν συνδέει εσωτερικό με καλούντα εταιρείας', () {
    final damorakis = UserModel(
      id: 1,
      firstName: 'Αντώνης',
      lastName: 'Δαμωράκης',
      departmentId: _kDataMedId,
    );

    test('νέο 2534 σε καλούντα της DataMed: δεν συνδέεται', () async {
      final questions = await setUpQuestions(damorakis);

      final answer = await questions.askPhoneAssociation(
        context: null,
        phone: '2534',
        targetDepartmentId: _kDataMedId,
        editingUserId: 1,
        userDisplayName: 'Αντώνης Δαμωράκης',
        targetDepartmentName: 'DataMed',
      );

      expect(answer.cancelled, isFalse, reason: 'τα υπόλοιπα του «+» γίνονται');
      expect(answer.phone, isNull);
      expect(answer.keptOffInternalPhone, '2534');
    });

    test('ίδιος αριθμός σε τμήμα του νοσοκομείου: συνδέεται', () async {
      final questions = await setUpQuestions(damorakis);

      final answer = await questions.askPhoneAssociation(
        context: null,
        phone: '2534',
        targetDepartmentId: _kCardiologyId,
        editingUserId: 1,
        userDisplayName: 'Αντώνης Δαμωράκης',
        targetDepartmentName: 'Καρδιολογική',
      );

      expect(answer.phone, '2534');
      expect(answer.keptOffInternalPhone, isNull);
    });

    test('εξωτερικός αριθμός της εταιρείας: συνδέεται κανονικά', () async {
      final questions = await setUpQuestions(damorakis);

      final answer = await questions.askPhoneAssociation(
        context: null,
        phone: '2108056700',
        targetDepartmentId: _kDataMedId,
        editingUserId: 1,
        userDisplayName: 'Αντώνης Δαμωράκης',
        targetDepartmentName: 'DataMed',
      );

      expect(answer.phone, '2108056700');
      expect(answer.keptOffInternalPhone, isNull);
    });

    test('μετακίνηση σε νέο τμήμα του νοσοκομείου: συνδέεται', () async {
      final questions = await setUpQuestions(damorakis);

      final answer = await questions.askPhoneAssociation(
        context: null,
        phone: '2534',
        // Το νέο τμήμα δεν έχει ακόμη id: η ερώτηση σύγκρουσης λογαριάζει το
        // σημερινό, αλλά ο καλών καταλήγει σε τμήμα του νοσοκομείου.
        targetDepartmentId: _kDataMedId,
        destinationIsNewDepartment: true,
        editingUserId: 1,
        userDisplayName: 'Αντώνης Δαμωράκης',
        targetDepartmentName: 'Κλινική Χ',
      );

      expect(answer.phone, '2534');
    });

    test('το μήνυμα λέει αριθμό, καλούντα και τμήμα', () {
      expect(
        internalPhoneNotLinkedMessage(
          phone: '2534',
          callerName: 'Αντώνης Δαμωράκης',
          departmentName: 'DataMed',
        ),
        allOf(contains('2534'), contains('Δαμωράκης'), contains('DataMed')),
      );
    });
  });

  test(
    'καλών χωρίς τμήμα σε τμήμα του νοσοκομείου: αθόρυβα, όπως πριν',
    () async {
      final questions = await setUpQuestions(
        UserModel(
          id: 1,
          firstName: 'Νίκος',
          lastName: 'Ζαχαρίου',
          phones: ['2534'],
        ),
      );

      final answer = await questions.confirmAssetsOnDepartmentChange(
        context: null,
        caller: container
            .read(lookupServiceProvider)
            .value!
            .service
            .findUserById(1)!,
        targetDepartmentId: _kCardiologyId,
        fallbackTargetDepartmentName: 'Καρδιολογική',
      );

      expect(answer!.phones, isEmpty);
    },
  );
}
