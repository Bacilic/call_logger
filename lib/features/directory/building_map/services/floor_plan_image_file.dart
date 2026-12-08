import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';

import '../../../../core/utils/file_picker_session.dart';
import '../../../../core/utils/picker_location_memory.dart';
import 'floor_plan_image_encoder.dart';

/// Ο φάκελος εικόνων του χάρτη: κοινός για τον χάρτη και τη «Σχεδίαση
/// χάρτη», ώστε όποια οθόνη κι αν ανοίξει τον επιλογέα να ξεκινά από εκεί που
/// σταμάτησε η άλλη.
const _imageFolderMemory = PickerLocationMemory('building_map_image');

/// Ανοίγει τον επιλογέα εικόνας κάτοψης στον τελευταίο φάκελο εικόνων του
/// χάρτη (όχι στην καθολική «τελευταία θέση» των Windows) και θυμάται τον
/// φάκελο μετά από επιτυχή επιλογή.
///
/// `null` σε ακύρωση, και όταν ο επιλογέας ήταν ήδη ανοιχτός: τότε το κλικ
/// απλώς τον έφερε μπροστά, δεν έγινε νέα επιλογή.
Future<String?> pickFloorPlanImagePath() async {
  final session = await FilePickerSession.run(() async {
    final picked = await FilePicker.pickFile(
      type: FileType.image,
      initialDirectory: await _imageFolderMemory.initialDirectory(),
    );
    final path = picked?.path;
    if (path == null) return null;
    await _imageFolderMemory.remember(path);
    return path;
  });
  if (session.refocusedExisting) return null;
  return session.value;
}

/// Διαβάζει την εικόνα του [path] και τη μετατρέπει στη μορφή της βάσης.
///
/// Η μετατροπή γίνεται σε δικό της νήμα: μια μεγάλη κάτοψη θέλει
/// δευτερόλεπτα, και η οθόνη δεν πρέπει να παγώσει όσο κρατά.
///
/// Πετά [FloorPlanImageUnreadable] για αρχείο που δεν είναι εικόνα και
/// [FileSystemException] για αρχείο που δεν διαβάζεται.
Future<FloorPlanEncodedImage> encodeFloorPlanImageFile(String path) async {
  final source = await File(path).readAsBytes();
  return Isolate.run(() => encodeFloorPlanImage(source));
}

/// Όπως το [encodeFloorPlanImageFile], αλλά αντί για εξαίρεση δίνει το μήνυμα
/// που βλέπει ο χρήστης: ακριβώς ένα από τα δύο είναι μη κενό.
Future<({FloorPlanEncodedImage? image, String? error})> loadFloorPlanImageFile(
  String path,
) async {
  try {
    return (image: await encodeFloorPlanImageFile(path), error: null);
  } on FloorPlanImageUnreadable catch (e) {
    return (image: null, error: e.toString());
  } on FileSystemException catch (e) {
    return (
      image: null,
      error: 'Η εικόνα δεν διαβάστηκε: ${e.osError?.message ?? e.message}',
    );
  }
}
