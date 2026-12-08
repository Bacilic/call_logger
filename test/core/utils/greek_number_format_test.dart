// Unit tests: δεκαδικοί και μεγέθη αρχείων με ελληνική υποδιαστολή.
//
//   flutter test test/core/utils/greek_number_format_test.dart

import 'package:call_logger/core/utils/greek_number_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatDecimalEl', () {
    test('υποδιαστολή με κόμμα', () {
      expect(formatDecimalEl(33.333, 1), '33,3');
      expect(formatDecimalEl(0, 2), '0,00');
    });

    test('χωρίς δεκαδικά δεν βάζει κόμμα', () {
      expect(formatDecimalEl(70.4, 0), '70');
    });
  });

  group('formatFileSizeEl', () {
    test('byte χωρίς δεκαδικά', () {
      expect(formatFileSizeEl(512), '512 B');
    });

    test('κάτω από 100 μονάδες: ένα δεκαδικό με κόμμα', () {
      expect(formatFileSizeEl(1536), '1,5 KB');
      expect(formatFileSizeEl((1.5 * 1024 * 1024).round()), '1,5 MB');
    });

    test('από 100 μονάδες και πάνω: ακέραιο', () {
      expect(formatFileSizeEl(850 * 1024), '850 KB');
      expect(formatFileSizeEl(150 * 1024 * 1024), '150 MB');
    });

    test('από 1 GB και πάνω γράφει GB, όχι χιλιάδες MB', () {
      expect(formatFileSizeEl(2 * 1024 * 1024 * 1024), '2,0 GB');
    });
  });
}
