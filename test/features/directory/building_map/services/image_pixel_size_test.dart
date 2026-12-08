import 'dart:typed_data';

import 'package:call_logger/features/directory/building_map/services/image_pixel_size.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  testWidgets('μετρά πλάτος και ύψος της εικόνας σε pixels', (tester) async {
    final png = Uint8List.fromList(
      img.encodePng(img.Image(width: 37, height: 21)),
    );

    final size = await tester.runAsync(() => measureImagePixelSize(png));

    expect(size, const Size(37, 21));
  });

  testWidgets('εικόνα που δεν διαβάζεται δίνει σφάλμα, όχι κρέμασμα', (
    tester,
  ) async {
    final garbage = Uint8List.fromList(List<int>.filled(64, 7));

    Object? error;
    await tester.runAsync(() async {
      try {
        await measureImagePixelSize(garbage);
      } catch (e) {
        error = e;
      }
    });

    expect(error, isNotNull);
  });
}
