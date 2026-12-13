import 'dart:convert';

import '../../../../../core/database/database_helper.dart';
import '../../../../../core/services/profile_settings.dart';
import '../floor_plan_geometry.dart';

/// Οι βοήθειες της σχεδίασης που ανοιγοκλείνουν από το γρανάζι.
///
/// Όλες ανοιχτές από την αρχή· αποθηκεύονται όσες **έκλεισε** ο χρήστης, ώστε
/// μια βοήθεια που θα προστεθεί αργότερα να ξεκινά ανοιχτή.
class FloorPlanDrawingAids {
  const FloorPlanDrawingAids({this.guides = true, this.angles = true});

  /// Από το σύνολο των κλειστών, όπως αποθηκεύεται.
  FloorPlanDrawingAids.fromOff(Set<String> off)
    : guides = !off.contains(_guidesKey),
      angles = !off.contains(_anglesKey);

  static const _guidesKey = 'guides';
  static const _anglesKey = 'angles';

  /// Γραμμές-οδηγοί: η προέκταση και η κάθετη από τις άκρες των τοίχων.
  final bool guides;

  /// Μοίρες τομής: η γωνία ενός τοίχου με όσους συναντά.
  final bool angles;

  FloorPlanDrawingAids copyWith({bool? guides, bool? angles}) =>
      FloorPlanDrawingAids(
        guides: guides ?? this.guides,
        angles: angles ?? this.angles,
      );

  /// Οι κλειστές βοήθειες, όπως αποθηκεύονται.
  Set<String> get off => {if (!guides) _guidesKey, if (!angles) _anglesKey};
}

/// Οι βοήθειες σχεδίασης του ενεργού χρήστη — προσωπική ρύθμιση, που τον
/// ακολουθεί σε όποιον υπολογιστή.
class FloorPlanDrawingPreferences {
  const FloorPlanDrawingPreferences._();

  static const _key = ProfileSettingKeys.floorPlanDrawingAidsOff;

  /// Όλες ανοιχτές όταν δεν έχει οριστεί ή δεν διαβάζεται.
  static Future<FloorPlanDrawingAids> read() async {
    try {
      final db = await DatabaseHelper.instance.database;
      final raw = await ProfileSettings(db, setting: _key).read(_key);
      if (raw == null || raw.isEmpty) return const FloorPlanDrawingAids();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const FloorPlanDrawingAids();
      return FloorPlanDrawingAids.fromOff({
        for (final item in decoded)
          if (item is String) item,
      });
    } catch (_) {
      return const FloorPlanDrawingAids();
    }
  }

  static Future<void> write(FloorPlanDrawingAids aids) async {
    final db = await DatabaseHelper.instance.database;
    await ProfileSettings(
      db,
      setting: _key,
    ).write(_key, jsonEncode(aids.off.toList()..sort()));
  }
}

/// Τα όρια της ρύθμισης «Ελάχιστο πλάτος πόρτας», σε εκατοστά: κάτω από 50
/// δεν περνά άνθρωπος, και πάνω από 2 μ. το ελάχιστο θα απαγόρευε σχεδόν κάθε
/// εσωτερική πόρτα (απόφαση Διευθυντή 12/12/2026).
const double kFloorPlanMinDoorWidthLowestCm = 50;
const double kFloorPlanMinDoorWidthHighestCm = 200;

/// Το κείμενο που γράφτηκε ως ελάχιστο πλάτος πόρτας, σε εκατοστά· `null`
/// με το μήνυμα λάθους όταν δεν είναι αριθμός ή βγαίνει εκτός ορίων.
({double? cm, String? error}) parseMinDoorWidthCm(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', '.'));
  if (value == null || value.isNaN || value.isInfinite) {
    return (cm: null, error: 'Γράψτε πλάτος σε εκατοστά, π.χ. 90.');
  }
  if (value < kFloorPlanMinDoorWidthLowestCm) {
    return (
      cm: null,
      error:
          'Τουλάχιστον ${kFloorPlanMinDoorWidthLowestCm.round()} εκ. — '
          'από στενότερη πόρτα δεν περνά άνθρωπος.',
    );
  }
  if (value > kFloorPlanMinDoorWidthHighestCm) {
    return (
      cm: null,
      error:
          'Το πολύ ${kFloorPlanMinDoorWidthHighestCm.round()} εκ. — αλλιώς '
          'δεν θα σχεδιάζεται σχεδόν καμία εσωτερική πόρτα.',
    );
  }
  return (cm: value, error: null);
}

/// Το ελάχιστο πλάτος πόρτας του ενεργού χρήστη, σε εκατοστά — μέρος των
/// «Ρυθμίσεων χάρτη». Μικρότερη πόρτα μεγαλώνει ως εκεί, όπου χωρά.
class FloorPlanMinDoorWidthPreference {
  const FloorPlanMinDoorWidthPreference._();

  static const _key = ProfileSettingKeys.floorPlanMinDoorWidthCm;

  /// Η προεπιλογή όταν δεν έχει οριστεί, δεν διαβάζεται ή βγαίνει εκτός ορίων.
  static Future<double> read() async {
    try {
      final db = await DatabaseHelper.instance.database;
      final raw = await ProfileSettings(db, setting: _key).read(_key);
      return parseMinDoorWidthCm(raw ?? '').cm ??
          kFloorPlanDefaultMinDoorWidthCm;
    } catch (_) {
      return kFloorPlanDefaultMinDoorWidthCm;
    }
  }

  static Future<void> write(double cm) async {
    final db = await DatabaseHelper.instance.database;
    await ProfileSettings(db, setting: _key).write(_key, '$cm');
  }
}

/// Το ανώτατο μήκος τοίχου/επίπλου όταν ο χρήστης δεν έχει ορίσει άλλο.
const double kFloorPlanDefaultMaxLengthMeters = 150;

/// Το ανώτατο μήκος τοίχου/επίπλου του ενεργού χρήστη, σε μέτρα — μέρος των
/// «Ρυθμίσεων χάρτη». Πάνω από αυτό η σχεδίαση ζητά επιβεβαίωση.
class FloorPlanMaxLengthPreference {
  const FloorPlanMaxLengthPreference._();

  static const _key = ProfileSettingKeys.floorPlanMaxLengthMeters;

  /// Η προεπιλογή όταν δεν έχει οριστεί ή δεν διαβάζεται.
  static Future<double> read() async {
    try {
      final db = await DatabaseHelper.instance.database;
      final raw = await ProfileSettings(db, setting: _key).read(_key);
      final meters = double.tryParse(raw ?? '');
      return meters != null && meters > 0
          ? meters
          : kFloorPlanDefaultMaxLengthMeters;
    } catch (_) {
      return kFloorPlanDefaultMaxLengthMeters;
    }
  }

  static Future<void> write(double meters) async {
    final db = await DatabaseHelper.instance.database;
    await ProfileSettings(db, setting: _key).write(_key, '$meters');
  }
}
