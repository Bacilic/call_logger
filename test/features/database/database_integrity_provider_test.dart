// Έλεγχος: μια επιδιόρθωση του «Ελέγχου ακεραιότητας» αλλάζει τον Κατάλογο,
// άρα ο κατάλογος αναζήτησης της οθόνης Κλήσεων οφείλει να δει τη νέα εικόνα —
// όπως μετά από κάθε άλλη αλλαγή του Καταλόγου.
//
//   flutter test test/features/database/database_integrity_provider_test.dart

import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/database/models/database_integrity_finding.dart';
import 'package:call_logger/features/database/models/integrity_fix_models.dart';
import 'package:call_logger/features/database/providers/database_integrity_provider.dart';
import 'package:call_logger/features/database/services/database_integrity_fix_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/association_two_step_runner.dart';
import '../../test_setup.dart';

/// Υπηρεσία που «διορθώνει» χωρίς να αγγίξει τη βάση — για τη μαζική ροή,
/// όπου μας ενδιαφέρει μόνο τι ανανεώνεται μετά την επιτυχία.
class _AlwaysSucceedsFixService extends DatabaseIntegrityFixService {
  @override
  Future<IntegrityBulkFixResult> applyBulkFix(
    List<DatabaseIntegrityFinding> findings,
  ) async => IntegrityBulkFixResult(
    results: [for (final _ in findings) const IntegrityFixSuccess()],
    findings: findings,
  );
}

DatabaseIntegrityFinding _orphanPhoneFinding(int phoneId) =>
    DatabaseIntegrityFinding(
      severity: IntegritySeverity.warning,
      category: IntegrityCategory.values.first,
      checkType: IntegrityCheckType.orphanPhone,
      title: 'Ορφανό τηλέφωνο',
      description: '2534',
      affectedId: phoneId,
      affectedEntity: 'phones',
      context: {'phone_id': phoneId},
    );

void main() {
  registerCallLoggerIsolatedDatabaseHooks();

  setUp(() async {
    await AssociationTwoStepRunner.resetCatalog();
    activateTestOperator('Tester Integrity Provider');
  });

  test('σύνδεση ορφανού τηλεφώνου με τμήμα: ο κατάλογος αναζήτησης το βλέπει αμέσως', () async {
    final db = await DatabaseHelper.instance.database;
    final deptId = await db.insert('departments', {
      'name': 'Αιματολογικό',
      'name_key': 'αιματολογικο',
      'is_deleted': 0,
    });
    final phoneId = await db.insert('phones', {'number': '2534'});

    final container = ProviderContainer(
      overrides: callLoggerTestProviderOverrides(),
    );
    addTearDown(container.dispose);
    await container.read(lookupServiceProvider.future);
    expect(
      LookupService.instance.getPhonesByDepartment(deptId),
      isNot(contains('2534')),
    );

    final result = await container
        .read(databaseIntegrityProvider.notifier)
        .applyFix(
          _orphanPhoneFinding(phoneId),
          IntegrityFixLinkPhoneToDepartment(deptId),
        );

    expect(result.success, isTrue);
    expect(
      LookupService.instance.getPhonesByDepartment(deptId),
      contains('2534'),
      reason:
          'η φόρμα κλήσης πρέπει να βρει το 2534 στο Αιματολογικό χωρίς '
          'να περιμένει άλλη ανανέωση του καταλόγου',
    );
  });

  test('μαζική επιδιόρθωση: ο κατάλογος αναζήτησης ξαναφορτώνεται', () async {
    final container = ProviderContainer(
      overrides: [
        ...callLoggerTestProviderOverrides(),
        databaseIntegrityFixServiceProvider.overrideWithValue(
          _AlwaysSucceedsFixService(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final before = await container.read(lookupServiceProvider.future);

    await container.read(databaseIntegrityProvider.notifier).applyBulkFix(
      IntegrityCheckType.orphanPhone,
      [_orphanPhoneFinding(1), _orphanPhoneFinding(2)],
    );

    final after = await container.read(lookupServiceProvider.future);
    expect(identical(before, after), isFalse);
  });
}
