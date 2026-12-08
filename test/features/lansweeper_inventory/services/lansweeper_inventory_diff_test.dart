// Η αναφορά διαφορών ανάμεσα σε δύο αναφορές του Lansweeper.
//
//   flutter test test/features/lansweeper_inventory/services/lansweeper_inventory_diff_test.dart

import 'package:call_logger/features/lansweeper_inventory/models/lansweeper_inventory_asset.dart';
import 'package:call_logger/features/lansweeper_inventory/services/lansweeper_inventory_diff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'νέες, χαμένες, και αλλαγές IP, ονόματος και κατάστασης κατά AssetID',
    () {
      final diff = diffLansweeperInventories(
        previous: const [
          LansweeperInventoryAsset(assetId: 1, name: 'PC1', ip: '10.0.0.1'),
          LansweeperInventoryAsset(assetId: 2, name: 'PC2', status: 'Active'),
          LansweeperInventoryAsset(assetId: 3, name: 'PC3'),
        ],
        current: const [
          LansweeperInventoryAsset(assetId: 1, name: 'pc1', ip: '10.0.0.9'),
          LansweeperInventoryAsset(
            assetId: 2,
            name: 'PC2-NEO',
            status: 'Broken',
          ),
          LansweeperInventoryAsset(assetId: 4, name: 'PC4'),
        ],
      );
      expect(diff.added.map((a) => a.assetId), [4]);
      expect(diff.removed.map((a) => a.assetId), [3]);
      expect(diff.ipChanged.single.after.ip, '10.0.0.9');
      // Τα κεφαλαία μόνα τους δεν είναι αλλαγή ονόματος.
      expect(diff.nameChanged.single.after.name, 'PC2-NEO');
      expect(diff.statusChanged.single.before.status, 'Active');
      expect(diff.isEmpty, isFalse);
    },
  );

  test('ίδιες αναφορές: καμία διαφορά', () {
    const assets = [LansweeperInventoryAsset(assetId: 1, name: 'PC1')];
    expect(
      diffLansweeperInventories(previous: assets, current: assets).isEmpty,
      isTrue,
    );
  });
}
