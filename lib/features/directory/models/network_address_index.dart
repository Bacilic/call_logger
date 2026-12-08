import '../../../core/models/floor_plan_object.dart';
import '../../../core/models/floor_plan_object_kind.dart';
import '../../../core/models/remote_tool.dart';
import '../../../core/models/remote_tool_role.dart';
import '../../calls/models/equipment_model.dart';

/// Πού ζει ο κάτοχος μιας διεύθυνσης δικτύου.
enum NetworkAddressOwnerKind { mapDevice, catalogEquipment }

/// Ένα μηχάνημα που έχει γραμμένη μια διεύθυνση (IP ή όνομα υπολογιστή).
class NetworkAddressOwner {
  const NetworkAddressOwner({
    required this.kind,
    required this.id,
    required this.label,
  });

  final NetworkAddressOwnerKind kind;
  final int id;

  /// Πώς το βλέπει ο χρήστης: το όνομα της συσκευής ή ο κωδικός του
  /// μηχανήματος.
  final String label;

  /// Η προειδοποίηση κάτω από το πεδίο όταν η διεύθυνση είναι ήδη αυτού.
  String get clashHint => switch (kind) {
    NetworkAddressOwnerKind.mapDevice =>
      'Η ίδια διεύθυνση υπάρχει ήδη στη συσκευή «$label» του χάρτη — '
          'ένα από τα δύο έχει λάθος IP',
    NetworkAddressOwnerKind.catalogEquipment =>
      'Η ίδια διεύθυνση υπάρχει ήδη στο μηχάνημα «$label» του Καταλόγου — '
          'ένα από τα δύο έχει λάθος IP',
  };
}

/// Είναι η παράμετρος του [tool] διεύθυνση υπολογιστή; Το VNC πάντα· το RDP
/// μόνο όταν δεν παίρνει αρχείο σύνδεσης. Το AnyDesk κρατά δικό του κωδικό.
bool remoteToolTakesNetworkAddress(RemoteTool tool) =>
    tool.role == ToolRole.vnc ||
    (tool.role == ToolRole.rdp && !tool.acceptsFileParam);

/// Όλες οι διευθύνσεις του νοσοκομείου, από τον χάρτη και τον Κατάλογο μαζί.
///
/// Μία διεύθυνση ανήκει σε ένα μηχάνημα, όπου κι αν είναι γραμμένη: αν τη
/// γράψεις σε άλλο, ένα από τα δύο έχει λάθος. Η σύγκριση αγνοεί κεφαλαία και
/// κενά στις άκρες.
class NetworkAddressIndex {
  const NetworkAddressIndex._(this._owners);

  /// Χωρίς δεδομένα — καμία προειδοποίηση.
  static const empty = NetworkAddressIndex._({});

  factory NetworkAddressIndex.build({
    required Iterable<FloorPlanObject> mapDevices,
    required Map<int, FloorPlanObjectKind> kinds,
    required Iterable<EquipmentModel> equipment,
    required Iterable<RemoteTool> tools,
  }) {
    final owners = <String, List<NetworkAddressOwner>>{};
    void add(String? address, NetworkAddressOwner owner) {
      final key = normalize(address ?? '');
      if (key.isEmpty) return;
      final list = owners.putIfAbsent(key, () => []);
      // Το ίδιο μηχάνημα με την ίδια διεύθυνση σε δύο εργαλεία μετρά μία φορά.
      if (list.any((o) => o.kind == owner.kind && o.id == owner.id)) return;
      list.add(owner);
    }

    for (final device in mapDevices) {
      final name = device.name?.trim() ?? '';
      add(
        device.ip,
        NetworkAddressOwner(
          kind: NetworkAddressOwnerKind.mapDevice,
          id: device.id,
          label: name.isNotEmpty ? name : (kinds[device.kindId]?.name ?? '—'),
        ),
      );
    }

    final addressKeys = [
      for (final tool in tools)
        if (remoteToolTakesNetworkAddress(tool)) tool.id.toString(),
    ];
    for (final item in equipment) {
      final id = item.id;
      if (id == null || item.isDeleted) continue;
      final code = item.code?.trim() ?? '';
      final owner = NetworkAddressOwner(
        kind: NetworkAddressOwnerKind.catalogEquipment,
        id: id,
        label: code.isEmpty ? 'χωρίς κωδικό' : code,
      );
      for (final key in addressKeys) {
        add(item.remoteParams[key], owner);
      }
    }
    return NetworkAddressIndex._(owners);
  }

  final Map<String, List<NetworkAddressOwner>> _owners;

  static String normalize(String address) => address.trim().toLowerCase();

  /// Ποιο **άλλο** μηχάνημα έχει ήδη τη [address]· `null` αν κανένα.
  ///
  /// [selfKind]/[selfId] είναι αυτό που επεξεργάζεσαι — η δική του
  /// αποθηκευμένη τιμή δεν το κατηγορεί. `selfId == null` = νέα εγγραφή.
  NetworkAddressOwner? clashFor(
    String address, {
    required NetworkAddressOwnerKind selfKind,
    int? selfId,
  }) {
    final list = _owners[normalize(address)];
    if (list == null) return null;
    for (final owner in list) {
      if (owner.kind == selfKind && owner.id == selfId) continue;
      return owner;
    }
    return null;
  }
}
