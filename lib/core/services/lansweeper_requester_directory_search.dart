import '../../features/calls/models/user_model.dart';
import '../../features/directory/models/department_kind.dart';
import '../../features/directory/models/department_model.dart';
import '../utils/search_text_normalizer.dart';
import 'lansweeper_department_accounts.dart';
import 'lookup_service.dart';

/// Ένας λογαριασμός που βρέθηκε στην αναζήτηση «Χρέωση σε…».
class LansweeperDirectoryMatch {
  const LansweeperDirectoryMatch({
    required this.username,
    required this.label,
    required this.departmentName,
    required this.isPerson,
  });

  /// Ό,τι φεύγει στο Lansweeper.
  final String username;

  /// Πώς τον αναγνωρίζει ο χρήστης: «Ψαρρά Ελένη» ή η ετικέτα του κοινού
  /// λογαριασμού («Υπάλληλος Διοίκησης #1»).
  final String label;

  final String departmentName;

  /// `true` = υπάλληλος· `false` = κοινός λογαριασμός τμήματος.
  final bool isPerson;

  /// Η γραμμή της λίστας αποτελεσμάτων.
  String get displayText {
    final name = label.isEmpty ? username : label;
    final department = departmentName.trim();
    return department.isEmpty ? name : '$name · $department';
  }
}

/// Πόσα αποτελέσματα δείχνει η λίστα: όποιος δεν βρίσκει τον άνθρωπό του στα
/// πρώτα, γράφει ένα γράμμα ακόμη — μια μακριά λίστα δεν τον βοηθά.
const int kLansweeperDirectorySearchLimit = 10;

/// Αναζήτηση αιτούντα σε **όλο** τον Κατάλογο, για τα tickets που αλλιώς θα
/// έφευγαν χωρίς αιτούντα — π.χ. εργασία για λογαριασμό εξωτερικής εταιρείας,
/// που χρεώνεται σε κάποιον του νοσοκομείου.
///
/// Επιστρέφει **μόνο** όσους μπορεί να δεχτεί το Lansweeper: υπαλλήλους με
/// δικό τους αναγνωριστικό και κοινούς λογαριασμούς τμημάτων. Έξω μένουν οι
/// διαγραμμένοι και ό,τι ανήκει σε εξωτερική εταιρεία ή μονάδα — ο ίδιος
/// κανόνας με τον αυτόματο αιτούντα.
///
/// Η λέξη ταιριάζει με το όνομα (με ή χωρίς τόνους), το ψευδώνυμο, το τμήμα,
/// το αναγνωριστικό, και με το όνομα γραμμένο με λατινικούς: το «psar» βρίσκει
/// την Ψαρρά ακόμη κι αν το αναγνωριστικό της δεν της μοιάζει.
List<LansweeperDirectoryMatch> searchLansweeperRequesterDirectory({
  required String query,
  required Iterable<UserModel> users,
  required Iterable<DepartmentModel> departments,
  int limit = kLansweeperDirectorySearchLimit,
}) {
  final normalizedQuery = SearchTextNormalizer.normalizeForSearch(query);
  if (normalizedQuery.isEmpty) return const [];

  final departmentById = <int, DepartmentModel>{
    for (final department in departments)
      if (department.id != null) department.id!: department,
  };

  final matches = <LansweeperDirectoryMatch>[];
  final seen = <String>{};

  bool matchesQuery(List<String> parts) {
    final haystack = SearchTextNormalizer.normalizeForSearch(
      [...parts, ...parts.map(greekToLatinForSearch)].join(' '),
    );
    return SearchTextNormalizer.containsAllWords(haystack, normalizedQuery);
  }

  for (final user in users) {
    if (user.isDeleted) continue;
    final username = user.lansweeperUsername?.trim() ?? '';
    if (username.isEmpty) continue;
    final department = user.departmentId == null
        ? null
        : departmentById[user.departmentId!];
    final kind = department?.kind ?? DepartmentKind.hospital;
    if (!kind.participatesInLansweeper) continue;

    final lastName = user.lastName?.trim() ?? '';
    final firstName = user.firstName?.trim() ?? '';
    final label = '$lastName $firstName'.trim();
    final departmentName =
        department?.name ?? user.departmentName?.trim() ?? '';
    if (!matchesQuery([label, user.nickname ?? '', departmentName, username])) {
      continue;
    }
    if (!seen.add(username.toLowerCase())) continue;
    matches.add(
      LansweeperDirectoryMatch(
        username: username,
        label: label,
        departmentName: departmentName,
        isPerson: true,
      ),
    );
  }

  for (final department in departments) {
    if (department.isDeleted) continue;
    if (!department.kind.participatesInLansweeper) continue;
    for (final account in decodeLansweeperAccounts(
      department.lansweeperUsernames,
    )) {
      if (!matchesQuery([department.name, account.label, account.username])) {
        continue;
      }
      if (!seen.add(account.username.toLowerCase())) continue;
      matches.add(
        LansweeperDirectoryMatch(
          username: account.username,
          label: account.label,
          departmentName: department.name,
          isPerson: false,
        ),
      );
    }
  }

  // Υπάλληλοι πρώτα (το συνηθισμένο ζητούμενο), αλφαβητικά μέσα σε κάθε ομάδα.
  matches.sort((a, b) {
    if (a.isPerson != b.isPerson) return a.isPerson ? -1 : 1;
    return SearchTextNormalizer.normalizeForSearch(a.displayText)
        .compareTo(SearchTextNormalizer.normalizeForSearch(b.displayText));
  });
  return matches.length <= limit ? matches : matches.sublist(0, limit);
}

/// Η [searchLansweeperRequesterDirectory] πάνω στον Κατάλογο που κρατά ήδη
/// η εφαρμογή στη μνήμη — απάντηση σε κάθε πλήκτρο, χωρίς ερώτημα στη βάση.
List<LansweeperDirectoryMatch> searchLansweeperRequesterInCatalog(
  String query,
) {
  final lookup = LookupService.instance;
  return searchLansweeperRequesterDirectory(
    query: query,
    users: lookup.users,
    departments: lookup.departments,
  );
}

const Map<String, String> _greekToLatin = {
  'α': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'ζ': 'z', 'η': 'i', //
  'θ': 'th', 'ι': 'i', 'κ': 'k', 'λ': 'l', 'μ': 'm', 'ν': 'n', 'ξ': 'x', //
  'ο': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'ς': 's', 'τ': 't', 'υ': 'y', //
  'φ': 'f', 'χ': 'ch', 'ψ': 'ps', 'ω': 'o', //
};

/// Το κείμενο με λατινικούς χαρακτήρες, όπως θα το πληκτρολογούσε κανείς
/// χωρίς ελληνικό πληκτρολόγιο («Ψαρρά» → «psarra»).
///
/// Προσέγγιση για αναζήτηση, όχι επίσημη μεταγραφή: αρκεί να πιάνει τη
/// συνηθισμένη πληκτρολόγηση. Ό,τι δεν είναι ελληνικό μένει ως έχει.
String greekToLatinForSearch(String text) {
  final normalized = SearchTextNormalizer.normalizeForSearch(text);
  final buffer = StringBuffer();
  for (final rune in normalized.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_greekToLatin[char] ?? char);
  }
  return buffer.toString();
}
