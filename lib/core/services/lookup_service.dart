import 'package:flutter/foundation.dart';

import '../database/building_map_repository.dart';
import '../database/database_helper.dart';
import '../database/department_repository.dart';
import '../database/equipment_repository.dart';
import '../database/phone_repository.dart';
import '../database/user_repository.dart';
import '../utils/department_display_utils.dart';
import '../utils/display_text_sort.dart';
import '../utils/phone_list_parser.dart';
import '../utils/search_text_normalizer.dart';
import '../../features/calls/models/equipment_model.dart';
import '../../features/calls/models/user_model.dart';
import '../../features/directory/models/department_kind.dart';
import '../../features/directory/models/department_model.dart';
import '../../features/directory/services/reversed_name_detector.dart';

/// Αποτέλεσμα αναζήτησης: χρήστης και εξοπλισμός του.
class LookupResult {
  LookupResult({required this.user, required this.equipment});

  final UserModel user;
  final List<EquipmentModel> equipment;
}

class PhoneUsageCheck {
  const PhoneUsageCheck({
    required this.phone,
    required this.userNames,
    this.departmentId,
    this.departmentName,
    this.ownerDepartmentIds = const [],
  });

  final String phone;
  final List<String> userNames;
  final int? departmentId;
  final String? departmentName;
  final List<int> ownerDepartmentIds;

  bool get hasUserOwners => userNames.isNotEmpty;
  bool get hasDepartmentLocation => departmentId != null;
}

class EquipmentUsageCheck {
  const EquipmentUsageCheck({
    required this.code,
    required this.userNames,
    this.departmentId,
    this.departmentName,
    this.ownerDepartmentIds = const [],
  });

  final String code;
  final List<String> userNames;
  final int? departmentId;
  final String? departmentName;
  final List<int> ownerDepartmentIds;

  bool get hasUserOwners => userNames.isNotEmpty;
  bool get hasDepartmentLocation => departmentId != null;
}

/// Υπηρεσία in-memory lookup: φορτώνει Users/Equipment μία φορά, search στη μνήμη.
/// Singleton ώστε όλες οι οθόνες να μοιράζονται το ίδιο φορτωμένο cache.
/// (Το `UserModel.departmentName` είναι πλέον κανονικό πεδίο που γεμίζει το
/// repository στη φόρτωση — δεν διαβάζει από εδώ.)
class LookupService {
  LookupService._() : _loaded = false;

  /// Constructor for test fakes (subclasses). Production code uses [LookupService.instance].
  LookupService.forTest() : _loaded = false;

  static final LookupService _instance = LookupService._();
  static LookupService get instance => _instance;

  bool _loaded;
  bool _loadedDepartments = false;
  final List<UserModel> _users = [];
  final List<EquipmentModel> _equipment = [];
  Map<int, List<EquipmentModel>> _equipmentByUserId = {};

  /// Αντίστροφο ευρετήριο: equipment_id → user ids (για M2M).
  final Map<int, List<int>> _userIdsByEquipmentId = {};

  List<DepartmentModel> departments = [];
  Map<int, String> departmentIdToName = {};

  /// Ετικέτες φύλλων κάτοψης (`building_map_floors`) ανά id.
  ///
  /// Ζουν εδώ ώστε ο όροφος ενός τμήματος να συνθέτεται όπου χρειάζεται, χωρίς
  /// να ταξιδεύει ο κατάλογος από widget σε widget.
  Map<int, String> floorLabelById = {};
  Map<int, List<String>> _departmentDirectPhones = {};
  final Map<String, int?> _phoneDepartmentByNumber = {};

  /// Λίστα χρηστών (μετά loadFromDatabase). Για dropdown κατόχου σε φόρμες.
  List<UserModel> get users => List.unmodifiable(_users);

  ReversedNameDetector? _reversedNameDetector;

  /// Τι ξέρει ο Κατάλογος για ονόματα και επώνυμα — για τον έλεγχο του
  /// ανάποδου ονοματεπώνυμου στις φόρμες. Χτίζεται μία φορά ανά φόρτωση
  /// υπαλλήλων, ώστε ο έλεγχος σε κάθε πλήκτρο να μη ξαναδιαβάζει όλους.
  ReversedNameDetector get reversedNameDetector =>
      _reversedNameDetector ??= ReversedNameDetector.fromUsers(_users);

  /// Επαναφορά κατάστασης (για reload μετά από invalidate του provider).
  void resetForReload() {
    _loaded = false;
    _loadedDepartments = false;
    _departmentDirectPhones = {};
    _phoneDepartmentByNumber.clear();
  }

  /// Φόρτωση από βάση ΜΟΝΟ μία φορά κατά το init (ή μετά resetForReload).
  ///
  /// [forceRefresh]: επαναφόρτωση ακόμα κι αν έχει ήδη γίνει load (π.χ. μετά από
  /// αλλαγή δεδομένων στη SQLite χωρίς νέο [resetForReload]).
  Future<void> loadFromDatabase({bool forceRefresh = false}) async {
    if (forceRefresh) {
      _loaded = false;
      _loadedDepartments = false;
    }
    if (_loaded) return;
    final db = await DatabaseHelper.instance.database;
    final users = UserRepository(db);
    final equipmentRepo = EquipmentRepository(db);
    final userMaps = await users.getAllUsers();
    final equipmentMaps = await equipmentRepo.getAllEquipment();
    final linkMaps = await equipmentRepo.getAllUserEquipmentLinks();
    // Καθαρισμός πριν επαναπλήρωση: αποφυγή διπλοτύπων / stale entries μετά από reload στα tests.
    _users.clear();
    _reversedNameDetector = null;
    _equipment.clear();
    for (final map in userMaps) {
      _users.add(UserModel.fromMap(map));
    }
    for (final map in equipmentMaps) {
      _equipment.add(EquipmentModel.fromMap(map));
    }
    final byEquipmentId = <int, EquipmentModel>{
      for (final e in _equipment)
        if (e.id != null) e.id!: e,
    };
    _equipmentByUserId = {};
    _userIdsByEquipmentId.clear();
    for (final row in linkMaps) {
      final uid = row['user_id'] as int?;
      final eid = row['equipment_id'] as int?;
      if (uid == null || eid == null) continue;
      final eq = byEquipmentId[eid];
      if (eq == null) continue;
      _equipmentByUserId.putIfAbsent(uid, () => []).add(eq);
      _userIdsByEquipmentId.putIfAbsent(eid, () => []).add(uid);
    }
    _loaded = true;
    await loadDepartments();
  }

  Future<void> loadDepartments() async {
    if (_loadedDepartments) return;
    final db = await DatabaseHelper.instance.database;
    final departmentRepo = DepartmentRepository(db);
    final phones = PhoneRepository(db);
    final maps = await departmentRepo.getActiveDepartments();
    _departmentDirectPhones = await phones.getDepartmentDirectPhonesMap();
    _phoneDepartmentByNumber
      ..clear()
      ..addAll(_buildPhoneDepartmentIndex(_departmentDirectPhones));
    departments.clear();
    departmentIdToName.clear();
    for (final map in maps) {
      final base = DepartmentModel.fromMap(map);
      final did = base.id;
      final direct = did != null ? _departmentDirectPhones[did] : null;
      final dep = (direct != null && direct.isNotEmpty)
          ? base.copyWith(directPhones: List<String>.from(direct))
          : base;
      departments.add(dep);
      if (dep.id != null) {
        departmentIdToName[dep.id!] = dep.isDeleted
            ? '${dep.name}$kDepartmentDeletedDisplaySuffix'
            : dep.name;
      }
    }
    _sortDepartmentsForDisplay();
    final floors = await BuildingMapRepository(db).listBuildingMapFloors();
    floorLabelById = {
      for (final f in floors)
        if (f.label.trim().isNotEmpty) f.id: f.label.trim(),
    };
    _loadedDepartments = true;
  }

  /// Η λίστα τμημάτων είναι λίστα επιλογής: κρατιέται στη μία σειρά κειμένου
  /// της εφαρμογής, όχι στη σειρά της βάσης, που βάζει πρώτα τα τονισμένα
  /// κεφαλαία («Έκτακτα» πριν από το «Αιματολογικό»).
  void _sortDepartmentsForDisplay() =>
      departments.sort((a, b) => compareDisplayText(a.name, b.name));

  String? getDepartmentName(int? id) =>
      id == null ? null : departmentIdToName[id] ?? '';

  DepartmentModel? _departmentById(int id) {
    for (final d in departments) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Είδος τμήματος από id — **το μοναδικό σημείο** που το βρίσκουν οι οθόνες.
  ///
  /// Άγνωστο ή διαγραμμένο τμήμα διαβάζεται ως τμήμα νοσοκομείου: η λεζάντα
  /// πέφτει πίσω στο γενικό «Τμήμα» αντί να μιλήσει για εταιρεία που δεν ξέρει.
  DepartmentKind departmentKindById(int? id) {
    if (id == null) return DepartmentKind.hospital;
    return _departmentById(id)?.kind ?? DepartmentKind.hospital;
  }

  /// Μπορεί αυτός ο υπάλληλος να είναι **κάτοχος** εξοπλισμού;
  ///
  /// Ο κατάλογος μηχανημάτων είναι του νοσοκομείου. Ο Δαμωράκης της DataMed
  /// δεν κρατά δικό μας μηχάνημα — και αν τον διαλέγαμε ως κάτοχο, το τμήμα
  /// του εξοπλισμού θα ακολουθούσε τη θέση του και θα γινόταν «DataMed».
  bool userCanOwnEquipment(UserModel user) =>
      departmentKindById(user.departmentId).canOwnEquipment;

  /// Κτίριο τμήματος από id (in-memory [departments]). Null αν λείπει ή είναι κενό.
  String? getDepartmentBuilding(int? id) {
    if (id == null) return null;
    final b = _departmentById(id)?.building?.trim();
    if (b == null || b.isEmpty) return null;
    return b;
  }

  /// Όροφος τμήματος, με την ετικέτα του φύλλου κάτοψης («1ος», «Ισόγειο»).
  ///
  /// Το τμήμα κρατά `floor_id`· η ετικέτα ζει στον κατάλογο ορόφων. Επιστρέφει
  /// `null` όταν το τμήμα δεν έχει τοποθετηθεί σε φύλλο.
  String? getDepartmentFloor(int? id) {
    if (id == null) return null;
    final d = _departmentById(id);
    if (d == null) return null;
    final floorId = d.floorId ?? int.tryParse(d.mapFloor?.trim() ?? '');
    if (floorId == null) return null;
    return floorLabelById[floorId];
  }

  /// Αναζήτηση στη μνήμη βάσει ψηφίων τηλεφώνου. Κενά/παύλες αγνοούνται και στα δύο μέρη.
  LookupResult? search(String query) {
    final digits = _digitsOnly(query);
    if (digits.length < 3) return null;
    for (final u in _users) {
      if (u.isDeleted) continue;
      if (userHasPhone(u, digits)) {
        final equipment = (_equipmentByUserId[u.id] ?? [])
            .where((e) => !e.isDeleted)
            .toList();
        return LookupResult(user: u, equipment: equipment);
      }
    }
    return null;
  }

  /// Επιστρέφει τηλέφωνα (από users) που ταιριάζουν με το prefix (ψηφία), όταν prefix.length >= 2.
  /// Κενά/παύλες αγνοούνται· η σύγκριση γίνεται μόνο σε ψηφία.
  List<String> searchPhonesByPrefix(String prefix) {
    final digits = _digitsOnly(prefix);
    if (digits.length < 2) return [];
    final seen = <String>{};
    final result = <String>[];

    void consider(String phone) {
      final phoneDigits = _digitsOnly(phone);
      if (phoneDigits.isEmpty) return;
      if (!phoneDigits.contains(digits) && !phoneDigits.startsWith(digits)) {
        return;
      }
      if (seen.add(phone)) result.add(phone);
    }

    for (final u in _users) {
      if (u.isDeleted) continue;
      for (final phone in u.phones) {
        consider(phone);
      }
    }
    // Και τα κοινόχρηστα του τμήματος: ένα τηλέφωνο χωρίς προσωπικό κάτοχο
    // (π.χ. γραμμή θαλάμου) είναι εξίσου υπαρκτό — αν λείπει από τη λίστα, ο
    // χρήστης νομίζει ότι δεν υπάρχει στον κατάλογο.
    for (final phones in _departmentDirectPhones.values) {
      for (final phone in phones) {
        consider(phone);
      }
    }
    return result;
  }

  /// Αναζήτηση χρηστών στη μνήμη: name, phone, department περιέχουν το query (case-insensitive).
  List<UserModel> searchUsersByQuery(String query) {
    final q = SearchTextNormalizer.normalizeForSearch(query);
    if (q.isEmpty) return [];
    return _users.where((u) {
      if (u.isDeleted) return false;
      final phoneMatch =
          SearchTextNormalizer.matchesNormalizedQuery(u.phoneJoined, q) ||
          u.phones.any(
            (p) => SearchTextNormalizer.matchesNormalizedQuery(p, q),
          );
      return SearchTextNormalizer.matchesNormalizedQuery(u.name ?? '', q) ||
          SearchTextNormalizer.matchesNormalizedQuery(u.nickname ?? '', q) ||
          phoneMatch ||
          SearchTextNormalizer.matchesNormalizedQuery(
            u.departmentName ?? '',
            q,
          );
    }).toList();
  }

  /// Επιστρέφει εξοπλισμό του χρήστη που αντιστοιχεί στο τηλέφωνο (αν βρεθεί, ≥3 ψηφία).
  List<EquipmentModel> searchEquipmentsByPhone(String phone) {
    final digits = _digitsOnly(phone);
    if (digits.length < 3) return [];
    final result = search(digits);
    if (result == null) return [];
    return (_equipmentByUserId[result.user.id] ?? [])
        .where((e) => !e.isDeleted)
        .toList();
  }

  /// Όλοι οι χρήστες whose phone περιέχει/ταιριάζει με τα ψηφία (≥3). Ταξινόμηση κατά name.
  /// Κενά/παύλες αγνοούνται και στο input και στο αποθηκευμένο τηλέφωνο.
  List<UserModel> findUsersByPhone(String phone) {
    final digits = _digitsOnly(phone);
    if (digits.length < 3) return [];
    final list = _users
        .where((u) => !u.isDeleted && userHasPhone(u, digits))
        .toList();
    list.sort((a, b) => compareDisplayText(a.name, b.name));
    return list;
  }

  /// Έχει ο [user] τηλέφωνο που ταιριάζει με τα ψηφία του [phone] (≥3);
  /// Ο **ένας** κανόνας «κάτοχος τηλεφώνου» — τον ίδιο ρωτούν η αναζήτηση
  /// ([search], [findUsersByPhone]) και η σήμανση των κατόχων στη λίστα του
  /// Καλούντα, ώστε ό,τι φέρνει το τηλέφωνο να είναι ό,τι σημαδεύεται.
  static bool userHasPhone(UserModel user, String phone) {
    final digits = _digitsOnly(phone);
    if (digits.length < 3) return false;
    final phoneDigits = _digitsOnly(_userPhonesDigitPool(user));
    return phoneDigits.isNotEmpty &&
        (phoneDigits.contains(digits) || phoneDigits.startsWith(digits));
  }

  /// Εξοπλισμός που συνδέεται με τον χρήστη (πίνακας `user_equipment`).
  List<EquipmentModel> findEquipmentsForUser(int userId) {
    return (_equipmentByUserId[userId] ?? [])
        .where((e) => !e.isDeleted)
        .toList();
  }

  /// Χρήστες συνδεδεμένοι με τον εξοπλισμό (ταξινόμηση κατά user id).
  List<UserModel> findUsersForEquipment(int equipmentId) {
    final ids = List<int>.from(_userIdsByEquipmentId[equipmentId] ?? const [])
      ..sort();
    final out = <UserModel>[];
    for (final id in ids) {
      final u = findUserById(id);
      if (u != null && !u.isDeleted) out.add(u);
    }
    return out;
  }

  /// Οι **προτάσεις** εξοπλισμού όσο γράφει ο χρήστης: όπως το
  /// [findEquipmentsByCode], αλλά παύλες, τελείες και απόστροφοι δεν μετρούν.
  ///
  /// Χωριστά επίτηδες: όσα **δένονται** με την κατοχύρωση του πεδίου δεν
  /// επιτρέπεται να θεωρήσουν το «ΕΚΤ12» ίδιο με το «ΕΚΤ-12».
  List<EquipmentModel> searchEquipments(String query) {
    final plain = SearchTextNormalizer.withoutIgnoredSymbols(
      SearchTextNormalizer.normalizeForSearch(query),
    );
    if (plain.isEmpty) return findEquipmentsByCode(query);
    return _rankEquipments(
      plain,
      (text) => SearchTextNormalizer.withoutIgnoredSymbols(
        SearchTextNormalizer.normalizeForSearch(text),
      ),
    );
  }

  /// Υποψήφιοι εξοπλισμοί για το κείμενο του πεδίου — και με **μισό** κωδικό.
  ///
  /// Όχι για «ποιο μηχάνημα είναι αυτό;»: το πρώτο αποτέλεσμα του «519» είναι
  /// το 5195. Εκεί απαντά το [findEquipmentByCode].
  List<EquipmentModel> findEquipmentsByCode(String query) => _rankEquipments(
    SearchTextNormalizer.normalizeForSearch(query),
    SearchTextNormalizer.normalizeForSearch,
  );

  List<EquipmentModel> _rankEquipments(
    String q,
    String Function(String text) normalize,
  ) {
    if (q.isEmpty) return [];
    final seen = <String>{};
    final exact = <EquipmentModel>[];
    final prefix = <EquipmentModel>[];
    final contains = <EquipmentModel>[];

    bool addOnce(List<EquipmentModel> target, EquipmentModel equipment) {
      final key = (equipment.code?.trim().isNotEmpty == true)
          ? equipment.code!.trim().toLowerCase()
          : equipment.displayLabel.trim().toLowerCase();
      if (!seen.add(key)) return false;
      target.add(equipment);
      return true;
    }

    for (final equipment in _equipment) {
      if (equipment.isDeleted) continue;
      final code = equipment.code ?? '';
      final label = equipment.displayLabel;
      final normCode = normalize(code);
      final normLabel = normalize(label);
      if (normCode.isEmpty && normLabel.isEmpty) {
        continue;
      }

      final isExact = normCode == q;
      final isPrefix =
          normCode.startsWith(q) || (!isExact && normLabel.startsWith(q));
      final isContains =
          normCode.contains(q) || (!isPrefix && normLabel.contains(q));

      if (isExact) {
        addOnce(exact, equipment);
      } else if (isPrefix) {
        addOnce(prefix, equipment);
      } else if (isContains) {
        addOnce(contains, equipment);
      }
    }

    int compareByCodeThenLabel(EquipmentModel a, EquipmentModel b) {
      final byCode = compareDisplayText(a.code, b.code);
      if (byCode != 0) return byCode;
      return compareDisplayText(a.displayLabel, b.displayLabel);
    }

    exact.sort(compareByCodeThenLabel);
    prefix.sort(compareByCodeThenLabel);
    contains.sort(compareByCodeThenLabel);
    return [...exact, ...prefix, ...contains];
  }

  /// Αναζήτηση χρήστη by id μέσα από in-memory λίστα.
  UserModel? findUserById(int? userId) {
    if (userId == null) return null;
    for (final user in _users) {
      if (user.id == userId) return user;
    }
    return null;
  }

  /// Αναζήτηση εξοπλισμού by id μέσα από in-memory λίστα.
  EquipmentModel? findEquipmentById(int id) {
    for (final equipment in _equipment) {
      if (equipment.id == id) return equipment;
    }
    return null;
  }

  /// Ποιο μηχάνημα **έχει** τον κωδικό [code]; `null` όταν κανένα.
  ///
  /// Ερώτηση ταυτότητας: κεφαλαία και τόνοι δεν μετρούν, ο μισός κωδικός δεν
  /// αρκεί ποτέ. Όταν δύο διαφέρουν μόνο στα κεφαλαία, προηγείται ο ίδιος
  /// γραπτός. Για «ποια ταιριάζουν;» υπάρχει το [searchEquipments].
  EquipmentModel? findEquipmentByCode(String code) {
    final written = code.trim();
    if (written.isEmpty) return null;
    EquipmentModel? sameIgnoringCase;
    for (final equipment in _equipment) {
      if (equipment.isDeleted) continue;
      if ((equipment.code ?? '').trim() == written) return equipment;
      if (sameIgnoringCase == null && equipment.hasCode(written)) {
        sameIgnoringCase = equipment;
      }
    }
    return sameIgnoringCase;
  }

  /// Αναζήτηση τμημάτων στη μνήμη βάσει ονόματος (case-insensitive, αγνοώντας τόνους).
  List<DepartmentModel> searchDepartments(String query) {
    final q = SearchTextNormalizer.normalizeForSearch(query);
    if (q.isEmpty) {
      return departments.where((d) => !d.isDeleted).toList();
    }
    return departments
        .where(
          (d) =>
              !d.isDeleted &&
              SearchTextNormalizer.matchesNormalizedQuery(d.name, q),
        )
        .toList();
  }

  /// Ποιο τμήμα **λέγεται** [name]; `null` όταν κανένα.
  ///
  /// Ερώτηση ταυτότητας, με το ίδιο κριτήριο που έχει και η βάση (`name_key`):
  /// κεφαλαία, τόνοι και κενά δεν μετρούν, το μισό όνομα δεν αρκεί ποτέ. Με
  /// μερική ταύτιση η «Χειρουργική» γινόταν «ΤΕΠ Χειρουργικής». Για «ποια
  /// ταιριάζουν;» υπάρχει το [searchDepartments].
  DepartmentModel? findDepartmentByName(String name) {
    final key = SearchTextNormalizer.normalizeForSearch(name);
    if (key.isEmpty) return null;
    for (final d in departments) {
      if (d.isDeleted) continue;
      if (SearchTextNormalizer.normalizeForSearch(d.name) == key) return d;
    }
    return null;
  }

  /// Χρήστες συγκεκριμένου τμήματος (department_id).
  List<UserModel> getUsersByDepartment(int departmentId) {
    final result = _users
        .where((u) => !u.isDeleted && u.departmentId == departmentId)
        .toList();
    result.sort((a, b) => compareDisplayText(a.name, b.name));
    return result;
  }

  /// Εξοπλισμός όλων των χρηστών συγκεκριμένου τμήματος (ενωσιακά, χωρίς διπλότυπα).
  List<EquipmentModel> getEquipmentByDepartment(int departmentId) {
    final users = getUsersByDepartment(departmentId);
    if (users.isEmpty) return [];
    final seenEqIds = <int>{};
    final out = <EquipmentModel>[];
    for (final u in users) {
      final id = u.id;
      if (id == null) continue;
      for (final e in findEquipmentsForUser(id)) {
        final eid = e.id;
        if (eid != null && seenEqIds.add(eid)) {
          out.add(e);
        }
      }
    }
    return out;
  }

  /// Όλος ο εξοπλισμός τμήματος:
  /// - εξοπλισμός καλούντων (μέσω user_equipment)
  /// - κοινόχρηστος εξοπλισμός με άμεσο department_id
  /// Χωρίς διπλότυπα και με σταθερή αλφαβητική σειρά.
  List<EquipmentModel> getAllEquipmentByDepartment(int departmentId) {
    final byId = <int, EquipmentModel>{};
    final byCodeFallback = <String, EquipmentModel>{};

    void addEquipment(EquipmentModel e) {
      if (e.isDeleted) return;
      final eid = e.id;
      if (eid != null) {
        byId[eid] = e;
        return;
      }
      final codeKey = SearchTextNormalizer.normalizeForSearch(e.code ?? '');
      if (codeKey.isNotEmpty) {
        byCodeFallback[codeKey] = e;
      }
    }

    for (final e in getEquipmentByDepartment(departmentId)) {
      addEquipment(e);
    }
    for (final e in _equipment) {
      if (e.departmentId == departmentId) {
        addEquipment(e);
      }
    }

    final merged = <EquipmentModel>[...byId.values, ...byCodeFallback.values];
    merged.sort((a, b) => compareDisplayText(a.displayLabel, b.displayLabel));
    return merged;
  }

  /// Όλα τα τηλέφωνα χρηστών τμήματος (split/trim/dedupe), σε σταθερή αλφαβητική σειρά.
  List<String> getPhonesByDepartment(int departmentId) {
    final users = getUsersByDepartment(departmentId);
    final seen = <String>{};
    final phones = <String>[];
    for (final user in users) {
      for (final phone in user.phones) {
        final trimmed = phone.trim();
        if (trimmed.isEmpty) continue;
        if (seen.add(trimmed)) {
          phones.add(trimmed);
        }
      }
    }
    final direct = _departmentDirectPhones[departmentId] ?? const <String>[];
    for (final phone in direct) {
      final trimmed = phone.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed)) {
        phones.add(trimmed);
      }
    }
    phones.sort(compareDisplayText);
    return phones;
  }

  /// Όλα τα γνωστά τηλέφωνα για autocomplete (χρήστες + κοινόχρηστα τμημάτων).
  List<String> getAllKnownPhones() {
    final seen = <String>{};
    final out = <String>[];
    for (final u in _users) {
      if (u.isDeleted) continue;
      for (final p in u.phones) {
        final t = p.trim();
        if (t.isEmpty) continue;
        if (seen.add(t)) out.add(t);
      }
    }
    for (final list in _departmentDirectPhones.values) {
      for (final p in list) {
        final t = p.trim();
        if (t.isEmpty) continue;
        if (seen.add(t)) out.add(t);
      }
    }
    out.sort(compareDisplayText);
    return out;
  }

  /// Όλοι οι γνωστοί κωδικοί εξοπλισμού για autocomplete.
  List<String> getAllKnownEquipmentCodes() {
    final seen = <String>{};
    final out = <String>[];
    for (final e in _equipment) {
      if (e.isDeleted) continue;
      final code = e.code?.trim() ?? '';
      if (code.isEmpty) continue;
      if (seen.add(code)) out.add(code);
    }
    out.sort(compareDisplayText);
    return out;
  }

  /// Τηλέφωνα που ανήκουν σε καλούντες του τμήματος:
  /// αριθμός -> ονόματα καλούντων (χωρίς διπλότυπα).
  Map<String, List<String>> getCallerOwnedPhonesByDepartment(int departmentId) {
    final out = <String, List<String>>{};
    for (final u in getUsersByDepartment(departmentId)) {
      final owner = (u.name ?? '').trim();
      if (owner.isEmpty) continue;
      for (final phone in u.phones) {
        final t = phone.trim();
        if (t.isEmpty) continue;
        final list = out.putIfAbsent(t, () => <String>[]);
        if (!list.contains(owner)) list.add(owner);
      }
    }
    final sortedKeys = out.keys.toList()..sort(compareDisplayText);
    return {for (final k in sortedKeys) k: (out[k]!..sort(compareDisplayText))};
  }

  /// Εξοπλισμός που ανήκει σε καλούντες του τμήματος:
  /// code -> ονόματα καλούντων (χωρίς διπλότυπα).
  Map<String, List<String>> getCallerOwnedEquipmentByDepartment(
    int departmentId,
  ) {
    final out = <String, List<String>>{};
    for (final u in getUsersByDepartment(departmentId)) {
      final uid = u.id;
      final owner = (u.name ?? '').trim();
      if (uid == null || owner.isEmpty) continue;
      for (final e in findEquipmentsForUser(uid)) {
        final code = e.code?.trim() ?? '';
        if (code.isEmpty) continue;
        final list = out.putIfAbsent(code, () => <String>[]);
        if (!list.contains(owner)) list.add(owner);
      }
    }
    final sortedKeys = out.keys.toList()..sort(compareDisplayText);
    return {for (final k in sortedKeys) k: (out[k]!..sort(compareDisplayText))};
  }

  /// Κοινόχρηστα (απευθείας στο τμήμα) τηλέφωνα, ταξινομημένα.
  List<String> getDirectPhonesByDepartment(int departmentId) {
    final list =
        List<String>.from(
            _departmentDirectPhones[departmentId] ?? const <String>[],
          )
          ..removeWhere((p) => p.trim().isEmpty)
          ..sort(compareDisplayText);
    return list;
  }

  /// Είναι το [phone] κοινό τηλέφωνο του τμήματος [departmentId];
  ///
  /// Η **μία** απάντηση στο «ανήκει ήδη στον καλούντα μέσω του τμήματός
  /// του;» — για τον υπάρχοντα καλούντα της φόρμας κλήσης και για τον νέο
  /// που φτιάχνει το «+». Το κοινό του τμήματος δεν γίνεται προσωπικό από τη
  /// φόρμα κλήσης· αυτό γίνεται μόνο από τον Κατάλογο (απόφαση 30/09/2026).
  bool isDepartmentSharedPhone(int departmentId, String phone) =>
      PhoneListParser.containsPhone(
        PhoneListParser.joinPhones(getDirectPhonesByDepartment(departmentId)),
        phone.trim(),
      );

  /// Είναι ο [code] κοινόχρηστος εξοπλισμός του τμήματος [departmentId];
  /// Ίδιος κανόνας με το [isDepartmentSharedPhone].
  bool isDepartmentSharedEquipment(int departmentId, String code) =>
      findEquipmentByCode(code)?.departmentId == departmentId;

  /// Κοινόχρηστος εξοπλισμός (equipment.department_id) του τμήματος.
  List<String> getSharedEquipmentCodesByDepartment(int departmentId) {
    final seen = <String>{};
    final out = <String>[];
    for (final e in _equipment) {
      if (e.isDeleted || e.departmentId != departmentId) continue;
      final code = e.code?.trim() ?? '';
      if (code.isEmpty) continue;
      if (seen.add(code)) out.add(code);
    }
    out.sort(compareDisplayText);
    return out;
  }

  /// Βρίσκει τμήμα από “ορφανό” τηλέφωνο που έχει ανατεθεί απευθείας σε τμήμα.
  /// - Επιστρέφει null σε μηδενικό ή αμφίσημο ταίριασμα (π.χ. πολλά τμήματα).
  DepartmentModel? getDepartmentByPhone(String phone) {
    final digits = _digitsOnly(phone);
    if (digits.length < 3) return null;
    final matchedDeptIds = <int>{};
    _departmentDirectPhones.forEach((deptId, list) {
      for (final p in list) {
        final pd = _digitsOnly(p);
        if (pd.isEmpty) continue;
        if (pd.contains(digits) || pd.startsWith(digits)) {
          matchedDeptIds.add(deptId);
          break;
        }
      }
    });
    if (matchedDeptIds.length != 1) return null;
    final id = matchedDeptIds.first;
    for (final d in departments) {
      if (d.id == id && !d.isDeleted) return d;
    }
    return null;
  }

  static String _digitsOnly(String s) {
    return s.replaceAll(RegExp(r'[^0-9]'), '');
  }

  Map<String, int?> _buildPhoneDepartmentIndex(
    Map<int, List<String>> byDepartment,
  ) {
    final out = <String, int?>{};
    byDepartment.forEach((deptId, phones) {
      for (final raw in phones) {
        final key = raw.trim();
        if (key.isEmpty) continue;
        final existing = out[key];
        if (existing == null) {
          out[key] = deptId;
        } else if (existing != deptId) {
          // Αμφίσημο: ίδιο τηλέφωνο σε πολλαπλά τμήματα.
          out[key] = null;
        }
      }
    });
    return out;
  }

  PhoneUsageCheck checkPhoneUsage(String phone) {
    final raw = phone.trim();
    final digits = _digitsOnly(raw);
    final owners = <String>[];
    final ownerDepartmentIds = <int>{};
    for (final u in _users) {
      if (u.isDeleted) continue;
      final has = u.phones.any((p) {
        final pt = p.trim();
        if (pt.isEmpty) return false;
        if (pt == raw) return true;
        final pd = _digitsOnly(pt);
        return digits.isNotEmpty && pd.isNotEmpty && pd == digits;
      });
      if (!has) continue;
      final name = (u.name ?? '').trim();
      if (name.isNotEmpty) owners.add(name);
      final ownerDeptId = u.departmentId;
      if (ownerDeptId != null) ownerDepartmentIds.add(ownerDeptId);
    }
    int? depId = _phoneDepartmentByNumber[raw];
    if (depId == null && digits.isNotEmpty) {
      for (final entry in _phoneDepartmentByNumber.entries) {
        final d = _digitsOnly(entry.key);
        if (d.isNotEmpty && d == digits) {
          depId = entry.value;
          break;
        }
      }
    }
    return PhoneUsageCheck(
      phone: raw,
      userNames: owners,
      departmentId: depId,
      departmentName: departmentIdToName[depId],
      ownerDepartmentIds: ownerDepartmentIds.toList()..sort(),
    );
  }

  EquipmentUsageCheck checkEquipmentUsage(String code) {
    final raw = code.trim();
    final match = findEquipmentByCode(raw);
    final owners = <String>[];
    final ownerDepartmentIds = <int>{};
    if (match?.id != null) {
      for (final u in findUsersForEquipment(match!.id!)) {
        final name = (u.name ?? '').trim();
        if (name.isNotEmpty) owners.add(name);
        final ownerDeptId = u.departmentId;
        if (ownerDeptId != null) ownerDepartmentIds.add(ownerDeptId);
      }
    }
    final depId = match?.departmentId;
    return EquipmentUsageCheck(
      code: raw,
      userNames: owners,
      departmentId: depId,
      departmentName: departmentIdToName[depId],
      ownerDepartmentIds: ownerDepartmentIds.toList()..sort(),
    );
  }

  /// Συνενωμένα ψηφία όλων των τηλεφώνων χρήστη (για ταίριασμα prefix / contains).
  static String _userPhonesDigitPool(UserModel u) {
    return u.phones.map(_digitsOnly).join();
  }

  /// Μόνο για αυτόματα τεστ: γεμίζει in-memory cache χωρίς ανάγνωση από SQLite.
  @visibleForTesting
  void injectInMemoryCatalogForTests({
    required List<UserModel> users,
    required List<EquipmentModel> equipment,
    required List<DepartmentModel> departmentRows,

    /// userId → λίστα equipment ids (M2M). Αν null/κενό, χωρίς συσχετίσεις.
    Map<int, List<int>>? userToEquipmentIds,

    /// departmentId → κοινόχρηστα τηλέφωνα τμήματος (χωρίς προσωπικό κάτοχο).
    Map<int, List<String>>? departmentDirectPhones,
  }) {
    _loaded = true;
    _loadedDepartments = true;
    _users
      ..clear()
      ..addAll(users);
    _reversedNameDetector = null;
    _equipment
      ..clear()
      ..addAll(equipment);
    final byEquipmentId = <int, EquipmentModel>{
      for (final e in _equipment)
        if (e.id != null) e.id!: e,
    };
    _equipmentByUserId = {};
    _userIdsByEquipmentId.clear();
    final links = userToEquipmentIds ?? const <int, List<int>>{};
    for (final entry in links.entries) {
      final uid = entry.key;
      for (final eid in entry.value) {
        final eq = byEquipmentId[eid];
        if (eq == null) continue;
        _equipmentByUserId.putIfAbsent(uid, () => []).add(eq);
        _userIdsByEquipmentId.putIfAbsent(eid, () => []).add(uid);
      }
    }
    _departmentDirectPhones = {
      for (final e
          in (departmentDirectPhones ?? const <int, List<String>>{}).entries)
        e.key: List<String>.from(e.value),
    };
    _phoneDepartmentByNumber
      ..clear()
      ..addAll(_buildPhoneDepartmentIndex(_departmentDirectPhones));
    departments
      ..clear()
      ..addAll(departmentRows);
    _sortDepartmentsForDisplay();
    departmentIdToName.clear();
    for (final d in departments) {
      if (d.id != null) {
        departmentIdToName[d.id!] = d.isDeleted
            ? '${d.name}$kDepartmentDeletedDisplaySuffix'
            : d.name;
      }
    }
    // Ίδια δουλειά με το repository στην παραγωγή: οι χρήστες του καταλόγου
    // κουβαλούν το όνομα τμήματος ως κανονικό πεδίο. Χρήστες που ήρθαν ήδη
    // με συμπληρωμένο όνομα μένουν ως έχουν.
    for (var i = 0; i < _users.length; i++) {
      final u = _users[i];
      if (u.departmentName != null || u.departmentId == null) continue;
      _users[i] = u.copyWith(
        departmentName: departmentIdToName[u.departmentId] ?? '',
      );
    }
  }
}
