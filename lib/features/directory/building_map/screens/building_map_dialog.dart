import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/quick_call_providers.dart';
import '../../../../core/widgets/modal_route_tracker.dart';
import '../../providers/department_directory_provider.dart';
import '../../../calls/layout/call_form_clear.dart';
import '../../../../core/widgets/quick_call_fab.dart';
import '../../../../core/models/building_map_floor.dart';
import '../controllers/building_map_controller.dart';
import '../models/building_map_jump_target.dart';
import '../providers/building_map_providers.dart';
import '../widgets/building_map_floors_body.dart';
import '../../../../core/utils/background_task.dart';

Future<void> showBuildingMapDialog(
  BuildContext context,
  WidgetRef ref, {
  BuildingMapJumpTarget? pendingEntity,
}) async {
  // Η οθόνη που άνοιξε τον χάρτη μπορεί να φύγει όσο εκείνος είναι ανοιχτός
  // (ο χρήστης πηγαίνει αλλού). Ό,τι διαβάζεται όσο ο χάρτης είναι ανοιχτός ή
  // μετά το κλείσιμό του περνά από τον container, που ζει όσο η εφαρμογή —
  // όχι από το `ref` της οθόνης, που πεθαίνει μαζί της.
  final container = ProviderScope.containerOf(context, listen: false);
  ref.read(buildingMapSelectedDepartmentIdToMapProvider.notifier).setDept(null);
  ref.read(buildingMapToolProvider.notifier).setMode(MapToolMode.select);
  ref.read(buildingMapDraftShapeProvider.notifier).clear();
  ref.read(buildingMapEditFromSelectionTapProvider.notifier).clear();
  ref.read(buildingMapUndoProvider.notifier).clear();
  ref.read(buildingMapUiEditModeProvider.notifier).setEditing(false);
  ref.read(buildingMapDecodedImageSizeProvider.notifier).setSize(null);
  ref
      .read(buildingMapDeptSelectionHudVisibleProvider.notifier)
      .setVisible(false);
  final pendingJump = ref.read(buildingMapPendingJumpProvider.notifier);
  pendingJump.clear();
  if (pendingEntity != null) {
    pendingJump.setEntity(pendingEntity);
  }
  ref.read(buildingMapControllerProvider).resetSession();
  ref.read(buildingMapQuickCallBlockedProvider.notifier).setBlocked(false);
  // Ο χάρτης είναι διάλογος, οπότε ο φρουρός κοινόχρηστης βάσης θα πάγωνε όσο
  // είναι ανοιχτός — και η δουλειά του συναδέλφου θα έμενε αόρατη. Δηλώνουμε
  // ρητά πότε αντέχει ανανέωση: **μόνο στην προβολή**. Στην επεξεργασία τίποτα
  // δεν κουνιέται κάτω από το χέρι του χρήστη (απόφαση Διευθυντή 25/08/2026).
  //
  // Φύλαξη και επαναφορά της προηγούμενης συνθήκης: η θέση είναι μία και
  // καθολική, και το μηδένισμα θα άφηνε άλλον ανεκτικό διάλογο ξεκρέμαστο.
  final previousTolerance = appModalRouteTracker.refreshTolerantWhile;
  appModalRouteTracker.refreshTolerantWhile = () =>
      !container.read(buildingMapUiEditModeProvider);
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      useSafeArea: false,
      // Το κλείσιμο της εφαρμογής ρωτά για «ανοιχτό ζήτημα» μόνο όταν στην
      // «Επεξεργασία» υπάρχει σχήμα τμήματος που περιμένει το ✓. Ό,τι άλλο
      // αλλάζει στον χάρτη (και στη Σχεδίαση χάρτη από πάνω του) γράφεται
      // αμέσως — δεν υπάρχει τίποτα να χαθεί.
      routeSettings: readOnlyRouteSettingsWhile(
        () =>
            !container.read(buildingMapUiEditModeProvider) ||
            !BuildingMapUnsavedDraft.exists,
      ),
      builder: (ctx) => const Dialog.fullscreen(child: BuildingMapDialog()),
    );
  } finally {
    appModalRouteTracker.refreshTolerantWhile = previousTolerance;
    container
        .read(buildingMapQuickCallBlockedProvider.notifier)
        .setBlocked(false);
  }
  // Ό,τι άλλαξε στον χάρτη ανανέωσε τον κατάλογο αναζήτησης· η αλυσίδα της
  // οθόνης Κλήσεων ξεπλένεται εδώ, όπως μετά από κάθε αλλαγή του Καταλόγου.
  // Όσο ο χάρτης ήταν ανοιχτός, η οθόνη Κλήσεων δεν φαινόταν — αρκεί μία φορά.
  // Γίνεται και όταν η οθόνη που τον άνοιξε έχει φύγει: η αλλαγή ισχύει.
  flushCallsChainAfterDirectoryMutationOn(container);
}

/// Κέλυφας fullscreen· εναλλαγή προβολής / επεξεργασίας μέσω [buildingMapUiEditModeProvider].
class BuildingMapDialog extends ConsumerWidget {
  const BuildingMapDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final floorsAsync = ref.watch(buildingMapReposProvider);
    final editMode = ref.watch(buildingMapUiEditModeProvider);
    ref.listen(buildingMapUiEditModeProvider, (previous, next) {
      ref.read(buildingMapQuickCallBlockedProvider.notifier).setBlocked(next);
      // Μπαίνοντας στην επεξεργασία η εικόνα παγώνει ώσπου να βγει ο χρήστης:
      // αυτή είναι η στιγμή να διαβαστεί φρέσκια. Και οι θέσεις και η αυτόματη
      // επιλογή χρώματος κρίνονται από αυτή τη λίστα.
      if (next && !(previous ?? false)) {
        runBackgroundTask(
          ref.read(departmentDirectoryProvider.notifier).loadDepartments(),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: editMode
            ? _buildingMapEditModeTitle(ref)
            : const Text('Προβολή χάρτη'),
        actions: [
          if (editMode)
            IconButton(
              tooltip: 'Αναίρεση τελευταίας γεωμετρίας',
              onPressed: ref.watch(buildingMapUndoProvider) == null
                  ? null
                  : () => ref
                        .read(buildingMapControllerProvider)
                        .undoLastGeometry(context),
              icon: const Icon(Icons.undo),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Προβολή')),
                ButtonSegment(value: true, label: Text('Επεξεργασία')),
              ],
              selected: {editMode},
              onSelectionChanged: (selected) {
                final next = selected.first;
                ref
                    .read(buildingMapUiEditModeProvider.notifier)
                    .setEditing(next);
                if (!next) {
                  ref
                      .read(buildingMapDeptSelectionHudVisibleProvider.notifier)
                      .setVisible(false);
                  ref
                      .read(buildingMapToolProvider.notifier)
                      .setMode(MapToolMode.select);
                  ref.read(buildingMapDraftShapeProvider.notifier).clear();
                  ref
                      .read(buildingMapEditFromSelectionTapProvider.notifier)
                      .clear();
                }
              },
            ),
          ),
        ],
      ),
      floatingActionButton: editMode
          ? null
          : const QuickCallFloatingButton(place: QuickCallFabPlace.mapView),
      body: floorsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Σφάλμα: $e')),
        data: (repo) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final payload = ref
                .read(buildingMapPendingJumpProvider.notifier)
                .consume();
            if (payload == null || !context.mounted) return;
            ref
                .read(buildingMapControllerProvider)
                .resolveAndJumpToEntity(context, payload.entity);
          });
          return BuildingMapFloorsBody(repo: repo);
        },
      ),
    );
  }
}

/// Τίτλος AppBar σε λειτουργία επεξεργασίας: εμφανίζει τον ενεργό όροφο / φύλλο κάτοψης.
Widget _buildingMapEditModeTitle(WidgetRef ref) {
  final reloadSeq = ref.watch(buildingMapFloorReloadSeqProvider);
  final sheetId = ref.watch(buildingMapSelectedSheetIdProvider);
  final repoAsync = ref.watch(buildingMapReposProvider);

  Widget fallback() => const Text('Επεξεργασία Χάρτη');

  return repoAsync.when(
    data: (BuildingMapRepos repo) {
      return FutureBuilder<List<BuildingMapFloor>>(
        key: ValueKey<int>(reloadSeq),
        future: repo.maps.listBuildingMapFloors(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return fallback();
          final floors = snapshot.data!;
          String? floorLabel;
          if (sheetId != null) {
            for (final f in floors) {
              if (f.id == sheetId) {
                floorLabel = f.label;
                break;
              }
            }
          }
          final name = floorLabel?.trim();
          if (name == null || name.isEmpty) return fallback();
          return Text('Επεξεργασία Χάρτη: $name');
        },
      );
    },
    loading: () => fallback(),
    error: (_, _) => fallback(),
  );
}
