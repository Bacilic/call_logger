// Η μετατροπή της εικόνας κάτοψης πριν αποθηκευτεί στη βάση.
//
//   flutter test test/features/directory/building_map/floor_plan_image_encoder_test.dart

import 'dart:typed_data';

import 'package:call_logger/features/directory/building_map/services/floor_plan_image_encoder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  Uint8List png(img.Image image) => img.encodePng(image);

  test(
    'κάτω από το όριο οι διαστάσεις δεν αλλάζουν και δεν βγαίνει μήνυμα',
    () {
      final source = img.Image(width: 37, height: 21);
      img.fill(source, color: img.ColorRgb8(120, 120, 120));

      final encoded = encodeFloorPlanImage(png(source));
      final out = img.decodeJpg(encoded.bytes)!;

      expect((out.width, out.height), (37, 21));
      expect(encoded.shrinkNote, isNull);
    },
  );

  test('πάνω από το όριο η μεγάλη πλευρά μικραίνει στο όριο, με τις ίδιες '
      'αναλογίες, και ο χρήστης μαθαίνει από πόσο σε πόσο', () {
    final source = img.Image(width: 50, height: kFloorPlanMaxSidePixels * 2);
    img.fill(source, color: img.ColorRgb8(120, 120, 120));

    final encoded = encodeFloorPlanImage(png(source));
    final out = img.decodeJpg(encoded.bytes)!;

    expect((out.width, out.height), (25, kFloorPlanMaxSidePixels));
    expect(
      encoded.shrinkNote,
      'Η κάτοψη μίκρυνε από 50×8.000 σε 25×4.000 εικονοστοιχεία, ώστε να '
      'μη βαραίνει τη βάση.',
    );
  });

  test('τα διάφανα σημεία γίνονται λευκά, όχι μαύρα', () {
    final source = img.Image(width: 8, height: 8, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(0, 0, 0, 0));

    final out = img.decodeJpg(encodeFloorPlanImage(png(source)).bytes)!;
    final pixel = out.getPixel(4, 4);

    expect(pixel.r, greaterThan(240));
    expect(pixel.g, greaterThan(240));
    expect(pixel.b, greaterThan(240));
  });

  test('αρχείο που δεν είναι εικόνα: σαφές σφάλμα', () {
    expect(
      () => encodeFloorPlanImage(Uint8List.fromList([1, 2, 3, 4])),
      throwsA(isA<FloorPlanImageUnreadable>()),
    );
  });
}
