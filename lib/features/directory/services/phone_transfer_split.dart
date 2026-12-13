import '../models/catalog_validation_rules.dart';
import '../models/department_kind.dart';

/// Πώς χωρίζονται τα τηλέφωνα ενός υπαλλήλου όταν αλλάζει τμήμα.
///
/// **Δεν είναι όλα διαπραγματεύσιμα.** Ένα εσωτερικό του δικού μας κέντρου
/// είναι γραμμή καρφωμένη σε αυτό το κτίριο: δεν μπορεί να «ακολουθήσει» τον
/// άνθρωπο σε εταιρεία ή σε εξωτερική μονάδα, όπου χτυπούν δεκαψήφια. Η
/// ερώτηση «ακολουθούν ή μένουν;» έχει νόημα μόνο για τα υπόλοιπα.
///
/// Ίδια οικογένεια με τον εξοπλισμό που δεν ακολουθεί σε εταιρεία — το
/// συμβόλαιο είναι κοινό: **ό,τι ανήκει στο νοσοκομείο δεν ακολουθεί άνθρωπο
/// που φεύγει από το νοσοκομείο.** Το κριτήριο όμως είναι διαφορετικό: η
/// εξωτερική μονάδα κρατά δικά μας μηχανήματα, αλλά ποτέ δικό μας εσωτερικό.
///
/// Καθαρή κρίση: καμία πρόσβαση σε βάση, κανένα widget.
class PhoneTransferSplit {
  const PhoneTransferSplit({
    this.forcedToStay = const [],
    this.negotiable = const [],
  });

  /// Εσωτερικά που **μένουν πίσω ό,τι κι αν απαντηθεί** — ο προορισμός δεν
  /// μπορεί να τα κρατά.
  final List<String> forcedToStay;

  /// Τα τηλέφωνα για τα οποία η ερώτηση έχει νόημα.
  final List<String> negotiable;

  /// Υπάρχει λόγος να ανοίξει ο διάλογος;
  bool get asksAnything => negotiable.isNotEmpty;

  /// Υπάρχει κάτι να αναγγελθεί ως αναγκαστικό;
  bool get hasForced => forcedToStay.isNotEmpty;
}

/// Δέχεται τμήμα αυτού του Είδους **όλους** τους αριθμούς;
///
/// Το μοναδικό σημείο της απόφασης «πού επιτρέπεται να καταλήξει ένα
/// εσωτερικό»: ένα τετραψήφιο του κέντρου μας πηγαίνει μόνο σε τμήμα του
/// νοσοκομείου, κάθε άλλος αριθμός πηγαίνει παντού. Το ρωτούν όσοι
/// προσφέρουν προορισμούς για τηλέφωνα — ο επιλογέας μεταφοράς και η
/// διόρθωση ορφανού τηλεφώνου στον Έλεγχο ακεραιότητας.
bool departmentKindAcceptsPhones({
  required DepartmentKind kind,
  required Iterable<String> phones,
  required CatalogValidationRules rules,
}) {
  if (kind.canHoldHospitalInternalPhone) return true;
  return !phones.any(rules.looksLikeHospitalInternalPhone);
}

/// Χωρίζει τα τηλέφωνα σε «αναγκαστικά μένουν» και «ρωτιούνται».
///
/// Όταν ο προορισμός κρατά κανονικά εσωτερικά — δηλαδή είναι τμήμα του
/// νοσοκομείου — τίποτα δεν είναι αναγκαστικό και όλα ρωτιούνται, ακριβώς
/// όπως πριν.
PhoneTransferSplit splitPhonesForDepartmentChange({
  required Iterable<String> phones,
  required DepartmentKind targetKind,
  required CatalogValidationRules rules,
}) {
  final cleaned = [
    for (final p in phones)
      if (p.trim().isNotEmpty) p.trim(),
  ];
  if (targetKind.canHoldHospitalInternalPhone) {
    return PhoneTransferSplit(negotiable: cleaned);
  }

  final forced = <String>[];
  final negotiable = <String>[];
  for (final phone in cleaned) {
    if (rules.looksLikeHospitalInternalPhone(phone)) {
      forced.add(phone);
    } else {
      negotiable.add(phone);
    }
  }
  return PhoneTransferSplit(forcedToStay: forced, negotiable: negotiable);
}

/// Η γραμμή που αναγγέλλει τα αναγκαστικά — `null` όταν δεν υπάρχουν.
///
/// Λέγεται **πάντα**, ακόμη κι όταν δεν ανοίγει καθόλου ερώτηση: ο χρήστης δεν
/// πρέπει να ανακαλύψει αργότερα ότι ένα τηλέφωνο άλλαξε χέρια χωρίς να
/// ρωτηθεί. Απαριθμεί τους αριθμούς — σε τόσο λίγα, το «2 τηλέφωνα» θα έκρυβε
/// ακριβώς την πληροφορία που χρειάζεται.
String? forcedPhoneStayMessage({
  required PhoneTransferSplit split,
  required DepartmentKind targetKind,
  String? sourceDepartmentName,
}) {
  if (!split.hasForced) return null;

  final numbers = split.forcedToStay.join(', ');
  final single = split.forcedToStay.length == 1;
  final subject = single
      ? 'Το $numbers είναι εσωτερικό του νοσοκομείου και δεν ακολουθεί'
      : 'Τα $numbers είναι εσωτερικά του νοσοκομείου και δεν ακολουθούν';
  return '$subject ${targetKind.entityWhere} — '
      '${_whereItStays(sourceDepartmentName, single: single)}';
}

/// Η γραμμή του «+» της φόρμας κλήσης όταν ένα εσωτερικό δεν συνδέθηκε με
/// καλούντα εταιρείας ή εξωτερικής μονάδας.
///
/// Ο αριθμός λέγεται ονομαστικά: χωρίς τη γραμμή ο χρήστης θα νόμιζε ότι το
/// «+» τα πέρασε όλα.
String internalPhoneNotLinkedMessage({
  required String phone,
  required String callerName,
  String? departmentName,
}) {
  final department = (departmentName ?? '').trim();
  final who = department.isEmpty ? callerName : '$callerName ($department)';
  return '$who: το $phone είναι εσωτερικό του νοσοκομείου και δεν συνδέθηκε';
}

/// Ένα εσωτερικό του κέντρου μας σε τμήμα που παύει να είναι του νοσοκομείου.
class InternalPhoneLeavingHospital {
  const InternalPhoneLeavingHospital({
    required this.phone,
    required this.sharedByDepartment,
    this.holders = const {},
  });

  final String phone;

  /// Κοινόχρηστο του ίδιου του τμήματος.
  final bool sharedByDepartment;

  /// Υπάλληλοι **του τμήματος** που το έχουν: id → όνομα, με τη σειρά που
  /// δόθηκαν.
  final Map<int, String> holders;
}

/// Ποια εσωτερικά ρωτιούνται όταν ένα τμήμα αλλάζει Είδος.
///
/// Μόνο όταν το τμήμα **φεύγει** από το νοσοκομείο: από νοσοκομείο σε
/// εξωτερική μονάδα ή εταιρεία. Όποιος απλώς ξαναποθηκεύει μια εταιρεία δεν
/// ρωτιέται ξανά — η απόφαση «μένουν» παίρνεται μία φορά, τη στιγμή της
/// αλλαγής.
///
/// Πρώτα τα κοινόχρηστα του τμήματος, μετά όσα έχουν οι υπάλληλοί του. Κάθε
/// αριθμός ρωτιέται **μία** φορά, όσοι κι αν τον έχουν.
List<InternalPhoneLeavingHospital> findInternalPhonesLeavingHospital({
  required DepartmentKind fromKind,
  required DepartmentKind toKind,
  required Iterable<String> departmentPhones,
  required Iterable<({int userId, String name, Iterable<String> phones})>
  departmentUsers,
  required CatalogValidationRules rules,
}) {
  if (!fromKind.canHoldHospitalInternalPhone ||
      toKind.canHoldHospitalInternalPhone) {
    return const [];
  }
  final order = <String>[];
  final shared = <String>{};
  final holders = <String, Map<int, String>>{};
  void note(String raw) {
    final phone = raw.trim();
    if (phone.isEmpty || !rules.looksLikeHospitalInternalPhone(phone)) return;
    if (!holders.containsKey(phone)) {
      holders[phone] = {};
      order.add(phone);
    }
  }

  for (final raw in departmentPhones) {
    note(raw);
    final phone = raw.trim();
    if (holders.containsKey(phone)) shared.add(phone);
  }
  for (final user in departmentUsers) {
    for (final raw in user.phones) {
      note(raw);
      final phone = raw.trim();
      holders[phone]?[user.userId] = user.name;
    }
  }
  return [
    for (final phone in order)
      InternalPhoneLeavingHospital(
        phone: phone,
        sharedByDepartment: shared.contains(phone),
        holders: holders[phone]!,
      ),
  ];
}

/// «μένει στο τμήμα «Γραφείο Κίνησης»» ή, χωρίς όνομα, «μένει στο τμήμα που
/// αφήνει» — με το ρήμα να συμφωνεί με το πλήθος.
///
/// Το όνομα λείπει στη μαζική μεταφορά: οι επιλεγμένοι μπορεί να προέρχονται
/// από διαφορετικά τμήματα, και ένα όνομα θα ήταν ψέμα για τους μισούς.
String _whereItStays(String? sourceDepartmentName, {required bool single}) {
  final verb = single ? 'μένει' : 'μένουν';
  final name = sourceDepartmentName?.trim() ?? '';
  return name.isEmpty
      ? '$verb στο τμήμα που αφήνει'
      : '$verb στο τμήμα «$name»';
}
