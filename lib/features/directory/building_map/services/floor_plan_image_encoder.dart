import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Ποιότητα JPEG των κατόψεων (απόφαση Διευθυντή 17/10/2026).
///
/// Μετρημένο στις 7 κατόψεις του σπιτιού: 8,5 MB σε PNG → 0,85 MB, χωρίς ορατή
/// διαφορά σε διπλή μεγέθυνση. Η WebP ίδιας ποιότητας θα έβγαινε μικρότερη,
/// αλλά η βιβλιοθήκη εικόνων γράφει WebP μόνο χωρίς απώλειες (5,1 MB).
const int kFloorPlanJpegQuality = 85;

/// Η μεγάλη πλευρά μιας κάτοψης στη βάση, σε εικονοστοιχεία (απόφαση
/// Διευθυντή 17/11/2026). Οι σημερινές κατόψεις είναι γύρω στα 1.000· η
/// εκτύπωση δεν αξιοποιεί πάνω από 3.500. Μια σαρωμένη σε υψηλή ανάλυση θα
/// βάραινε το αρχείο της βάσης για όλους τους σταθμούς.
const int kFloorPlanMaxSidePixels = 4000;

/// Η κάτοψη όπως αποθηκεύεται, μαζί με το αν χρειάστηκε σμίκρυνση.
class FloorPlanEncodedImage {
  const FloorPlanEncodedImage({
    required this.bytes,
    required this.originalWidth,
    required this.originalHeight,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int originalWidth;
  final int originalHeight;
  final int width;
  final int height;

  bool get shrunk => width != originalWidth || height != originalHeight;

  /// Το μήνυμα προς τον χρήστη όταν η κάτοψη μίκρυνε· `null` αλλιώς.
  String? get shrinkNote => shrunk
      ? 'Η κάτοψη μίκρυνε από ${_pixels(originalWidth, originalHeight)} σε '
            '${_pixels(width, height)} εικονοστοιχεία, ώστε να μη βαραίνει '
            'τη βάση.'
      : null;

  static String _pixels(int w, int h) => '${_grouped(w)}×${_grouped(h)}';

  /// «9933» → «9.933».
  static String _grouped(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}.',
  );
}

/// Η εικόνα που διάλεξε ο χρήστης δεν διαβάζεται ως εικόνα.
class FloorPlanImageUnreadable implements Exception {
  const FloorPlanImageUnreadable();

  @override
  String toString() => 'Το αρχείο δεν αναγνωρίστηκε ως εικόνα.';
}

/// Μετατρέπει την εικόνα που διάλεξε ο χρήστης στη μορφή που αποθηκεύεται.
///
/// **Οι διαστάσεις μένουν ως έχουν ως το [kFloorPlanMaxSidePixels]** στη
/// μεγάλη πλευρά· πάνω από αυτό η εικόνα μικραίνει με τις ίδιες αναλογίες.
/// Οι θέσεις των τμημάτων στον χάρτη γράφονται ως ποσοστό του πλάτους/ύψους
/// της εικόνας, άρα δεν επηρεάζονται.
///
/// **Η διαφάνεια γεμίζει λευκό.** Το JPEG δεν κρατά διαφάνεια· χωρίς το
/// γέμισμα τα διάφανα σημεία θα έβγαιναν μαύρα.
///
/// Καθαρή συνάρτηση, για να τρέχει σε δικό της νήμα (`Isolate.run`): η
/// μετατροπή μιας μεγάλης εικόνας κρατά δευτερόλεπτα.
FloorPlanEncodedImage encodeFloorPlanImage(Uint8List source) {
  final img.Image? decoded;
  try {
    decoded = img.decodeImage(source);
  } catch (_) {
    // Η βιβλιοθήκη πετά ό,τι τύχει (π.χ. RangeError) σε κομμένο ή ξένο
    // αρχείο· ο χρήστης χρειάζεται ένα μήνυμα, όχι το εσωτερικό σφάλμα.
    throw const FloorPlanImageUnreadable();
  }
  if (decoded == null) throw const FloorPlanImageUnreadable();

  var opaque = decoded;
  if (decoded.hasAlpha) {
    opaque = img.Image(
      width: decoded.width,
      height: decoded.height,
      numChannels: 3,
    );
    img.fill(opaque, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(opaque, decoded);
  }
  final longest = opaque.width > opaque.height ? opaque.width : opaque.height;
  if (longest > kFloorPlanMaxSidePixels) {
    final landscape = opaque.width >= opaque.height;
    opaque = img.copyResize(
      opaque,
      width: landscape ? kFloorPlanMaxSidePixels : null,
      height: landscape ? null : kFloorPlanMaxSidePixels,
      interpolation: img.Interpolation.average,
    );
  }
  return FloorPlanEncodedImage(
    bytes: img.encodeJpg(opaque, quality: kFloorPlanJpegQuality),
    originalWidth: decoded.width,
    originalHeight: decoded.height,
    width: opaque.width,
    height: opaque.height,
  );
}
