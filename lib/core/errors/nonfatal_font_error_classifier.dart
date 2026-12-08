/// Στενή ταξινόμηση αποτυχίας φόρτωσης γραμματοσειράς ως μη-θανάσιμου σφάλματος.
///
/// Πρέπει να παραμένει στενή: γενικό «unable to load asset» που δεν αφορά
/// αρχείο γραμματοσειράς (.ttf/.otf) ΔΕΝ θεωρείται μη-θανάσιμο
/// (π.χ. NativeAssetsManifest).
bool isNonFatalFontLoadError(Object error) {
  final message = error.toString().toLowerCase();
  return message.contains('unable to load asset') &&
      (message.contains('.ttf') || message.contains('.otf'));
}
