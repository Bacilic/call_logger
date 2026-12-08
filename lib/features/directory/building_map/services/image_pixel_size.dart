import 'dart:typed_data';
import 'dart:ui' as ui;

/// Μετρά πλάτος και ύψος μιας εικόνας από τα bytes της, σε pixels.
///
/// Αποκωδικοποιεί το πρώτο καρέ μόνο για να το μετρήσει, και αποδεσμεύει
/// **και** την εικόνα **και** τον αποκωδικοποιητή — και όταν η αποκωδικοποίηση
/// αποτύχει στη μέση. Αλλιώς ο αποκωδικοποιητής κρατά μνήμη ανάλογη με την
/// κάτοψη ώσπου να περάσει ο συλλέκτης απορριμμάτων.
///
/// Για εικόνα που δεν διαβάζεται πετά την εξαίρεση της αποκωδικοποίησης· ο
/// καλών αποφασίζει τι σημαίνει «χωρίς μέγεθος».
Future<ui.Size> measureImagePixelSize(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      return ui.Size(image.width.toDouble(), image.height.toDouble());
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
