// Εικονίδιο εργαλείου σύνδεσης: εικόνα που βρίσκεται ήδη στον φάκελο εικόνων
// δεν αντιγράφεται ξανά, όπως κι αν είναι γραμμένη η διαδρομή της.
//
//   flutter test test/core/services/portable_tool_image_storage_test.dart

@TestOn('windows')
library;

import 'dart:io';

import 'package:call_logger/core/services/portable_tool_image_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late String images;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tool_icons_');
    images = p.join(root.path, 'images');
    await Directory(images).create();
    await File(p.join(images, 'AnyDesk.png')).writeAsBytes([1, 2, 3]);
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  List<String> filesInImages() =>
      Directory(images).listSync().map((e) => p.basename(e.path)).toList()
        ..sort();

  test(
    'ίδιο αρχείο με διαφορετικά κεφαλαία: κανένα δεύτερο αντίγραφο',
    () async {
      final sameFileOtherCase = p.join(images, 'AnyDesk.png').toUpperCase();

      final stored = await PortableToolImageStorage.copyPickedIconToPortable(
        sameFileOtherCase,
        imagesDirectory: images,
      );

      expect(filesInImages(), ['AnyDesk.png']);
      expect(stored.toLowerCase(), 'images/anydesk.png');
    },
  );

  test('άλλο αρχείο με το ίδιο όνομα: αποθηκεύεται με νέο όνομα', () async {
    final elsewhere = p.join(root.path, 'AnyDesk.png');
    await File(elsewhere).writeAsBytes([9]);

    final stored = await PortableToolImageStorage.copyPickedIconToPortable(
      elsewhere,
      imagesDirectory: images,
    );

    expect(stored, 'images/AnyDesk_1.png');
    expect(filesInImages(), ['AnyDesk.png', 'AnyDesk_1.png']);
  });
}
