import 'dart:convert';

import '../../../core/models/remote_tool.dart';
import '../../../core/models/remote_tool_role.dart';
import '../../../core/services/lansweeper_asset_target.dart';
import '../../../core/utils/search_text_normalizer.dart';
import '../utils/equipment_remote_param_key.dart';
import '../utils/vnc_remote_target.dart';

/// Μοντέλο εξοπλισμού (πίνακας equipment): id, code_equipment, notes,
/// remote_params (JSON με κλειδιά `<remote_tools.id>`), default_remote_tool,
/// department_id / location.
class EquipmentModel {
  EquipmentModel({
    this.id,
    this.code,
    this.notes,
    Map<String, String> remoteParams = const {},
    this.defaultRemoteTool,
    this.departmentId,
    this.location,
    this.lansweeperAssetName,
    this.lansweeperAssetId,
    this.isDeleted = false,
  }) : remoteParams = Map<String, String>.unmodifiable(
         Map<String, String>.from(remoteParams),
       );

  final int? id;

  /// Κωδικός εξοπλισμού (από στήλη code_equipment).
  final String? code;
  final String? notes;

  /// Παράμετροι ανά εργαλείο (κλειδί = `remote_tools.id` ως string).
  final Map<String, String> remoteParams;

  /// Προεπιλεγμένο εργαλείο απομακρυσμένης σύνδεσης (`remote_tools.id`).
  final String? defaultRemoteTool;

  /// Τμήμα απευθείας στον εξοπλισμό (πίνακας `departments`)· όταν λείπει κάτοχος.
  final int? departmentId;

  /// Τοποθεσία απευθείας στον εξοπλισμό (`equipment.location`).
  final String? location;

  /// Όνομα asset στο Lansweeper (`equipment.lansweeper_asset_name`).
  /// Κενό = ισχύει ο κοινός κανόνας του VNC («PC + κωδικός», IP μένει IP) —
  /// βλ. [lansweeperAssetTargetResolved].
  final String? lansweeperAssetName;

  /// Ο αριθμός της σελίδας του μηχανήματος στο Lansweeper
  /// (`equipment.lansweeper_asset_id`, το `AssetID=` της διεύθυνσης).
  final int? lansweeperAssetId;
  final bool isDeleted;

  /// Στόχος `AddAsset` για ticket Lansweeper: η αποθηκευμένη τιμή αν υπάρχει,
  /// αλλιώς ο κοινός κανόνας του VNC από τον κωδικό (βλ.
  /// [lansweeperAssetTargetFor]). Null = δεν συνδέεται εξοπλισμός.
  LansweeperAssetTarget? lansweeperAssetTargetResolved() =>
      lansweeperAssetTargetFor(
        storedAssetName: lansweeperAssetName,
        equipmentCode: code,
      );

  /// Για εμφάνιση σε λίστες: ο κωδικός. Ο εξοπλισμός περιγράφεται μόνο από
  /// τον κωδικό του — ο τύπος (Υπολογιστής, Εκτυπωτής) καταργήθηκε 19/11/2026·
  /// το «τι είναι» μια συσκευή το λέει πια ο χάρτης.
  String get displayLabel => code?.trim() ?? '';

  /// Έχει αυτό το μηχάνημα τον κωδικό [text]; Κεφαλαία και τόνοι δεν μετρούν,
  /// τα σύμβολα ναι.
  bool hasCode(String text) {
    final key = SearchTextNormalizer.normalizeForSearch(text);
    return key.isNotEmpty &&
        SearchTextNormalizer.normalizeForSearch(code ?? '') == key;
  }

  /// Το κείμενο που γράφει στο πεδίο Εξοπλισμού της κλήσης η επιλογή του.
  String get selectorFieldText => displayLabel;

  String? paramForTool(RemoteTool tool) {
    final v = remoteParams[tool.id.toString()]?.trim();
    if (v != null && v.isNotEmpty) return v;
    return null;
  }

  /// Πρώτο επιλεγμένο εργαλείο κατά σειρά ταξινόμησης — ίδια λογική με chips στη φόρμα.
  int? effectiveDefaultRemoteToolId(List<RemoteTool> catalog) {
    final selected = <RemoteTool>[];
    for (final entry in remoteParams.entries) {
      if (EquipmentRemoteParamKey.isReservedKey(entry.key)) continue;
      if (entry.value.trim().isEmpty) continue;
      final id = int.tryParse(entry.key);
      if (id == null) continue;
      for (final t in catalog) {
        if (t.id == id) {
          selected.add(t);
          break;
        }
      }
    }
    selected.sort((a, b) {
      final cmp = a.sortOrder.compareTo(b.sortOrder);
      if (cmp != 0) return cmp;
      return a.name.compareTo(b.name);
    });
    return selected.isEmpty ? null : selected.first.id;
  }

  /// Αληθές όταν το αποθηκευμένο `default_remote_tool` δεν ταιριάζει με το effective.
  bool hasInconsistentDefaultRemoteTool(List<RemoteTool> catalog) {
    final storedId = int.tryParse(defaultRemoteTool?.trim() ?? '');
    if (storedId == null) return false;
    return storedId != effectiveDefaultRemoteToolId(catalog);
  }

  /// Το «κύριο» εργαλείο που εμφανίζεται στη λίστα, **υπολογιζόμενο** (όχι από το
  /// αποθηκευμένο `default_remote_tool`): αποκλειστικό εργαλείο ανά εξοπλισμό αν έχει
  /// οριστεί και υπάρχει στον κατάλογο, αλλιώς το πρώτο με παράμετρο κατά σειρά
  /// ταξινόμησης ([effectiveDefaultRemoteToolId]).
  int? displayPrimaryRemoteToolId(List<RemoteTool> catalog) {
    final exclusiveId = EquipmentRemoteParamKey.exclusiveToolIdFrom(
      remoteParams,
    );
    if (exclusiveId != null) {
      for (final t in catalog) {
        if (t.id == exclusiveId) return exclusiveId;
      }
    }
    return effectiveDefaultRemoteToolId(catalog);
  }

  RemoteTool? _preferredToolForRole(List<RemoteTool> tools, ToolRole role) {
    final prefId = int.tryParse(defaultRemoteTool?.trim() ?? '');
    if (prefId != null) {
      for (final t in tools) {
        if (t.id == prefId && t.role == role) return t;
      }
    }
    for (final t in tools) {
      if (t.role == role) return t;
    }
    return null;
  }

  /// VNC / `vnc_host`: τιμή από `remote_params[<tool.id>]`· αλλιώς κωδικός + πρόθεμα `PC`.
  String vncLikeTargetResolved(RemoteTool? forTool) {
    const prefix = 'PC';
    if (forTool != null) {
      final byId = paramForTool(forTool);
      if (byId != null) {
        final resolved = VncRemoteTarget.resolveValidVncHost(
          byId,
          prefix: prefix,
        );
        if (resolved != null) return resolved;
      }
    }
    final c = code?.trim();
    if (c != null && c.isNotEmpty) {
      final resolved = VncRemoteTarget.resolveValidVncHost(c, prefix: prefix);
      if (resolved != null) return resolved;
    }
    return 'Άγνωστο';
  }

  String vncTargetResolved(List<RemoteTool> tools) =>
      vncLikeTargetResolved(_preferredToolForRole(tools, ToolRole.vnc));

  String? rdpHostResolved(List<RemoteTool> tools) {
    final rdpTool = _preferredToolForRole(tools, ToolRole.rdp);
    if (rdpTool == null) return null;
    return paramForTool(rdpTool);
  }

  String? anydeskIdResolved(List<RemoteTool> tools) {
    final adTool = _preferredToolForRole(tools, ToolRole.anydesk);
    if (adTool == null) return null;
    return paramForTool(adTool);
  }

  static Map<String, String> _parseRemoteParamsColumn(Object? raw) {
    if (raw == null) return {};
    final s = raw is String ? raw.trim() : raw.toString().trim();
    if (s.isEmpty) return {};
    try {
      final decoded = jsonDecode(s);
      if (decoded is! Map) return {};
      final out = <String, String>{};
      decoded.forEach((k, v) {
        if (k == null || v == null) return;
        final key = k.toString().trim();
        if (key.isEmpty) return;
        out[key] = v.toString();
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  factory EquipmentModel.fromMap(Map<String, dynamic> map) {
    final parsed = _parseRemoteParamsColumn(map['remote_params']);
    return EquipmentModel(
      id: map['id'] as int?,
      code: (map['code_equipment'] ?? map['code']) as String?,
      notes: map['notes'] as String?,
      remoteParams: Map<String, String>.unmodifiable(parsed),
      defaultRemoteTool: map['default_remote_tool'] as String?,
      departmentId: map['department_id'] as int?,
      location: map['location'] as String?,
      lansweeperAssetName: map['lansweeper_asset_name'] as String?,
      lansweeperAssetId: map['lansweeper_asset_id'] as int?,
      isDeleted: (map['is_deleted'] as int?) == 1,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (code != null) 'code_equipment': code,
      if (notes != null) 'notes': notes,
      'default_remote_tool': defaultRemoteTool,
      'department_id': departmentId,
      'location': location,
      'lansweeper_asset_name': lansweeperAssetName,
      'lansweeper_asset_id': lansweeperAssetId,
      'is_deleted': isDeleted ? 1 : 0,
      'remote_params': remoteParams.isEmpty ? null : jsonEncode(remoteParams),
    };
  }

  /// Αντίγραφο με αλλαγμένα πεδία. **Δεν μπορεί να σβήσει πεδίο:** το κενό
  /// (`null`) σημαίνει «κράτα την παλιά τιμή», οπότε `copyWith(location: null)`
  /// αφήνει την τοποθεσία ως είχε — σιωπηλά. Αν χρειαστεί μηδενισμός, ακολούθησε
  /// το μοτίβο του [DepartmentModel.copyWith], που ξεχωρίζει το «δεν το άγγιξα»
  /// από το «θέλω να το σβήσω».
  EquipmentModel copyWith({
    int? id,
    String? code,
    String? notes,
    Map<String, String>? remoteParams,
    String? defaultRemoteTool,
    int? departmentId,
    String? location,
    String? lansweeperAssetName,
    int? lansweeperAssetId,
    bool? isDeleted,
  }) {
    final nextRemote = remoteParams ?? this.remoteParams;
    return EquipmentModel(
      id: id ?? this.id,
      code: code ?? this.code,
      notes: notes ?? this.notes,
      remoteParams: Map<String, String>.from(nextRemote),
      defaultRemoteTool: defaultRemoteTool ?? this.defaultRemoteTool,
      departmentId: departmentId ?? this.departmentId,
      location: location ?? this.location,
      lansweeperAssetName: lansweeperAssetName ?? this.lansweeperAssetName,
      lansweeperAssetId: lansweeperAssetId ?? this.lansweeperAssetId,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
