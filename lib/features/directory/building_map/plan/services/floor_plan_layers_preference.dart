import 'dart:convert';

import '../../../../../core/database/database_helper.dart';
import '../../../../../core/services/profile_settings.dart';

/// Οι κρυμμένες στρώσεις ενός χρήστη: μία επιλογή για όλους τους ορόφους
/// (προεπιλογή), ή χωριστή ανά όροφο — επιλογή στις «Ρυθμίσεις χάρτη»
/// (αποφάσεις Διευθυντή 04/11/2026).
class FloorPlanHiddenLayers {
  const FloorPlanHiddenLayers({
    this.perFloor = false,
    this.global = const {},
    this.byFloor = const {},
  });

  /// Χωριστή επιλογή ανά όροφο.
  final bool perFloor;

  /// Η επιλογή για όλους τους ορόφους — και η αφετηρία κάθε ορόφου που δεν
  /// έχει ακόμη δική του.
  final Set<String> global;
  final Map<int, Set<String>> byFloor;

  /// Ό,τι είναι κρυμμένο στον όροφο [floorId].
  Set<String> hiddenFor(int floorId) =>
      perFloor ? (byFloor[floorId] ?? global) : global;

  /// Η ίδια επιλογή, με [hidden] κρυμμένα στον όροφο [floorId]: μόνο σε αυτόν
  /// όταν η επιλογή είναι ανά όροφο, αλλιώς σε όλους.
  FloorPlanHiddenLayers withHidden(int floorId, Set<String> hidden) => perFloor
      ? FloorPlanHiddenLayers(
          perFloor: true,
          global: global,
          byFloor: {...byFloor, floorId: Set.unmodifiable(hidden)},
        )
      : FloorPlanHiddenLayers(
          global: Set.unmodifiable(hidden),
          byFloor: byFloor,
        );

  FloorPlanHiddenLayers withPerFloor(bool value) =>
      FloorPlanHiddenLayers(perFloor: value, global: global, byFloor: byFloor);
}

/// Οι κρυμμένες στρώσεις του χάρτη για τον ενεργό χρήστη — κοινές για τον
/// κεντρικό χάρτη και τη σχεδίαση, και προσωπικές: τον ακολουθούν σε όποιον
/// υπολογιστή.
class FloorPlanLayersPreference {
  const FloorPlanLayersPreference._();

  static const _globalKey = ProfileSettingKeys.floorPlanHiddenLayers;
  static const _byFloorKey = ProfileSettingKeys.floorPlanHiddenLayersByFloor;
  static const _perFloorKey = ProfileSettingKeys.floorPlanLayersPerFloor;

  /// Όλα ορατά, για όλους τους ορόφους, όταν δεν έχει οριστεί ή δεν
  /// διαβάζεται.
  static Future<FloorPlanHiddenLayers> read() async {
    try {
      final db = await DatabaseHelper.instance.database;
      Future<String?> raw(ProfileSettingKey key) =>
          ProfileSettings(db, setting: key).read(key);
      return FloorPlanHiddenLayers(
        perFloor: await raw(_perFloorKey) == '1',
        global: _layersFrom(await raw(_globalKey)),
        byFloor: _byFloorFrom(await raw(_byFloorKey)),
      );
    } catch (_) {
      return const FloorPlanHiddenLayers();
    }
  }

  static Future<void> write(FloorPlanHiddenLayers layers) async {
    final db = await DatabaseHelper.instance.database;
    Future<void> put(ProfileSettingKey key, String value) =>
        ProfileSettings(db, setting: key).write(key, value);
    await put(_perFloorKey, layers.perFloor ? '1' : '0');
    await put(_globalKey, jsonEncode(layers.global.toList()..sort()));
    await put(
      _byFloorKey,
      jsonEncode({
        for (final e in layers.byFloor.entries)
          '${e.key}': e.value.toList()..sort(),
      }),
    );
  }

  static Set<String> _layersFrom(Object? decoded) {
    if (decoded is String) {
      if (decoded.isEmpty) return const {};
      try {
        decoded = jsonDecode(decoded);
      } on FormatException {
        return const {};
      }
    }
    if (decoded is! List) return const {};
    return {
      for (final item in decoded)
        if (item is String) item,
    };
  }

  static Map<int, Set<String>> _byFloorFrom(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return {
        for (final e in decoded.entries)
          ?int.tryParse('${e.key}'): _layersFrom(e.value),
      };
    } on FormatException {
      return const {};
    }
  }
}
