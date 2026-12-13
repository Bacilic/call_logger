// Ο μικρός χάρτης της κλήσης ξαναφορτώνει όταν αλλάζει η χαρτογράφηση τμήματος
// από άλλη ροή (π.χ. ο πλήρης χάρτης που ανοίγει η ίδια η κάρτα), όχι μόνο όταν
// αλλάζουν τα πεδία της φόρμας. Και ποιον όροφο δείχνει σε όροφο του νέου
// χάρτη: τον χώρο του τμήματος, ή τη θέση του υπαλλήλου της κλήσης.
//
//   flutter test test/features/calls/screens/widgets/mini_map_card_refresh_test.dart

import 'dart:async';

import 'package:call_logger/core/models/building_map_floor.dart';
import 'package:call_logger/core/models/floor_plan_element.dart';
import 'package:call_logger/core/models/floor_plan_placement.dart';
import 'package:call_logger/core/services/lookup_service.dart';
import 'package:call_logger/features/calls/provider/lookup_provider.dart';
import 'package:call_logger/features/calls/screens/widgets/mini_map_card.dart';
import 'package:call_logger/features/calls/services/mini_map_data_loader.dart';
import 'package:call_logger/features/directory/building_map/plan/floor_plan_objects.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_map_view.dart';
import 'package:call_logger/features/directory/building_map/providers/building_map_providers.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:call_logger/features/directory/providers/department_directory_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const String _kNotOnMapMessage = 'Το τμήμα δεν υπάρχει στον χάρτη';
const int _kDeptId = 7;

DepartmentModel _department({required bool mapped}) {
  return DepartmentModel(
    id: _kDeptId,
    name: 'Γραφείο Προμηθειών',
    mapFloor: mapped ? '1' : null,
    mapX: mapped ? 0.3 : null,
    mapY: mapped ? 0.4 : null,
    mapWidth: mapped ? 0.2 : 0.0,
    mapHeight: mapped ? 0.15 : 0.0,
  );
}

MiniMapCardData _data({required bool mapped}) {
  const candidates = MiniMapCandidateDepartments(
    headerDepartmentId: _kDeptId,
    equipmentDepartmentId: null,
    phoneDepartmentId: null,
    userDepartmentId: null,
  );
  return MiniMapCardData(
    floors: const [],
    departmentsById: {_kDeptId: _department(mapped: mapped)},
    selection: resolveMiniMapSelection(candidates),
    equipmentEntity: null,
    candidates: candidates,
  );
}

/// Μιμείται τη βάση: το «τι λέει η βάση τώρα» αλλάζει ανάμεσα στις φορτώσεις.
class _FakeMapSource {
  bool mapped = false;

  /// Το τμήμα έχει χώρο σε όροφο του νέου χάρτη.
  bool onNewMap = false;

  /// Ο υπάλληλος της κλήσης έχει θέση σε **άλλον** όροφο του νέου χάρτη.
  bool callerOnOtherFloor = false;
  int loadCount = 0;

  Future<MiniMapCardData> load(MiniMapRequest request) async {
    loadCount++;
    final data = _data(mapped: mapped);
    if (callerOnOtherFloor) return _withCallerOnOtherFloor(data);
    if (!onNewMap) return data;
    final floor = BuildingMapFloor(
      id: 1,
      sortOrder: 0,
      label: 'Ισόγειο',
      imagePath: '',
      rotationDegrees: 0,
    );
    return MiniMapCardData(
      floors: [floor],
      departmentsById: data.departmentsById,
      selection: data.selection,
      equipmentEntity: null,
      candidates: data.candidates,
      newMapByDepartment: {
        _kDeptId: MiniMapNewFloor(
          floor: floor,
          elements: const [
            FloorPlanElement(
              id: 1,
              floorId: 1,
              kind: FloorPlanElementKind.room,
              points: [Offset(0, 0), Offset(400, 0), Offset(400, 300)],
              departmentId: _kDeptId,
            ),
          ],
        ),
      },
    );
  }
}

const _kCallerPlacementId = 5;

/// Το τμήμα έχει χώρο στο Ισόγειο, ο υπάλληλος κάθεται στον 1ο.
MiniMapCardData _withCallerOnOtherFloor(MiniMapCardData data) {
  BuildingMapFloor floor(int id, String label) => BuildingMapFloor(
    id: id,
    sortOrder: id,
    label: label,
    imagePath: '',
    rotationDegrees: 0,
  );
  const placement = FloorPlanPlacement(
    id: _kCallerPlacementId,
    type: FloorPlanPlacementType.user,
    entityId: 10,
    floorId: 2,
    center: Offset(2000, 1500),
  );
  const entry = FloorPlanCatalogEntry(
    type: FloorPlanPlacementType.user,
    entityId: 10,
    label: 'Παπαδόπουλος Γιώργος',
  );
  final upstairs = MiniMapNewFloor(
    floor: floor(2, '1ος'),
    elements: const [],
    callItems: buildFloorPlanPlacementViews([placement], {entry.key: entry}),
  );
  return MiniMapCardData(
    floors: [floor(1, 'Ισόγειο'), upstairs.floor],
    departmentsById: data.departmentsById,
    selection: data.selection,
    equipmentEntity: null,
    candidates: data.candidates,
    newMapByDepartment: {
      _kDeptId: MiniMapNewFloor(floor: floor(1, 'Ισόγειο'), elements: const []),
    },
    callFloors: [upstairs],
  );
}

Future<void> _pumpCard(WidgetTester tester, _FakeMapSource source) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // Χωρίς βάση στο τεστ· κάθε επαναφόρτωση δίνει νέο αποτέλεσμα, όπως
        // ακριβώς μετά από mutation καταλόγου στην παραγωγή.
        lookupServiceProvider.overrideWith(
          (ref) async => LookupLoadResult(service: LookupService.instance),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: MiniMapCard(
            equipment: null,
            equipmentCodeText: '',
            phoneText: '',
            user: null,
            departmentId: _kDeptId,
            loadData: source.load,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ProviderContainer _containerOf(WidgetTester tester) {
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

/// Ό,τι κάνει ο πλήρης χάρτης μετά την αποθήκευση θέσης: ξαναφορτώνει τον
/// κατάλογο τμημάτων. Τα πεδία της φόρμας ΔΕΝ αλλάζουν.
void _publishDepartmentDirectoryReload(
  WidgetTester tester,
  List<DepartmentModel> departments,
) {
  final container = _containerOf(tester);
  container
      .read(departmentDirectoryProvider.notifier)
      .state = DepartmentDirectoryState(
    allDepartments: departments,
    filteredDepartments: departments,
  );
}

/// Ό,τι κάνει ο χάρτης όταν αλλάξει φύλλο κάτοψης (εικόνα, περιστροφή, προσθήκη).
void _publishFloorSheetsChanged(WidgetTester tester) {
  _containerOf(tester).read(buildingMapFloorReloadSeqProvider.notifier).bump();
}

/// Τα πεδία της φόρμας που αλλάζουν όσο πληκτρολογεί ο χρήστης.
typedef _TypedFields = ({String code, String caller});

/// Κάρτα που ξαναχτίζεται με νέο κείμενο σε κάθε «πλήκτρο», όπως στη φόρμα.
Future<ValueNotifier<_TypedFields>> _pumpTypingCard(
  WidgetTester tester,
  _FakeMapSource source,
  MiniMapSourceResolve resolve,
) async {
  final fields = ValueNotifier<_TypedFields>((code: '', caller: ''));
  addTearDown(fields.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        lookupServiceProvider.overrideWith(
          (ref) async => LookupLoadResult(service: LookupService.instance),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<_TypedFields>(
            valueListenable: fields,
            builder: (context, value, _) => MiniMapCard(
              equipment: null,
              equipmentCodeText: value.code,
              phoneText: '',
              user: null,
              callerDisplayText: value.caller,
              departmentId: _kDeptId,
              loadData: source.load,
              resolveSources: resolve,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fields;
}

void main() {
  testWidgets(
    'χαρτογράφηση τμήματος από τον πλήρη χάρτη ανανεώνει τον μικρό χάρτη '
    'χωρίς αλλαγή στα πεδία της φόρμας',
    (tester) async {
      final source = _FakeMapSource();

      await _pumpCard(tester, source);
      expect(
        find.text(_kNotOnMapMessage),
        findsOneWidget,
        reason: 'Αφετηρία: το τμήμα δεν είναι ακόμη στον χάρτη.',
      );
      expect(source.loadCount, 1);

      source.mapped = true;
      _publishDepartmentDirectoryReload(tester, [_department(mapped: true)]);
      await tester.pumpAndSettle();

      expect(
        find.text(_kNotOnMapMessage),
        findsNothing,
        reason:
            'Μετά τη χαρτογράφηση ο μικρός χάρτης οφείλει να ξαναδιαβάσει τις '
            'πηγές του αντί να κρατά το παλιό μήνυμα.',
      );
      expect(source.loadCount, 2);
    },
    semanticsEnabled: false,
  );

  testWidgets('αφαίρεση χαρτογράφησης ανανεώνει επίσης τον μικρό χάρτη', (
    tester,
  ) async {
    final source = _FakeMapSource()..mapped = true;

    await _pumpCard(tester, source);
    expect(find.text(_kNotOnMapMessage), findsNothing);

    source.mapped = false;
    _publishDepartmentDirectoryReload(tester, [_department(mapped: false)]);
    await tester.pumpAndSettle();

    expect(find.text(_kNotOnMapMessage), findsOneWidget);
  }, semanticsEnabled: false);

  testWidgets('αλλαγή φύλλου κάτοψης ανανεώνει τον μικρό χάρτη', (
    tester,
  ) async {
    final source = _FakeMapSource();
    await _pumpCard(tester, source);
    expect(source.loadCount, 1);

    // Αντικατάσταση εικόνας κάτοψης: το τμήμα δεν άλλαξε, η εικόνα του ναι.
    source.mapped = true;
    _publishFloorSheetsChanged(tester);
    await tester.pumpAndSettle();

    expect(source.loadCount, 2);
    expect(find.text(_kNotOnMapMessage), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('αλλαγή συσχετίσεων καταλόγου ανανεώνει τον μικρό χάρτη', (
    tester,
  ) async {
    final source = _FakeMapSource();
    await _pumpCard(tester, source);
    expect(source.loadCount, 1);

    // Αλλαγή κατόχου/τμήματος εξοπλισμού από τον Κατάλογο: το τμήμα-στόχος
    // του χάρτη προκύπτει από τις συσχετίσεις, όχι από τα πεδία της φόρμας.
    source.mapped = true;
    _containerOf(tester).invalidate(lookupServiceProvider);
    await tester.pumpAndSettle();

    expect(source.loadCount, 2);
    expect(find.text(_kNotOnMapMessage), findsNothing);
  }, semanticsEnabled: false);

  testWidgets(
    'αλλαγή ΕΝΩ ο πλήρης χάρτης σκεπάζει την κάρτα φαίνεται στην επιστροφή '
    '(χωρίς δεύτερο άνοιγμα)',
    (tester) async {
      final source = _FakeMapSource();
      await _pumpCard(tester, source);
      expect(find.text(_kNotOnMapMessage), findsOneWidget);

      // Ο πλήρης χάρτης είναι αδιαφανής fullscreen διάλογος: όσο είναι
      // ανοιχτός, η κάρτα από κάτω δεν ξαναχτίζεται.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('πλήρης χάρτης')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('πλήρης χάρτης'), findsOneWidget);

      // Αποθήκευση νέας κάτοψης ΜΕΣΑ από τον χάρτη.
      source.mapped = true;
      _publishFloorSheetsChanged(tester);
      await tester.pumpAndSettle();

      navigator.pop();
      await tester.pumpAndSettle();

      expect(
        find.text(_kNotOnMapMessage),
        findsNothing,
        reason:
            'Η επιστροφή από τον χάρτη πρέπει να δείχνει ήδη τη νέα κάτοψη — '
            'όχι να περιμένει δεύτερο άνοιγμα/κλείσιμο.',
      );
      expect(source.loadCount, 2);
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'κατάλογος τμημάτων χωρίς πραγματική αλλαγή δεν προκαλεί επαναφόρτωση',
    (tester) async {
      final source = _FakeMapSource();
      await _pumpCard(tester, source);
      expect(source.loadCount, 1);

      final same = [_department(mapped: false)];
      _publishDepartmentDirectoryReload(tester, same);
      await tester.pumpAndSettle();
      expect(source.loadCount, 2);

      // Ίδια αναφορά λίστας (π.χ. φιλτράρισμα/ταξινόμηση στον Κατάλογο):
      // δεν είναι αλλαγή δεδομένων, δεν ξαναφορτώνει.
      final container = _containerOf(tester);
      final notifier = container.read(departmentDirectoryProvider.notifier);
      notifier.state = DepartmentDirectoryState(
        allDepartments: same,
        filteredDepartments: const [],
        searchQuery: 'φιλτράρισμα',
      );
      await tester.pumpAndSettle();

      expect(source.loadCount, 2);
    },
    semanticsEnabled: false,
  );

  testWidgets('τμήμα σε όροφο του νέου χάρτη: δείχνεται ο σχεδιασμένος '
      'όροφος, όχι «δεν υπάρχει»', (tester) async {
    final source = _FakeMapSource()..onNewMap = true;
    await _pumpCard(tester, source);

    expect(find.byType(FloorPlanMapView), findsOneWidget);
    expect(find.text(_kNotOnMapMessage), findsNothing);
  }, semanticsEnabled: false);

  testWidgets('υπάλληλος με θέση σε άλλον όροφο από τον χώρο του τμήματος: ο '
      'μικρός χάρτης δείχνει εκείνον τον όροφο και τον φωτίζει', (
    tester,
  ) async {
    final source = _FakeMapSource()..callerOnOtherFloor = true;
    await _pumpCard(tester, source);

    final map = tester.widget<FloorPlanMapView>(find.byType(FloorPlanMapView));
    expect(map.focusItems, {
      (source: FloorPlanItemSource.placement, id: _kCallerPlacementId),
    });
    expect(
      map.objects.map((v) => v.id),
      contains(_kCallerPlacementId),
      reason: 'Το σύμβολο του υπαλλήλου ζωγραφίζεται στον μικρό χάρτη.',
    );
  }, semanticsEnabled: false);

  testWidgets('χωρίς θέση του υπαλλήλου: ο χώρος του τμήματος, όπως πριν', (
    tester,
  ) async {
    final source = _FakeMapSource()..onNewMap = true;
    await _pumpCard(tester, source);

    final map = tester.widget<FloorPlanMapView>(find.byType(FloorPlanMapView));
    expect(map.focusItems, isEmpty);
    expect(map.highlightDepartmentId, _kDeptId);
  }, semanticsEnabled: false);

  testWidgets(
    'πληκτρολόγηση που δεν μετακινεί τον χάρτη δεν ξαναδιαβάζει τη βάση',
    (tester) async {
      final source = _FakeMapSource();
      // Μόνο ο πλήρης κωδικός «3731» ταιριάζει σε εξοπλισμό.
      Future<MiniMapSourceKey> resolve(MiniMapRequest request) async => (
        equipmentId: request.equipmentCodeText == '3731' ? 40 : null,
        equipmentDepartmentId: request.equipmentCodeText == '3731' ? 9 : null,
        phoneDepartmentId: null,
      );
      final fields = await _pumpTypingCard(tester, source, resolve);
      expect(source.loadCount, 1);

      for (final code in ['3', '37', '373']) {
        fields.value = (code: code, caller: '');
        await tester.pumpAndSettle();
      }
      fields.value = (code: '373', caller: 'Παπαδ');
      await tester.pumpAndSettle();
      expect(
        source.loadCount,
        1,
        reason:
            'Μισός κωδικός και όνομα καλούντα δεν αλλάζουν τι δείχνει ο '
            'χάρτης — καμία νέα ανάγνωση.',
      );

      fields.value = (code: '3731', caller: 'Παπαδ');
      await tester.pumpAndSettle();
      expect(
        source.loadCount,
        2,
        reason: 'Ο κωδικός ταίριαξε σε εξοπλισμό: ο χάρτης τον ακολουθεί.',
      );
    },
    semanticsEnabled: false,
  );
}
