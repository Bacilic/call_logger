import 'lansweeper_inventory_asset.dart';

/// Πού ζει ό,τι συγκρίνεται με την αναφορά.
enum LansweeperSubjectKind {
  equipment('Εξοπλισμός'),
  mapObject('Χάρτης');

  const LansweeperSubjectKind(this.label);

  final String label;
}

/// Το πεδίο που μπορεί να γράψει η διασταύρωση.
enum LansweeperField {
  assetId('Σελίδα Lansweeper (AssetID)'),
  ip('IP'),
  model('Μοντέλο');

  const LansweeperField(this.label);

  final String label;
}

/// Ένα κομμάτι εξοπλισμού ή μια συσκευή του χάρτη, όπως το βλέπει η σύγκριση.
class LansweeperCheckSubject {
  const LansweeperCheckSubject({
    required this.kind,
    required this.id,
    required this.label,
    required this.lansweeperName,
    this.assetId,
    this.ip,
    this.model,
    this.outsideHospital = false,
  });

  final LansweeperSubjectKind kind;
  final int id;

  /// Πώς φαίνεται στη λίστα (κωδικός εξοπλισμού ή «όνομα · όροφος»).
  final String label;

  /// Το όνομα με το οποίο ψάχνεται στο Lansweeper. `null` = δεν ψάχνεται.
  final String? lansweeperName;
  final int? assetId;

  /// Μόνο για τις συσκευές του χάρτη· ο εξοπλισμός δεν έχει IP ή μοντέλο.
  final String? ip;
  final String? model;

  /// Εξοπλισμός εταιρείας ή εξωτερικής μονάδας. Αν λείπει από την αναφορά
  /// δεν είναι εύρημα (απόφαση Διευθυντή 08/12/2026)· αν υπάρχει, ελέγχεται
  /// κανονικά.
  final bool outsideHospital;

  bool get hasNetworkFields => kind == LansweeperSubjectKind.mapObject;
}

/// Μία αλλαγή προς εγγραφή — με την τιμή που **είδε** ο χρήστης.
///
/// Αν στο μεταξύ άλλος σταθμός άλλαξε το πεδίο, η εγγραφή παραλείπεται: η
/// απόφαση πάρθηκε πάνω σε τιμή που δεν ισχύει πια.
class LansweeperFieldChange {
  const LansweeperFieldChange({
    required this.kind,
    required this.subjectId,
    required this.field,
    required this.expected,
    required this.value,
  });

  final LansweeperSubjectKind kind;
  final int subjectId;
  final LansweeperField field;

  /// Η τιμή που φαινόταν (`int` για τον αριθμό, κείμενο για IP/μοντέλο,
  /// `null` για κενό).
  final Object? expected;
  final Object value;
}

/// Τι βρήκε η σύγκριση για ένα πεδίο ενός αντικειμένου.
enum LansweeperFindingKind {
  /// Ο αριθμός που έχει γραφτεί δεν υπάρχει στο Lansweeper.
  assetIdNotInReport(LansweeperFindingGroup.decision),

  /// Ο αριθμός υπάρχει, αλλά ανήκει σε συσκευή με άλλο όνομα.
  assetIdOtherName(LansweeperFindingGroup.decision),

  /// Το όνομα υπάρχει πολλές φορές στο Lansweeper — διαλέγει ο χρήστης.
  ambiguousName(LansweeperFindingGroup.decision),

  /// Η IP διαφέρει από της αναφοράς.
  ipDiffers(LansweeperFindingGroup.decision),

  /// Το μοντέλο διαφέρει από της αναφοράς.
  modelDiffers(LansweeperFindingGroup.decision),

  /// Κενός αριθμός, με μοναδικό ταίρι στην αναφορά.
  assetIdToFill(LansweeperFindingGroup.fill),

  /// Κενή IP, με τιμή στην αναφορά.
  ipToFill(LansweeperFindingGroup.fill),

  /// Κενό μοντέλο, με τιμή στην αναφορά.
  modelToFill(LansweeperFindingGroup.fill),

  /// Το όνομα δεν υπάρχει στο Lansweeper. «Άγνωστο», όχι λάθος: μπορεί να
  /// είναι νεότερο από την αναφορά.
  unknownName(LansweeperFindingGroup.unknown);

  const LansweeperFindingKind(this.group);

  final LansweeperFindingGroup group;
}

/// Οι λίστες της οθόνης. Το [kept] δεν βγαίνει από τη σύγκριση: είναι μια
/// διαφορά του [decision] όπου ο χρήστης κράτησε τη δική του τιμή.
enum LansweeperFindingGroup { decision, fill, unknown, kept }

/// Μια απόφαση «κράτα τη δική μου τιμή» για ένα πεδίο ενός αντικειμένου.
///
/// Ισχύει όσο **και οι δύο** τιμές μένουν ίδιες: η δική μας ([keptValue]) και
/// του Lansweeper ([lansweeperValue]). Αν αλλάξει η μία, η διαφορά ξαναζητά
/// απόφαση.
class LansweeperKeptValue {
  const LansweeperKeptValue({
    required this.kind,
    required this.subjectId,
    required this.field,
    required this.keptValue,
    required this.lansweeperValue,
  });

  final LansweeperSubjectKind kind;
  final int subjectId;
  final LansweeperField field;
  final String keptValue;
  final String lansweeperValue;
}

/// Ένα εύρημα της σύγκρισης.
class LansweeperFinding {
  const LansweeperFinding({
    required this.kind,
    required this.subject,
    this.reportAsset,
    this.candidates = const [],
    this.proposal,
    this.kept = false,
  });

  final LansweeperFindingKind kind;
  final LansweeperCheckSubject subject;

  /// Η συσκευή της αναφοράς που αφορά το εύρημα (π.χ. ο κάτοχος του αριθμού
  /// ή το ταίρι του ονόματος).
  final LansweeperInventoryAsset? reportAsset;

  /// Για το [LansweeperFindingKind.ambiguousName]: οι συσκευές με το ίδιο όνομα.
  final List<LansweeperInventoryAsset> candidates;

  /// Η αλλαγή που προτείνεται. `null` = μόνο ενημέρωση.
  final LansweeperFieldChange? proposal;

  /// Ο χρήστης έχει κρατήσει τη δική του τιμή σε αυτή ακριβώς τη διαφορά.
  final bool kept;

  /// Η λίστα όπου φαίνεται.
  LansweeperFindingGroup get group =>
      kept ? LansweeperFindingGroup.kept : kind.group;

  LansweeperFinding asKept() => LansweeperFinding(
    kind: kind,
    subject: subject,
    reportAsset: reportAsset,
    candidates: candidates,
    proposal: proposal,
    kept: true,
  );
}
