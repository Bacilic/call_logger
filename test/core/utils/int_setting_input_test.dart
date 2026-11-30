// Πεδίο ακέραιας ρύθμισης («Παλιά βάση», «Μαζική διαγραφή»): το άδειο πεδίο
// δεν γράφει την προεπιλογή — ξαναδείχνει ό,τι ίσχυε.
//
//   flutter test test/core/utils/int_setting_input_test.dart

import 'package:call_logger/core/config/mass_deletion_percent.dart';
import 'package:call_logger/core/database/database_staleness.dart';
import 'package:call_logger/core/utils/int_setting_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('άδειο πεδίο: καμία εγγραφή, όχι η προεπιλογή', () {
    expect(intSettingToStore('', normalizeDatabaseStalenessDays), isNull);
    expect(intSettingToStore('   ', normalizeMassDeletionPercent), isNull);
  });

  test('αριθμός: γράφεται μετά τον κανόνα της ρύθμισης', () {
    expect(intSettingToStore(' 30 ', normalizeDatabaseStalenessDays), 30);
    expect(
      intSettingToStore('900', normalizeDatabaseStalenessDays),
      normalizeDatabaseStalenessDays(900),
    );
    expect(intSettingToStore('70', normalizeMassDeletionPercent), 70);
  });
}
