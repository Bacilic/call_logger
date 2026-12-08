// Προειδοποίηση «τα αντίγραφα μπαίνουν στον ίδιο φάκελο με τη βάση»: πρέπει
// να φαίνεται όπως κι αν είναι γραμμένη η διαδρομή.
//
//   flutter test test/features/database/utils/backup_destination_location_warnings_test.dart

@TestOn('windows')
library;

import 'package:call_logger/features/database/utils/backup_destination_location_warnings.dart';
import 'package:flutter_test/flutter_test.dart';

bool _colocated(String db, String dest) =>
    BackupDestinationLocationWarnings.colocatedWithDatabase(
      databaseFilePath: db,
      destinationDirectory: dest,
    );

void main() {
  const db = r'\\SRV\Share\Βάση\hospital.db';

  test('ίδιος δικτυακός φάκελος γραμμένος με κανονικές καθέτους', () {
    expect(_colocated(db, '//SRV/Share/Βάση'), isTrue);
  });

  test('υποφάκελος του φακέλου της βάσης, με κανονικές καθέτους', () {
    expect(_colocated(db, '//srv/share/Βάση/Αντίγραφα'), isTrue);
  });

  test('ίδιος φάκελος με διαφορετικά πεζά/κεφαλαία και τελική κάθετο', () {
    expect(_colocated(r'C:\Data\hospital.db', r'c:\data\'), isTrue);
  });

  test('φάκελος με όνομα που απλώς αρχίζει όπως ο φάκελος της βάσης', () {
    expect(_colocated(r'C:\Data\hospital.db', r'C:\Data2'), isFalse);
  });

  test('άλλος δικτυακός φάκελος', () {
    expect(_colocated(db, '//SRV/Share/Αντίγραφα'), isFalse);
  });

  test('βάση στη ρίζα του δίσκου, αντίγραφα σε υποφάκελο', () {
    expect(_colocated(r'C:\hospital.db', r'C:\Backups'), isTrue);
  });
}
