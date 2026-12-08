import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/equipment_repository.dart';
import '../../../core/database/floor_plan_objects_repository.dart';
import '../../calls/models/equipment_model.dart';
import '../../calls/provider/remote_paths_provider.dart';
import '../building_map/plan/providers/floor_plan_providers.dart';
import '../models/network_address_index.dart';

/// Οι διευθύνσεις όλου του νοσοκομείου — συσκευές του χάρτη και μηχανήματα
/// του Καταλόγου — για την προειδοποίηση «η ίδια διεύθυνση σε δύο
/// μηχανήματα».
///
/// Ζει όσο είναι ανοιχτό ένα πλαίσιο που τη χρειάζεται: κάθε άνοιγμα διαβάζει
/// ξανά τη βάση, άρα δεν μένει μπαγιάτικη ούτε μετά από αλλαγή βάσης. Μέσα
/// στον χάρτη ξαναδιαβάζεται και σε κάθε αλλαγή του.
final networkAddressIndexProvider =
    FutureProvider.autoDispose<NetworkAddressIndex>((ref) async {
      ref.watch(floorPlanRevisionProvider);
      final tools = await ref.watch(remoteToolsCatalogProvider.future);
      final db = await DatabaseHelper.instance.database;
      final objects = FloorPlanObjectsRepository(db);
      final equipmentRows = await EquipmentRepository(db).getAllEquipment();
      return NetworkAddressIndex.build(
        mapDevices: await objects.objectsWithIp(),
        kinds: await objects.kinds(),
        equipment: [
          for (final row in equipmentRows) EquipmentModel.fromMap(row),
        ],
        tools: tools,
      );
    });
