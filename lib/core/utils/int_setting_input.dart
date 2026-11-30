/// Η τιμή που γράφεται από πεδίο ακέραιας ρύθμισης, μετά τον κανόνα της
/// ρύθμισης ([normalize], π.χ. «το 900 γίνεται 60»).
///
/// `null` σημαίνει **καμία εγγραφή**: το πεδίο άδειασε ή δεν γράφει αριθμό, και
/// ξαναδείχνει ό,τι ίσχυε — όχι την προεπιλογή (απόφαση χρήστη 04/11/2026,
/// ίδια συμπεριφορά με τα άλλα πεδία ρυθμίσεων).
int? intSettingToStore(String text, int Function(int? value) normalize) {
  final parsed = int.tryParse(text.trim());
  if (parsed == null) return null;
  return normalize(parsed);
}
