import 'package:call_logger/core/errors/nonfatal_font_error_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isNonFatalFontLoadError', () {
    test('Περίπτωση Α: Unable to load Inter-Regular.ttf → true', () {
      final error = Exception(
        'Unable to load asset: "assets/fonts/Inter-Regular.ttf".',
      );

      expect(isNonFatalFontLoadError(error), isTrue);
    });

    test('Περίπτωση Β: Unable to load NativeAssetsManifest.json χωρίς font → false', () {
      final error = StateError(
        'Unable to load asset: NativeAssetsManifest.json',
      );

      expect(isNonFatalFontLoadError(error), isFalse);
    });

    test('Περίπτωση Γ: άσχετο StateError → false', () {
      final error = StateError('No element');

      expect(isNonFatalFontLoadError(error), isFalse);
    });
  });
}
