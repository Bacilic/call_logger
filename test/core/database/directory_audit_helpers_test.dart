import 'package:call_logger/core/database/directory_audit_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('buildAuditCallAssociationEntry', () {
    test('ενέργεια σκέτη «συσχέτιση από κλήση», μέρη στις λεπτομέρειες', () {
      final entry = buildAuditCallAssociationEntry(
        userPart: 'Γιάννης Παπαδόπουλος',
        departmentPart: 'Ιατρική Υπηρεσία',
        phonePart: '2346111101',
        equipmentPart: 'PC-100',
      );

      expect(entry.action, kAuditCallAssociationAction);
      expect(entry.action, isNot(contains(':')));
      expect(
        entry.detailsLine,
        'Γιάννης Παπαδόπουλος - Ιατρική Υπηρεσία - 2346111101 - PC-100',
      );
    });

    test('χωρίς μέρη: μόνο σταθερή ενέργεια, κενές λεπτομέρειες', () {
      final entry = buildAuditCallAssociationEntry();
      expect(entry.action, kAuditCallAssociationAction);
      expect(entry.detailsLine, isNull);
    });

    test('mergeAuditCallAssociationDetails προτάσσει μέρη με διαχωριστικό', () {
      expect(
        mergeAuditCallAssociationDetails(
          associationDetails: 'Όνομα - Τμήμα',
          existingDetails: 'updateAssociationsIfNeeded userId=5',
        ),
        'Όνομα - Τμήμα · updateAssociationsIfNeeded userId=5',
      );
    });
  });
}
