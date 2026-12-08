// ΑΞΙΟΛΟΓΗΘΗΚΕ ΓΙΑ ΔΙΑΣΠΑΣΗ — ΜΕΝΕΙ ΩΣ ΕΧΕΙ (11/10/2026).
//
// Ρόλος: ένας — η κατάσταση της καρτέλας Εξοπλισμός του Καταλόγου και οι
// ενέργειες πάνω της: φόρτωση (εγγραφές, κάτοχοι, διάταξη στηλών), αναζήτηση,
// ταξινόμηση, επιλογή, εστίαση, αποθήκευση καρτέλας με τον φρουρό «κάποιος
// πρόλαβε», διαγραφή με αναίρεση, εκκίνηση μαζικών ενεργειών.
//
// Γιατί δεν διασπάστηκε: όλες οι ενέργειες γράφουν και διαβάζουν την ΙΔΙΑ
// εικόνα (λίστα, επιλογή, ταξινόμηση, στήλες, τελευταία διαγραφή) — η
// αναζήτηση εξαρτάται από τις ορατές στήλες, η επιλογή από τη στήλη επιλογής.
// Ό,τι είχε δικό του ερώτημα ζει ήδη αλλού: μαζικές ενέργειες, κρίση
// αναζήτησης, φίλτρο επιλεγμένων, ανανέωση καταλόγων· η βάση μέσω repositories.
// Η ανάγνωση της αποθηκευμένης διάταξης στηλών υπάρχει σχεδόν ίδια και στα
// Τμήματα/Κατηγορίες — καταγεγραμμένη ως κοινή δουλειά των τριών, όχι ως
// διάσπαση αυτού (αλλιώς τέσσερις εκδοχές αντί για τρεις).
//
// Τι θα το άλλαζε: ωμό ερώτημα βάσης, κείμενο/κατασκευή οθόνης, ή κανόνας
// επιχείρησης που απαντά σε δικό του ερώτημα (π.χ. νέα μαζική λογική) γραμμένος
// εδώ αντί για τα services/ — τότε ξαναξετάζεται από την αρχή.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/department_repository.dart';
import '../../../core/database/equipment_repository.dart';
import '../services/directory_save_conflict.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/database/user_repository.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/utils/display_text_sort.dart';
import '../../../core/utils/id_search_query.dart';
import '../../calls/models/equipment_model.dart';
import '../../calls/provider/lookup_provider.dart';
import '../../calls/models/user_model.dart';
import '../../../core/database/sqlite_types.dart';
import '../models/catalog_column_layout.dart';
import '../models/equipment_column.dart';
import '../services/bulk_action_undo_record.dart';
import '../services/bulk_equipment_actions.dart';
import '../services/catalog_search_evaluation.dart';
import '../services/catalog_selection_filter.dart';
import 'bulk_action_undo_provider.dart';
import 'directory_cache_refresh.dart';
import '../../../core/services/profile_settings.dart';
import '../../../core/services/scoped_settings.dart';
import '../../../core/utils/background_task.dart';

typedef _EquipmentColumnLayout = ({
  List<EquipmentColumn> order,
  Set<String> visible,
  String? sortKey,
  bool sortAscending,
});

/// Μία εγγραφή για αναίρεση διαγραφής ή αφαίρεσης συσχέτισης εξοπλισμού–χρήστη.
class EquipmentDeleteUndoEntry {
  const EquipmentDeleteUndoEntry({
    required this.equipmentId,
    required this.equipmentSnapshot,
    this.ownerSnapshot,
    this.unlinkedUserId,
    this.ownerIdsBefore = const [],
    required this.feedbackLine,
  });

  final int equipmentId;
  final EquipmentModel equipmentSnapshot;
  final UserModel? ownerSnapshot;

  /// Όλοι οι κάτοχοι του μηχανήματος λίγο πριν σβηστεί — η διαγραφή σβήνει
  /// τις συνδέσεις του, και η αναίρεση τις φέρνει πίσω από εδώ. Όλοι, όχι μόνο
  /// ο [ownerSnapshot] που έδειχνε η γραμμή του πίνακα.
  final List<int> ownerIdsBefore;

  /// Μη null όταν η ενέργεια ήταν μόνο αφαίρεση συσχέτισης (όχι soft delete εξοπλισμού).
  final int? unlinkedUserId;
  final String feedbackLine;

  bool get wasUnlinkOnly => unlinkedUserId != null;
}

String _equipmentCodeForMessage(EquipmentModel equipment) {
  final raw = (equipment.code ?? '').trim();
  return raw.isEmpty ? '(χωρίς κωδικό)' : raw;
}

String _equipmentDeleteFeedbackLine({
  required bool unlinkOnly,
  required EquipmentModel equipment,
  required UserModel? owner,
  String? departmentName,
}) {
  final code = _equipmentCodeForMessage(equipment);
  if (unlinkOnly) {
    final n = (owner?.name ?? '').trim().isEmpty
        ? 'χρήστη'
        : owner!.name!.trim();
    return 'Αφαιρέθηκε ο εξοπλισμός: $code από τον $n';
  }
  if (owner != null) {
    final n = (owner.name ?? '').trim().isEmpty ? 'χρήστη' : owner.name!.trim();
    return 'Διαγράφηκε ο εξοπλισμός: $code από τον $n και τον οργανισμό σας';
  }
  final dept = (departmentName ?? '').trim().isEmpty
      ? 'τμήμα'
      : departmentName!.trim();
  return 'Διαγράφηκε ο εξοπλισμός: $code από το $dept';
}

/// Ενσωματώνει νέα σειρά ορατών στηλών (π.χ. chips) στη [columnOrder] χωρίς να ανακατεύει τις κρυφές.
List<EquipmentColumn> mergeEquipmentVisibleOrderIntoColumnOrder(
  List<EquipmentColumn> columnOrder,
  List<EquipmentColumn> newVisibleOrder,
  Set<String> visibleKeys,
) {
  final queue = List<EquipmentColumn>.from(newVisibleOrder);
  final out = <EquipmentColumn>[];
  for (final col in columnOrder) {
    if (visibleKeys.contains(col.key)) {
      if (queue.isEmpty) {
        throw StateError(
          'mergeEquipmentVisibleOrderIntoColumnOrder: empty queue',
        );
      }
      out.add(queue.removeAt(0));
    } else {
      out.add(col);
    }
  }
  return out;
}

/// Κατάσταση καρτέλας εξοπλισμού: πλήρης σειρά στηλών + κλειδιά ορατών (όπως DirectoryState χρηστών).
class EquipmentDirectoryState {
  static const Object _kUnsetSort = Object();

  EquipmentDirectoryState({
    this.allItems = const [],
    this.filteredItems = const [],
    this.searchQuery = '',
    this.sortColumn,
    this.sortAscending = true,
    this.selectedIds = const {},
    this.showOnlySelected = false,
    this.lastDeleted,
    this.focusedRowIndex,
    this.showBuildingInLocationColumn = true,
    this.searchSummary = CatalogSearchSummary.empty,
    this.ownerIdsByEquipment = const {},
    List<EquipmentColumn>? columnOrder,
    Set<String>? visibleColumnKeys,
  }) : columnOrder = _normalizeColumnOrder(columnOrder),
       visibleColumnKeys = _normalizeVisibleKeys(visibleColumnKeys);

  static List<EquipmentColumn> _normalizeColumnOrder(
    List<EquipmentColumn>? raw,
  ) {
    final order = <EquipmentColumn>[];
    final seen = <String>{};
    for (final c in raw ?? EquipmentColumn.all) {
      if (seen.add(c.key)) order.add(c);
    }
    for (final c in EquipmentColumn.all) {
      if (!seen.contains(c.key)) order.add(c);
    }
    return EquipmentColumn.pinSelectionFirst(order);
  }

  static Set<String> _normalizeVisibleKeys(Set<String>? raw) {
    if (raw != null && raw.isNotEmpty) {
      final s = <String>{};
      for (final k in raw) {
        if (EquipmentColumn.fromKey(k) != null) s.add(k);
      }
      if (s.isEmpty) {
        return {for (final c in EquipmentColumn.defaults) c.key};
      }
      return s;
    }
    return {for (final c in EquipmentColumn.defaults) c.key};
  }

  final List<EquipmentRow> allItems;
  final List<EquipmentRow> filteredItems;
  final String searchQuery;
  final EquipmentColumn? sortColumn;
  final bool sortAscending;
  final Set<int> selectedIds;

  /// Η λίστα δείχνει μόνο ό,τι έχει επιλεγεί. Σβήνει μόνη της μόλις αδειάσει η
  /// επιλογή — ο κανόνας ζει στο `catalog_selection_filter.dart`.
  final bool showOnlySelected;

  final List<EquipmentDeleteUndoEntry>? lastDeleted;
  final int? focusedRowIndex;

  /// Πλήρης σειρά όλων των στηλών (κρυφές παραμένουν στη λίστα).
  final List<EquipmentColumn> columnOrder;

  /// Ποια στήλη εμφανίζεται στον πίνακα.
  final Set<String> visibleColumnKeys;

  /// Πρόθεμα `[Κτίριο]` στη στήλη Τοποθεσία (πίνακας εξοπλισμού).
  final bool showBuildingInLocationColumn;

  /// Σύνοψη τρέχουσας αναζήτησης (πλήθος + ευρήματα σε κρυφά πεδία).
  final CatalogSearchSummary searchSummary;

  /// **Όλοι** οι κάτοχοι κάθε μηχανήματος, ταξινομημένοι. Η γραμμή του
  /// πίνακα δείχνει τον πρώτο· η καρτέλα χρειάζεται και τους υπόλοιπους, για
  /// να τους κρατήσει όπως είναι.
  final Map<int, List<int>> ownerIdsByEquipment;

  /// Ορατές στήλες κατά [columnOrder].
  List<EquipmentColumn> get orderedVisibleColumns => [
    for (final c in columnOrder)
      if (visibleColumnKeys.contains(c.key)) c,
  ];

  EquipmentDirectoryState copyWith({
    List<EquipmentRow>? allItems,
    List<EquipmentRow>? filteredItems,
    String? searchQuery,
    Object? sortColumn = _kUnsetSort,
    bool? sortAscending,
    Set<int>? selectedIds,
    bool? showOnlySelected,
    bool clearLastDeleted = false,
    List<EquipmentDeleteUndoEntry>? lastDeleted,
    int? focusedRowIndex,
    bool? showBuildingInLocationColumn,
    CatalogSearchSummary? searchSummary,
    Map<int, List<int>>? ownerIdsByEquipment,
    List<EquipmentColumn>? columnOrder,
    Set<String>? visibleColumnKeys,
  }) {
    return EquipmentDirectoryState(
      allItems: allItems ?? this.allItems,
      filteredItems: filteredItems ?? this.filteredItems,
      searchQuery: searchQuery ?? this.searchQuery,
      sortColumn: identical(sortColumn, _kUnsetSort)
          ? this.sortColumn
          : sortColumn as EquipmentColumn?,
      sortAscending: sortAscending ?? this.sortAscending,
      selectedIds: selectedIds ?? this.selectedIds,
      showOnlySelected: showOnlySelected ?? this.showOnlySelected,
      lastDeleted: clearLastDeleted ? null : (lastDeleted ?? this.lastDeleted),
      focusedRowIndex: focusedRowIndex ?? this.focusedRowIndex,
      showBuildingInLocationColumn:
          showBuildingInLocationColumn ?? this.showBuildingInLocationColumn,
      searchSummary: searchSummary ?? this.searchSummary,
      ownerIdsByEquipment: ownerIdsByEquipment ?? this.ownerIdsByEquipment,
      columnOrder: columnOrder ?? this.columnOrder,
      visibleColumnKeys: visibleColumnKeys ?? this.visibleColumnKeys,
    );
  }
}

/// Notifier: φόρτωση, φιλτράρισμα, ταξινόμηση, επιλογή, CRUD, undo, μαζική επεξεργασία.
class EquipmentDirectoryNotifier extends Notifier<EquipmentDirectoryState> {
  bool _equipmentLayoutHydrated = false;
  bool _loadInFlight = false;

  /// Σε unit tests (override → false) αποφεύγουμε `setSetting` χωρίς binding/βάση.
  bool get shouldPersistEquipmentLayout => true;

  Future<void> _refreshLookupCache() async {
    ref.invalidate(lookupServiceProvider);
    await ref.read(lookupServiceProvider.future);
    if (!ref.mounted) return;
  }

  Future<void> _afterEquipmentMutation({
    bool refreshUsers = true,
    bool refreshDepartments = false,
  }) async {
    await _refreshLookupCache();
    if (!ref.mounted) return;
    await load();
    if (!ref.mounted) return;
    await refreshDirectoryCaches(
      ref,
      users: refreshUsers,
      departments: refreshDepartments,
    );
  }

  String _cellTextForColumn(EquipmentRow row, EquipmentColumn col) {
    if (col.key == EquipmentColumn.location.key) {
      return equipmentRowLocationFormattedLine(
        row,
        showBuilding: state.showBuildingInLocationColumn,
      );
    }
    return col.displayValue(row);
  }

  Comparable? _sortComparableForRow(EquipmentRow row, EquipmentColumn col) {
    if (col.key == EquipmentColumn.location.key) {
      return equipmentRowLocationFormattedLine(
        row,
        showBuilding: state.showBuildingInLocationColumn,
      );
    }
    return col.sortValue?.call(row);
  }

  EquipmentColumn? _resolveSortColumn(String? key) {
    if (key == null || key.isEmpty) return null;
    final c = EquipmentColumn.fromKey(key);
    if (c == null || c.sortValue == null) return null;
    return c;
  }

  _EquipmentColumnLayout? _parseEquipmentLayoutFromJson(String raw) {
    final columns = parseCatalogColumnLayoutJson(
      raw,
      all: EquipmentColumn.all,
      defaultVisible: {for (final c in EquipmentColumn.defaults) c.key},
    );
    if (columns == null) return null;
    // Μόνο ο Εξοπλισμός θυμάται και την ταξινόμηση· η παλιά μορφή σκέτης
    // λίστας δεν την είχε.
    final decoded = jsonDecode(raw);
    final sk = decoded is Map ? decoded['sortColumn'] : null;
    final sa = decoded is Map ? decoded['sortAscending'] : null;
    return (
      order: columns.order,
      visible: columns.visible,
      sortKey: sk is String ? sk : null,
      sortAscending: sa is bool ? sa : true,
    );
  }

  Future<_EquipmentColumnLayout?> _readEquipmentLayoutFromSettings() async {
    final raw = await ScopedSettings.getString(
      ProfileSettingKeys.catalogEquipmentColumns,
    );
    if (raw == null || raw.trim().isEmpty) return null;
    return _parseEquipmentLayoutFromJson(raw);
  }

  Future<void> _persistEquipmentLayout() async {
    final s = state;
    final payload = jsonEncode({
      'order': s.columnOrder.map((c) => c.key).toList(),
      'visible': [
        for (final c in s.columnOrder)
          if (s.visibleColumnKeys.contains(c.key)) c.key,
      ],
      'sortColumn': s.sortColumn?.key,
      'sortAscending': s.sortAscending,
    });
    await ScopedSettings.setString(
      ProfileSettingKeys.catalogEquipmentColumns,
      payload,
    );
  }

  void _schedulePersistEquipmentLayout() {
    if (!shouldPersistEquipmentLayout) return;
    runBackgroundTask(_persistEquipmentLayout());
  }

  @override
  EquipmentDirectoryState build() {
    return EquipmentDirectoryState();
  }

  Future<List<Map<String, dynamic>>> getEquipmentRows() async {
    final db = await DatabaseHelper.instance.database;
    return EquipmentRepository(db).getAllEquipment();
  }

  Future<List<Map<String, dynamic>>> getUserRows() async {
    final db = await DatabaseHelper.instance.database;
    return UserRepository(db).getAllUsers();
  }

  Future<void> load() async {
    if (_loadInFlight) return;
    _loadInFlight = true;
    try {
      await _loadInternal();
    } finally {
      _loadInFlight = false;
    }
  }

  /// Ξαναδιαβάζει **μόνο τις στήλες** του τρέχοντος χρήστη, κρατώντας τις
  /// φορτωμένες εγγραφές.
  ///
  /// Ίδιο σκεπτικό με την αδελφή της στους Υπαλλήλους: στην «Αλλαγή χρήστη» η
  /// βάση δεν άλλαξε, οπότε τα δεδομένα μένουν — σκέτο `invalidate` θα άδειαζε
  /// τον πίνακα μπροστά στα μάτια του χρήστη.
  Future<void> reloadColumnLayoutForCurrentOperator() async {
    final parsed = await _readEquipmentLayoutFromSettings();
    _equipmentLayoutHydrated = true;
    if (!ref.mounted) return;
    final showBuildingInLocation = await SettingsService().windowUi
        .getEquipmentLocationShowBuilding();
    if (!ref.mounted) return;

    if (parsed != null) {
      state = state.copyWith(
        columnOrder: parsed.order,
        visibleColumnKeys: parsed.visible,
        sortColumn: _resolveSortColumn(parsed.sortKey),
        sortAscending: parsed.sortAscending,
        showBuildingInLocationColumn: showBuildingInLocation,
      );
    } else {
      // Χωρίς αποθηκευμένη επιλογή: προεπιλογές, ποτέ οι στήλες του
      // προηγούμενου χρήστη.
      final defaults = EquipmentDirectoryState();
      state = state.copyWith(
        columnOrder: defaults.columnOrder,
        visibleColumnKeys: defaults.visibleColumnKeys,
        showBuildingInLocationColumn: showBuildingInLocation,
      );
    }
    filterAndSort();
  }

  Future<void> _loadInternal() async {
    _EquipmentColumnLayout? parsed;
    if (!_equipmentLayoutHydrated) {
      parsed = await _readEquipmentLayoutFromSettings();
      _equipmentLayoutHydrated = true;
    }
    if (!ref.mounted) return;

    final showBuildingInLocation = await SettingsService().windowUi
        .getEquipmentLocationShowBuilding();
    if (!ref.mounted) return;

    final equipmentRows = await getEquipmentRows();
    if (!ref.mounted) return;
    final userRows = await getUserRows();
    if (!ref.mounted) return;
    final dbLoad = await DatabaseHelper.instance.database;
    final linkRows = await EquipmentRepository(dbLoad)
        .getAllUserEquipmentLinks();
    if (!ref.mounted) return;

    final usersMap = <int, UserModel>{};
    for (final map in userRows) {
      final u = UserModel.fromMap(map);
      if (u.id != null) usersMap[u.id!] = u;
    }

    final equipmentIdToUserIds = <int, List<int>>{};
    for (final row in linkRows) {
      final uid = row['user_id'] as int?;
      final eid = row['equipment_id'] as int?;
      if (uid == null || eid == null) continue;
      equipmentIdToUserIds.putIfAbsent(eid, () => []).add(uid);
    }
    for (final list in equipmentIdToUserIds.values) {
      list.sort();
    }

    final List<EquipmentRow> items = [];
    for (final eq in equipmentRows) {
      final equipment = EquipmentModel.fromMap(eq);
      final eid = equipment.id;
      UserModel? owner;
      if (eid != null) {
        // Κάτοχος της γραμμής = ο πρώτος ΕΝΕΡΓΟΣ: ο χάρτης έχει μόνο ενεργούς
        // υπαλλήλους, οπότε σύνδεσμος σε διαγραμμένο προσπερνιέται αντί να
        // αφήσει τη γραμμή «Χωρίς κάτοχο».
        for (final uid in equipmentIdToUserIds[eid] ?? const <int>[]) {
          owner = usersMap[uid];
          if (owner != null) break;
        }
      }
      items.add((equipment, owner));
    }

    if (parsed != null) {
      final sortCol = _resolveSortColumn(parsed.sortKey);
      state = state.copyWith(
        allItems: items,
        ownerIdsByEquipment: equipmentIdToUserIds,
        columnOrder: parsed.order,
        visibleColumnKeys: parsed.visible,
        sortColumn: sortCol,
        sortAscending: parsed.sortAscending,
        showBuildingInLocationColumn: showBuildingInLocation,
      );
    } else {
      state = state.copyWith(
        allItems: items,
        ownerIdsByEquipment: equipmentIdToUserIds,
        showBuildingInLocationColumn: showBuildingInLocation,
      );
    }
    filterAndSort();
  }

  Future<void> setEquipmentLocationShowBuilding(bool value) async {
    await SettingsService().windowUi.setEquipmentLocationShowBuilding(value);
    state = state.copyWith(showBuildingInLocationColumn: value);
    filterAndSort();
  }

  /// Τα γεγονότα μιας γραμμής για την αναζήτηση: ΟΛΕΣ οι στήλες, ορατές και
  /// κρυφές. Η αναζήτηση βρίσκει με βάση την εγγραφή, όχι τη διάταξη οθόνης —
  /// οι κρυφές απλώς «χρεώνονται» στη γραμμή αποτελεσμάτων.
  List<CatalogSearchFact> _searchFactsForRow(EquipmentRow row) {
    return [
      for (final col in state.columnOrder)
        if (col.key != EquipmentColumn.selection.key)
          CatalogSearchFact(
            label: col.label,
            // Το «–» των κενών κελιών δεν είναι περιεχόμενο προς εύρεση.
            text: col.key == EquipmentColumn.department.key
                ? equipmentOwnDepartmentName(row)
                : _cellTextForColumn(row, col),
            isVisible: state.visibleColumnKeys.contains(col.key),
          ),
      _lansweeperSearchFact(row.$1),
    ];
  }

  /// Το αναγνωριστικό με το οποίο ο εξοπλισμός ταξιδεύει στο Lansweeper.
  ///
  /// Δεν έχει στήλη στον πίνακα — γι' αυτό μπαίνει χωριστά από τον βρόχο των
  /// στηλών, ως κρυφό γεγονός.
  ///
  /// **Ρωτά την ίδια συνάρτηση που στέλνει την τιμή στο ticket**, αντί να
  /// διαβάζει το αποθηκευμένο πεδίο. Τα δύο διαφέρουν συχνά: το πεδίο είναι
  /// συνήθως κενό, και τότε ο κοινός κανόνας παράγει «PC» + κωδικό. Αν η
  /// αναζήτηση κοίταζε μόνο το πεδίο, η γραφή «PC3184» δεν θα έβρισκε τον
  /// εξοπλισμό 3184 — παρότι αυτή ακριβώς η τιμή φεύγει προς το Lansweeper.
  CatalogSearchFact _lansweeperSearchFact(EquipmentModel equipment) {
    return CatalogSearchFact(
      label: 'Αναγνωριστικό Lansweeper',
      text: equipment.lansweeperAssetTargetResolved()?.value ?? '',
      isVisible: false,
    );
  }

  void filterAndSort() {
    final idQuery = IdSearchQuery.parse(state.searchQuery);
    var list = state.allItems;

    var summary = CatalogSearchSummary.empty;
    if (!idQuery.isEmpty) {
      final builder = CatalogSearchSummaryBuilder();
      list = list.where((row) {
        if (!idQuery.matchesEntityId(row.$1.id)) return false;
        final result = evaluateCatalogSearchRow(
          _searchFactsForRow(row),
          idQuery.text,
        );
        builder.addMatch(result);
        return result.matches;
      }).toList();
      summary = builder.build();
    }

    final col = state.sortColumn;
    final asc = state.sortAscending;
    if (col != null && col.sortValue != null) {
      list = List<EquipmentRow>.from(list);
      list.sort((a, b) {
        final va = _sortComparableForRow(a, col);
        final vb = _sortComparableForRow(b, col);
        return _compareComparable(va, vb, ascending: asc);
      });
    }

    final selectionFilterOn = catalogSelectionFilterStaysOn(
      requested: state.showOnlySelected,
      selectedIds: state.selectedIds,
    );
    list = applyCatalogSelectionFilter(
      list,
      active: selectionFilterOn,
      selectedIds: state.selectedIds,
      idOf: (row) => row.$1.id,
    );

    final len = list.length;
    final idx = state.focusedRowIndex;
    final clamped = idx != null && idx >= len
        ? (len > 0 ? len - 1 : null)
        : idx;

    state = state.copyWith(
      filteredItems: list,
      showOnlySelected: selectionFilterOn,
      focusedRowIndex: clamped,
      searchSummary: summary,
    );
  }

  /// Ο διακόπτης «Δείξε μόνο τα επιλεγμένα» της κάτω μπάρας.
  ///
  /// Ανάβοντας, **καθαρίζει την αναζήτηση**: το ερώτημα είναι ακριβώς αυτό που
  /// έκρυψε τις προηγούμενες επιλογές, και το ζητούμενο εδώ είναι να φανεί
  /// ολόκληρη η συλλογή — όχι η τομή της με μια λέξη που έμεινε γραμμένη.
  void toggleShowOnlySelected() {
    final next = !state.showOnlySelected;
    state = state.copyWith(
      showOnlySelected: next,
      searchQuery: next ? '' : state.searchQuery,
    );
    filterAndSort();
  }

  /// Κείμενα με τη μία σειρά της εφαρμογής· οι απούσες τιμές μένουν στο
  /// τέλος και στη φθίνουσα σειρά.
  static int _compareComparable(
    Comparable? a,
    Comparable? b, {
    required bool ascending,
  }) {
    if ((a == null || a is String) && (b == null || b is String)) {
      return compareDisplayText(
        a as String?,
        b as String?,
        ascending: ascending,
      );
    }
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    final cmp = a.compareTo(b);
    return ascending ? cmp : -cmp;
  }

  void setFocusedRowIndex(int? index) {
    final len = state.filteredItems.length;
    final clamped = index == null || len == 0 ? null : index.clamp(0, len - 1);
    state = state.copyWith(focusedRowIndex: clamped);
  }

  /// Εστιάζει γραμμή στον τρέχοντα φιλτραρισμένο πίνακα αν υπάρχει `equipment.id`.
  void focusEquipmentById(int equipmentId) {
    final items = state.filteredItems;
    for (var i = 0; i < items.length; i++) {
      final id = items[i].$1.id;
      if (id != null && id == equipmentId) {
        setFocusedRowIndex(i);
        return;
      }
    }
  }

  void setSearchQuery(String q) {
    state = state.copyWith(searchQuery: q);
    filterAndSort();
  }

  void setSort(EquipmentColumn? column, bool ascending) {
    state = state.copyWith(sortColumn: column, sortAscending: ascending);
    filterAndSort();
    _schedulePersistEquipmentLayout();
  }

  void toggleSelection(int id) {
    if (!state.visibleColumnKeys.contains(EquipmentColumn.selection.key)) {
      return;
    }
    final next = Set<int>.from(state.selectedIds);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    state = state.copyWith(selectedIds: next);
    // Με ενεργό το φίλτρο η λίστα ΕΙΝΑΙ η επιλογή: ό,τι ξε-επιλέγεται πρέπει να
    // φύγει από την οθόνη την ίδια στιγμή.
    if (state.showOnlySelected) filterAndSort();
  }

  void clearSelection() {
    state = state.copyWith(selectedIds: {});
    if (state.showOnlySelected) filterAndSort();
  }

  void updateVisibleColumns(List<EquipmentColumn> newList) {
    if (newList.isEmpty) return;
    final pinned = EquipmentColumn.pinSelectionFirst(newList);
    final keys = {for (final c in pinned) c.key};
    final merged = mergeEquipmentVisibleOrderIntoColumnOrder(
      state.columnOrder,
      pinned,
      keys,
    );
    state = state.copyWith(columnOrder: merged, visibleColumnKeys: keys);
    filterAndSort();
    _schedulePersistEquipmentLayout();
  }

  /// Αλλαγή σειράς στο διάλογος Στήλες (δείκτες χωρίς τη στήλη [EquipmentColumn.selection]).
  void reorderEquipmentColumns(int oldIndex, int newIndex) {
    final sel = EquipmentColumn.selection;
    final full = List<EquipmentColumn>.from(state.columnOrder);
    final rest = full.where((c) => c.key != sel.key).toList();
    final item = rest.removeAt(oldIndex);
    rest.insert(newIndex, item);
    final newOrder = EquipmentColumn.pinSelectionFirst([sel, ...rest]);
    state = state.copyWith(columnOrder: newOrder);
    _schedulePersistEquipmentLayout();
  }

  /// Μετακίνηση ορατών στηλών (chips): ενημερώνει [columnOrder] διατηρώντας τις κρυφές.
  void reorderColumn(int oldIndex, int newIndex) {
    final visible = state.orderedVisibleColumns;
    final list = List<EquipmentColumn>.from(visible);
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    final pinned = EquipmentColumn.pinSelectionFirst(list);
    final merged = mergeEquipmentVisibleOrderIntoColumnOrder(
      state.columnOrder,
      pinned,
      state.visibleColumnKeys,
    );
    state = state.copyWith(columnOrder: merged);
    _schedulePersistEquipmentLayout();
  }

  void setEquipmentColumnVisible(EquipmentColumn col, bool visible) {
    var keys = Set<String>.from(state.visibleColumnKeys);
    if (visible) {
      keys.add(col.key);
    } else {
      keys.remove(col.key);
    }
    if (keys.isEmpty) {
      keys = {for (final c in EquipmentColumn.defaults) c.key};
    }
    final keepSelection = keys.contains(EquipmentColumn.selection.key);
    state = state.copyWith(
      visibleColumnKeys: keys,
      selectedIds: keepSelection ? state.selectedIds : {},
      columnOrder: EquipmentColumn.pinSelectionFirst(
        List<EquipmentColumn>.from(state.columnOrder),
      ),
    );
    filterAndSort();
    _schedulePersistEquipmentLayout();
  }

  void toggleColumn(EquipmentColumn col) {
    final on = state.visibleColumnKeys.contains(col.key);
    setEquipmentColumnVisible(col, !on);
  }

  bool hasDuplicateCode(String code, {int? excludeId}) {
    for (final row in state.allItems) {
      if (excludeId != null && row.$1.id == excludeId) continue;
      if (row.$1.hasCode(code)) return true;
    }
    return false;
  }

  /// Ο κωδικός ΑΛΛΟΥ μηχανήματος που δείχνει τον ίδιο στόχο απομακρυσμένης
  /// για το ίδιο εργαλείο — `null` όταν η τιμή είναι μοναδική.
  ///
  /// Οι ιστορικές τιμές (`__stash_`) δεν μετρούν: δεν είναι ενεργοί στόχοι.
  /// Η σύγκριση αγνοεί πεζά/κεφαλαία, όπως και οι διευθύνσεις δικτύου.
  String? equipmentCodeSharingRemoteTarget(
    String toolParamKey,
    String value, {
    int? excludeId,
  }) {
    final target = value.trim().toLowerCase();
    if (target.isEmpty) return null;
    if (int.tryParse(toolParamKey) == null) return null;

    for (final row in state.allItems) {
      final item = row.$1;
      if (excludeId != null && item.id == excludeId) continue;
      final other = (item.remoteParams[toolParamKey] ?? '').trim();
      if (other.toLowerCase() != target) continue;
      final code = (item.code ?? '').trim();
      return code.isEmpty ? 'χωρίς κωδικό' : code;
    }
    return null;
  }

  Future<void> addEquipment(EquipmentModel eq, {int? ownerUserId}) async {
    _settlePendingBulkUndo();
    final dbEq = await DatabaseHelper.instance.database;
    final equipment = EquipmentRepository(dbEq);
    // Εξοπλισμός, Ιστορικό και κάτοχος μαζί ή καθόλου: διακοπή ανάμεσα θα
    // άφηνε νέο μηχάνημα χωρίς κάτοχο και χωρίς καμία ειδοποίηση.
    await dbEq.transaction((txn) async {
      final id = await equipment.insertEquipmentFromMap(
        eq.toMap(),
        executor: txn,
      );
      if (ownerUserId != null) {
        await equipment.replaceEquipmentUsers(id, [ownerUserId], executor: txn);
      }
    });
    await _afterEquipmentMutation();
  }

  /// Ό,τι γράφει η καρτέλα εξοπλισμού, σε ΜΙΑ διατύπωση.
  ///
  /// Η καρτέλα γράφεται ΟΛΟΚΛΗΡΗ: το `toMap` παραλείπει τα null κλειδιά, οπότε
  /// χωρίς τη ρητή συμπλήρωση το άδειασμα Σημειώσεων δεν έφτανε ποτέ στη
  /// βάση — η παλιά τιμή έμενε σιωπηλά.
  static Map<String, dynamic> equipmentWriteMap(EquipmentModel eq) =>
      eq.toMap()..['notes'] = eq.notes;

  /// Οι κάτοχοι του μηχανήματος τη στιγμή που ανοίγει η καρτέλα — **όλοι**,
  /// όχι μόνο ο [shownOwnerId] που δείχνει. Χωρίς αυτούς, μηχάνημα με δύο
  /// κατόχους φαινόταν «αλλαγμένο από άλλον» σε κάθε αποθήκευση, και το
  /// «Κράτα τη δική μου αλλαγή» έσβηνε σιωπηλά τον δεύτερο κάτοχο.
  List<int> cardOwnersAtOpen(int? equipmentId, {int? shownOwnerId}) {
    final loaded = equipmentId == null
        ? const <int>[]
        : state.ownerIdsByEquipment[equipmentId] ?? const <int>[];
    if (shownOwnerId != null && !loaded.contains(shownOwnerId)) {
      return List<int>.unmodifiable([...loaded, shownOwnerId]..sort());
    }
    return List<int>.unmodifiable(loaded);
  }

  /// Οι κάτοχοι μετά την αποθήκευση της καρτέλας: αλλάζει **μόνο** ο κάτοχος
  /// που δείχνει η καρτέλα ([shown] → [chosen])· οι υπόλοιποι μένουν όπως
  /// ήταν (απόφαση Διευθυντή 03/10).
  static List<int> ownersAfterCardEdit({
    required List<int> atOpen,
    required int? shown,
    required int? chosen,
  }) {
    final owners = [...atOpen];
    if (shown != null) owners.remove(shown);
    if (chosen != null && !owners.contains(chosen)) owners.add(chosen);
    return owners..sort();
  }

  /// Αποθηκεύει την καρτέλα εξοπλισμού.
  ///
  /// Το [expected] είναι η καρτέλα **όπως τη φόρτωσε η φόρμα**, και το
  /// [ownersAtOpen] **όλοι** οι κάτοχοι εκείνη τη στιγμή. Η χρέωση μπαίνει
  /// στη σύγκριση όπως όλα τα άλλα: η καρτέλα την ξαναγράφει ολόκληρη, οπότε
  /// χωρίς αφετηρία μια διόρθωση σημειώσεων θα ξεχρέωνε αμίλητα τον υπάλληλο
  /// που μόλις χρέωσε ο συνάδελφος. Από τους κατόχους αλλάζει μόνο ο
  /// [shownOwnerUserId] → [ownerUserId]· βλ. [ownersAfterCardEdit].
  Future<void> updateEquipment(
    EquipmentModel eq, {
    required EquipmentModel? expected,
    required List<int> ownersAtOpen,
    bool force = false,
    int? ownerUserId,
    int? shownOwnerUserId,

    /// Ο χρήστης απάντησε «Μεταφορά» στο «Κοινό μηχάνημα»: το μηχάνημα πάει
    /// στον [ownerUserId] και φεύγει από τους υπόλοιπους κατόχους.
    bool releaseOtherOwners = false,
  }) async {
    _settlePendingBulkUndo();
    if (eq.id == null) {
      throw ArgumentError.value(eq.id, 'eq.id', 'updateEquipment requires id');
    }
    final dbUp = await DatabaseHelper.instance.database;
    final equipment = EquipmentRepository(dbUp);
    // Όταν ο φρουρός μπλοκάρει, η λίστα ΔΕΝ επιτρέπεται να μείνει όπως ήταν:
    // η αφετηρία της επόμενης προσπάθειας βγαίνει από εδώ, οπότε μια
    // μπαγιάτικη λίστα θα ξαναγεννούσε ακριβώς την ίδια διένεξη — ο χρήστης
    // κλειδωνόταν σε ατέρμονη επανάληψη, χωρίς τρόπο να ξεμπλοκάρει.
    try {
      await equipment.updateEquipment(
        eq.id!,
        <String, dynamic>{
          ...equipmentWriteMap(eq),
          'owner': releaseOtherOwners
              ? <int>[?ownerUserId]
              : ownersAfterCardEdit(
                  atOpen: ownersAtOpen,
                  shown: shownOwnerUserId,
                  chosen: ownerUserId,
                ),
        },
        expected: expected == null
            ? null
            : _conflictBaseline(expected, ownersAtOpen),
        force: force,
      );
    } on DirectoryStaleException {
      await load();
      rethrow;
    }
    await _afterEquipmentMutation();
  }

  /// Άλλαξε κάποιος άλλος την καρτέλα από τότε που άνοιξε η φόρμα; Μόνο
  /// ανάγνωση — για την ερώτηση «Κάποιος πρόλαβε» **πριν** από τις εγγραφές
  /// της αποθήκευσης.
  Future<DirectorySaveConflict?> equipmentStaleConflict(
    EquipmentModel expected, {
    required List<int> ownersAtOpen,
  }) async {
    final id = expected.id;
    if (id == null) return null;
    final db = await DatabaseHelper.instance.database;
    return EquipmentRepository(db)
        .staleConflict(id, expected: _conflictBaseline(expected, ownersAtOpen));
  }

  /// Η αφετηρία χτίζεται από την ΙΔΙΑ συνάρτηση με ό,τι γράφεται: έτσι τα
  /// κλειδιά ταιριάζουν πάντα και κανένα πεδίο δεν μένει αφύλακτο επειδή
  /// ξεχάστηκε σε δεύτερο κατάλογο.
  static Map<String, Object?> _conflictBaseline(
    EquipmentModel expected,
    List<int> ownersAtOpen,
  ) => <String, Object?>{
    ...equipmentWriteMap(expected),
    'owner': EquipmentRepository.ownersFingerprint(ownersAtOpen),
  };

  /// Διαγράφει την επιλογή, ή μόνο τα [onlyIds] όταν δίνονται.
  ///
  /// Το [onlyIds] υπάρχει επειδή ο χρήστης μπορεί να αφαίρεσε στοιχεία μέσα
  /// στην προεπισκόπηση: αυτά **δεν** διαγράφονται αλλά μένουν επιλεγμένα, για
  /// να τα χειριστεί αμέσως μετά.
  Future<void> deleteSelected({Set<int>? onlyIds}) async {
    if (state.selectedIds.isEmpty) return;
    final targetIds = onlyIds ?? state.selectedIds;
    if (targetIds.isEmpty) return;
    _settlePendingBulkUndo();
    final toProcess = state.allItems
        .where((row) => row.$1.id != null && targetIds.contains(row.$1.id))
        .toList();
    final undo = <EquipmentDeleteUndoEntry>[];

    final dbDel = await DatabaseHelper.instance.database;
    final equipment = EquipmentRepository(dbDel);
    final departments = DepartmentRepository(dbDel);
    await dbDel.transaction((txn) async {
      for (final row in toProcess) {
        final eq = row.$1;
        final owner = row.$2;
        final eid = eq.id;
        if (eid == null) continue;

        final linkCount = await equipment.countUsersLinkedToEquipment(
          eid,
          executor: txn,
        );
        String? deptName;
        if (owner == null && eq.departmentId != null) {
          deptName = await departments.getDepartmentNameById(
            eq.departmentId!,
            executor: txn,
          );
        }

        if (linkCount > 1 && owner?.id == null) {
          final ownersBefore = await equipment.ownerIdsOf(eid, executor: txn);
          await equipment.deleteEquipments([eid], executor: txn);
          final code = _equipmentCodeForMessage(eq);
          undo.add(
            EquipmentDeleteUndoEntry(
              equipmentId: eid,
              equipmentSnapshot: eq,
              ownerSnapshot: null,
              unlinkedUserId: null,
              ownerIdsBefore: ownersBefore,
              feedbackLine:
                  'Διαγράφηκε ο εξοπλισμός: $code από τον οργανισμό σας',
            ),
          );
          continue;
        }

        if (linkCount > 1 && owner?.id != null) {
          await equipment.unlinkUserFromEquipment(
            owner!.id!,
            eid,
            executor: txn,
          );
          undo.add(
            EquipmentDeleteUndoEntry(
              equipmentId: eid,
              equipmentSnapshot: eq,
              ownerSnapshot: owner,
              unlinkedUserId: owner.id,
              feedbackLine: _equipmentDeleteFeedbackLine(
                unlinkOnly: true,
                equipment: eq,
                owner: owner,
                departmentName: deptName,
              ),
            ),
          );
        } else {
          final ownersBefore = await equipment.ownerIdsOf(eid, executor: txn);
          await equipment.deleteEquipments([eid], executor: txn);
          undo.add(
            EquipmentDeleteUndoEntry(
              equipmentId: eid,
              equipmentSnapshot: eq,
              ownerSnapshot: owner,
              unlinkedUserId: null,
              ownerIdsBefore: ownersBefore,
              feedbackLine: _equipmentDeleteFeedbackLine(
                unlinkOnly: false,
                equipment: eq,
                owner: owner,
                departmentName: deptName,
              ),
            ),
          );
        }
      }
    });

    // Ό,τι επέλεξε ο χρήστης και ΔΕΝ διαγράφηκε μένει επιλεγμένο.
    final survivingSelection = state.selectedIds
        .where((id) => !targetIds.contains(id))
        .toSet();
    state = state.copyWith(selectedIds: survivingSelection, lastDeleted: undo);
    await _afterEquipmentMutation();
  }

  Future<void> undoLastDelete() async {
    _settlePendingBulkUndo();
    final list = state.lastDeleted;
    if (list == null || list.isEmpty) return;
    final dbUndo = await DatabaseHelper.instance.database;
    final equipment = EquipmentRepository(dbUndo);
    // Ο Κατάλογος ξανά όπως ήταν: μηχανήματα ΚΑΙ οι κάτοχοί τους, σε μία
    // συναλλαγή — μισή αναίρεση θα άφηνε μηχάνημα «κανενός».
    await dbUndo.transaction((txn) async {
      for (final e in list.reversed) {
        if (e.wasUnlinkOnly) {
          await equipment.linkUserToEquipment(
            e.unlinkedUserId!,
            e.equipmentId,
            executor: txn,
          );
          continue;
        }
        await equipment.restoreEquipments([e.equipmentId], executor: txn);
        for (final ownerId in e.ownerIdsBefore) {
          await equipment.linkUserToEquipment(
            ownerId,
            e.equipmentId,
            executor: txn,
          );
        }
      }
    });
    state = state.copyWith(clearLastDeleted: true);
    await _afterEquipmentMutation();
  }

  /// Νέα μεταβολή καταλόγου = σιωπηλή οριστικοποίηση της εκκρεμούς προσφοράς
  /// αναίρεσης (αναίρεση πάνω από νεότερες αλλαγές θα τις πατούσε).
  void _settlePendingBulkUndo() {
    ref.read(pendingBulkUndoProvider.notifier).settleSilently();
  }

  /// Κοινό φινάλε μαζικής ενέργειας: η πράξη έχει ήδη ολοκληρωθεί ατομικά·
  /// εδώ ανανεώνονται τα caches και δημοσιεύεται η προσφορά αναίρεσης.
  Future<void> _finishBulkAction(
    String message,
    BulkActionUndoRecord record,
  ) async {
    state = state.copyWith(selectedIds: {});
    await _afterEquipmentMutation(refreshDepartments: true);
    if (!ref.mounted) return;
    ref
        .read(pendingBulkUndoProvider.notifier)
        .offer(
          scope: BulkUndoScope.equipment,
          message: message,
          record: record,
        );
  }

  Future<void> _runBulkAction(
    String message,
    Future<BulkActionUndoRecord> Function(DatabaseExecutor txn, Database db)
    apply,
  ) async {
    _settlePendingBulkUndo();
    final db = await DatabaseHelper.instance.database;
    late BulkActionUndoRecord record;
    await db.transaction((txn) async {
      record = await apply(txn, db);
    });
    await _finishBulkAction(message, record);
  }

  /// Μαζική μεταφορά εξοπλισμού σε τμήμα (μία ατομική συναλλαγή).
  Future<void> applyBulkTransfer(BulkEquipmentTransferPlan plan) async {
    if (!plan.hasWork) return;
    await _runBulkAction(
      bulkEquipmentTransferResultMessage(plan),
      (txn, db) => applyBulkEquipmentTransferInTxn(txn, db, plan),
    );
  }

  /// Μαζική ανάθεση κατόχου· το τμήμα ακολουθεί τον νέο κάτοχο.
  Future<void> applyBulkOwner(BulkEquipmentOwnerPlan plan) async {
    if (!plan.hasWork) return;
    await _runBulkAction(
      bulkEquipmentOwnerResultMessage(plan),
      (txn, db) => applyBulkEquipmentOwnerInTxn(txn, db, plan),
    );
  }

  /// Μαζική εγγραφή απλής στήλης (τοποθεσία, σημειώσεις, κύριο εργαλείο).
  Future<void> applyBulkField({
    required List<EquipmentRow> rows,
    required String column,
    required Object? value,
    required String message,
    BulkEquipmentNotesMode? notesMode,
  }) async {
    if (rows.isEmpty) return;
    await _runBulkAction(
      message,
      (txn, db) => applyBulkEquipmentFieldInTxn(
        txn,
        db,
        rows: rows,
        column: column,
        value: value,
        notesMode: notesMode,
      ),
    );
  }

  /// Μαζικός καθαρισμός πεδίου εξοπλισμού.
  Future<void> applyBulkClear(BulkEquipmentClearPlan plan) async {
    if (!plan.hasWork) return;
    await _runBulkAction(
      bulkEquipmentClearResultMessage(plan),
      (txn, db) => applyBulkEquipmentClearInTxn(txn, db, plan),
    );
  }

  /// Εκτελεί την εκκρεμή αναίρεση μαζικής ενέργειας (πλήρης επαναφορά).
  Future<void> undoPendingBulkAction() async {
    final record = ref.read(pendingBulkUndoProvider.notifier).takeForUndo();
    if (record == null) return;
    final db = await DatabaseHelper.instance.database;
    await applyBulkActionUndo(db, record);
    if (!ref.mounted) return;
    await _afterEquipmentMutation(refreshDepartments: true);
  }
}

final equipmentDirectoryProvider =
    NotifierProvider<EquipmentDirectoryNotifier, EquipmentDirectoryState>(
      EquipmentDirectoryNotifier.new,
    );
