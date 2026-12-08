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
