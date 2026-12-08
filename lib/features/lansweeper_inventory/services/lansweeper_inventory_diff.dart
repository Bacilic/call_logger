import '../models/lansweeper_inventory_asset.dart';

/// Μία συσκευή που υπάρχει και στις δύο αναφορές, με κάποιο πεδίο αλλαγμένο.
typedef LansweeperAssetChange = ({
  LansweeperInventoryAsset before,
  LansweeperInventoryAsset after,
});

/// Τι άλλαξε από την προηγούμενη αναφορά στην επόμενη.
///
/// Η ταύτιση γίνεται με τον αριθμό AssetID, που δεν αλλάζει ποτέ για την ίδια
/// συσκευή· το όνομα και η IP μπορούν να αλλάξουν.
class LansweeperInventoryDiff {
  const LansweeperInventoryDiff({
    required this.added,
    required this.removed,
    required this.ipChanged,
    required this.nameChanged,
    required this.statusChanged,
  });

  /// Νέες συσκευές στο Lansweeper.
  final List<LansweeperInventoryAsset> added;

  /// Συσκευές που δεν υπάρχουν πια στην αναφορά.
  final List<LansweeperInventoryAsset> removed;
  final List<LansweeperAssetChange> ipChanged;
  final List<LansweeperAssetChange> nameChanged;

  /// Αλλαγή κατάστασης (π.χ. Active → Broken).
  final List<LansweeperAssetChange> statusChanged;

  bool get isEmpty =>
      added.isEmpty &&
      removed.isEmpty &&
      ipChanged.isEmpty &&
      nameChanged.isEmpty &&
      statusChanged.isEmpty;
}

LansweeperInventoryDiff diffLansweeperInventories({
  required List<LansweeperInventoryAsset> previous,
  required List<LansweeperInventoryAsset> current,
}) {
  final before = {for (final a in previous) a.assetId: a};
  final after = {for (final a in current) a.assetId: a};
  bool differs(String a, String b) =>
      a.trim().toUpperCase() != b.trim().toUpperCase();

  final ipChanged = <LansweeperAssetChange>[];
  final nameChanged = <LansweeperAssetChange>[];
  final statusChanged = <LansweeperAssetChange>[];
  for (final entry in after.entries) {
    final old = before[entry.key];
    if (old == null) continue;
    final now = entry.value;
    final pair = (before: old, after: now);
    if (differs(old.ip, now.ip)) ipChanged.add(pair);
    if (differs(old.name, now.name)) nameChanged.add(pair);
    if (differs(old.status, now.status)) statusChanged.add(pair);
  }
  return LansweeperInventoryDiff(
    added: [
      for (final a in current)
        if (!before.containsKey(a.assetId)) a,
    ],
    removed: [
      for (final a in previous)
        if (!after.containsKey(a.assetId)) a,
    ],
    ipChanged: ipChanged,
    nameChanged: nameChanged,
    statusChanged: statusChanged,
  );
}
