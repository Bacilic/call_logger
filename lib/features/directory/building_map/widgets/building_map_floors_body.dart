import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/building_map_floor.dart';
import '../../providers/department_directory_provider.dart';
import '../controllers/building_map_controller.dart';
import '../models/building_map_jump_target.dart';
import '../plan/floor_plan_item_info.dart';
import '../plan/providers/floor_plan_providers.dart';
import '../providers/building_map_providers.dart';
import 'building_map_empty_canvas_message.dart';
import 'building_map_new_floor_canvas.dart';
import '../services/building_map_department_eligibility.dart';
import '../services/building_map_floor_ordering.dart';
import '../services/floor_plan_image_cache.dart';
import 'building_map_omnisearch_field.dart';
import 'building_map_search_unresolved_banner.dart';
import 'building_map_sheet_viewport.dart';
import 'map_rotation_pod.dart';
import 'department_selection_overlay.dart';
import 'views/building_map_edit_layout.dart';
import 'views/building_map_view_layout.dart';
import '../../../../core/utils/background_task.dart';

/// Φορτώνει την λίστα ορόφων και συνθέτει τα layouts προβολής / επεξεργασίας και τον καμβά.
class BuildingMapFloorsBody extends ConsumerStatefulWidget {
  const BuildingMapFloorsBody({super.key, required this.repo});

  final BuildingMapRepos repo;

  @override
  ConsumerState<BuildingMapFloorsBody> createState() =>
      _BuildingMapFloorsBodyState();
}

class _BuildingMapFloorsBodyState extends ConsumerState<BuildingMapFloorsBody> {
  final TextEditingController _globalSearchController = TextEditingController();
  final FocusNode _globalSearchFocusNode = FocusNode();

  String? _scheduledResolveRequest;

  /// Το τοπικό αρχείο της κάτοψης· κενό όσο δεν υπάρχει (δεν ανέβηκε ή δεν
  /// κατέβηκε ακόμη). Λύνεται **μία φορά ανά εικόνα**, έξω από το χτίσιμο.
  ///
  /// Ο έλεγχος ζούσε μέσα στο χτίσιμο, που τρέχει σε κάθε αλλαγή επιλογής,
  /// λειτουργίας ή καταλόγου τμημάτων — και σε κάθε κίνηση του δείκτη πάνω στον
  /// καμβά. Ρωτούσε τον δίσκο κάθε φορά, παγώνοντας την οθόνη όσο απαντούσε.
  String _resolvedAbsImgPath = '';

  /// Η κάτοψη του τρέχοντος ορόφου έρχεται ακόμη — ο καμβάς δείχνει «φόρτωση»
  /// και όχι «δεν έχει ανέβει».
  bool _resolving = false;

  /// Οι κατόψεις, διαβασμένες **μία φορά ανά ανανέωση**.
  ///
  /// Η οθόνη ξαναχτίζεται σε κάθε αλλαγή επιλογής, λειτουργίας ή καταλόγου
  /// τμημάτων· όσο το ερώτημα φτιαχνόταν μέσα στο χτίσιμο, ξαναρωτούσε τη βάση
  /// κάθε φορά. Ο [buildingMapFloorReloadSeqProvider] είναι ήδη ο δείκτης
  /// «κάτι άλλαξε στις κατόψεις» — αυτός κρατά και το αίτημα.
  int? _floorsForReloadSeq;
  Future<List<BuildingMapFloor>>? _floorsFuture;

  Future<List<BuildingMapFloor>> _floorsFor(int reloadSeq) {
    if (_floorsForReloadSeq != reloadSeq || _floorsFuture == null) {
      _floorsForReloadSeq = reloadSeq;
      _floorsFuture = widget.repo.maps.listBuildingMapFloors();
    }
    return _floorsFuture!;
  }

  @override
  void dispose() {
    _globalSearchController.dispose();
    _globalSearchFocusNode.dispose();
    super.dispose();
  }

  /// Φέρνει το τοπικό αρχείο της κάτοψης και μετρά το μέγεθός της — εκτός
  /// του νήματος της οθόνης, μία φορά ανά εικόνα.
  ///
  /// Το αίτημα κρατά το αποτύπωμα της εικόνας: μόλις ανέβει νέα κάτοψη (εδώ ή
  /// σε άλλον σταθμό), το αποτύπωμα αλλάζει και η νέα εικόνα κατεβαίνει.
  void _scheduleResolveForFloor(BuildingMapFloor? floor) {
    final request = '${floor?.id}|${floor?.imageHash}';
    if (_scheduledResolveRequest == request) return;
    _scheduledResolveRequest = request;
    // Η εικόνα του προηγούμενου ορόφου δεν μένει στην οθόνη όσο έρχεται η νέα.
    _resolvedAbsImgPath = '';
    _resolving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final file = floor == null
          ? null
          : await FloorPlanImageCache.instance.fileFor(floor);
      if (!mounted || _scheduledResolveRequest != request) return;
      setState(() {
        _resolvedAbsImgPath = file?.path ?? '';
        _resolving = false;
      });
      await ref.read(buildingMapControllerProvider).decodeImageFile(file?.path);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reloadSeq = ref.watch(buildingMapFloorReloadSeqProvider);
    final editMode = ref.watch(buildingMapUiEditModeProvider);
    final deptHudVisible = ref.watch(
      buildingMapDeptSelectionHudVisibleProvider,
    );
    final decodedSize = ref.watch(buildingMapDecodedImageSizeProvider);
    final deptState = ref.watch(departmentDirectoryProvider);
    final sheetId = ref.watch(buildingMapSelectedSheetIdProvider);
    final newMapFloorIds =
        ref.watch(activeFloorPlanIdsProvider).value ?? const <int>{};

    final activeDepartments = departmentsEligibleForBuildingMap(
      deptState.allDepartments,
    );
    final controller = ref.read(buildingMapControllerProvider);

    return FutureBuilder<List<BuildingMapFloor>>(
      key: ValueKey<int>(reloadSeq),
      future: _floorsFor(reloadSeq),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final floors = snap.data ?? [];

        if (floors.isEmpty) {
          controller.appliedInitialFloorSync = false;
          if (sheetId != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              ref
                  .read(buildingMapSelectedSheetIdProvider.notifier)
                  .setSheet(null);
              if (mounted) setState(() {});
            });
          }
        } else if (!controller.appliedInitialFloorSync) {
          controller.appliedInitialFloorSync = true;
          runBackgroundTask(
            Future.microtask(() async {
              await controller.syncSheetSelection(floors, initial: true);
              if (mounted) setState(() {});
            }),
          );
        }

        BuildingMapFloor? current;
        if (floors.isNotEmpty) {
          for (final f in floors) {
            if (f.id == sheetId) {
              current = f;
              break;
            }
          }
          current ??= floors.first;
        }

        final int? currentSheetId = current?.id;
        if (currentSheetId != null && sheetId != currentSheetId) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref
                .read(buildingMapSelectedSheetIdProvider.notifier)
                .setSheet(currentSheetId);
          });
        }

        // Ο όροφος έχει περάσει στον νέο, σχεδιασμένο χάρτη.
        final isNewMap = current != null && newMapFloorIds.contains(current.id);
        final sheetStr = currentSheetId?.toString() ?? '';
        final rotRad = (current?.rotationDegrees ?? 0) * math.pi / 180;
        _scheduleResolveForFloor(current);
        final imgPath = _resolvedAbsImgPath;
        final imgFile = File(imgPath);

        final imgExists = imgPath.isNotEmpty || _resolving;
        final sz = decodedSize;
        final hasActiveCanvas =
            current != null && imgPath.isNotEmpty && sz != null;

        final sheetDropdownPlaceholder = InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Φύλλο κάτοψης',
            border: OutlineInputBorder(),
            enabled: false,
          ),
          child: const SizedBox(height: 20),
        );

        final Widget sheetPickerControl = floors.isEmpty
            ? sheetDropdownPlaceholder
            : DropdownButtonFormField<int>(
                key: ValueKey<int>(currentSheetId!),
                initialValue: currentSheetId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Φύλλο κάτοψης',
                  border: OutlineInputBorder(),
                ),
                items: [
                  // Ίδια σειρά με το μενού της Επεξεργασίας — η ωμή σειρά της
                  // βάσης δεν φτάνει ποτέ στα μάτια του χρήστη.
                  for (final fl in buildingMapFloorsSortedForDisplay(floors))
                    DropdownMenuItem(
                      value: fl.id,
                      child: Text(
                        buildingMapFloorDisplayLabel(fl),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  await controller.selectFloorFromList(v, floors);
                  if (mounted) setState(() {});
                },
              );

        final globalSearchField = BuildingMapOmnisearchField(
          enabled: floors.isNotEmpty,
          search: (query) => widget.repo.search.searchBuildingMapOmnisearch(
            query,
            roomLookup: floorPlanRoomLookup,
          ),
          controller: _globalSearchController,
          focusNode: _globalSearchFocusNode,
          onResolveEntity: (hit) => controller.resolveAndJumpToEntity(
            context,
            BuildingMapJumpTarget.searchHit(hit),
          ),
        );

        void onFloorsMutated() {
          if (mounted) setState(() {});
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (editMode)
              BuildingMapEditLayout(
                floors: floors,
                hasActiveCanvas: hasActiveCanvas,
                isNewMapFloor: isNewMap,
                activeDepartments: activeDepartments,
                currentSheetId: currentSheetId,
                onFloorsChanged: onFloorsMutated,
              ),
            if (!editMode)
              BuildingMapViewLayout(
                sheetPicker: sheetPickerControl,
                globalSearchField: globalSearchField,
                currentFloorLabel: current == null
                    ? null
                    : buildingMapFloorDisplayLabel(current),
              ),
            Expanded(
              child: floors.isEmpty
                  ? BuildingMapEmptyCanvasMessage(viewMode: !editMode)
                  : Stack(
                      clipBehavior: Clip.hardEdge,
                      fit: StackFit.expand,
                      children: [
                        const FloorPlanLiveRefresh(),
                        if (isNewMap)
                          BuildingMapNewFloorCanvas(
                            floor: current,
                            editMode: editMode,
                          )
                        else
                          BuildingMapSheetViewport(
                            designModeActive: editMode,
                            sheetStr: sheetStr,
                            rotRad: rotRad,
                            imgPath: imgPath,
                            imgFile: imgFile,
                            imgExists: imgExists,
                            imageUploaded: current?.hasImage ?? false,
                            decodedSize: decodedSize,
                            activeDepartments: activeDepartments,
                            floors: floors,
                            currentSheetId: currentSheetId,
                            onFloorsChanged: onFloorsMutated,
                          ),
                        const BuildingMapSearchUnresolvedBanner(),
                        if (editMode &&
                            currentSheetId != null &&
                            current != null)
                          Consumer(
                            builder: (context, ref, child) {
                              final dragRotation = ref.watch(
                                buildingMapDragRotationProvider,
                              );
                              return Positioned(
                                bottom: 24,
                                right: 24,
                                child: MapRotationPod(
                                  rotationDegrees:
                                      dragRotation ?? current!.rotationDegrees,
                                  enabled:
                                      (hasActiveCanvas || isNewMap) &&
                                      controller.canManageFloorPlans,
                                  onRotationChanged: (v) {
                                    ref
                                        .read(
                                          buildingMapDragRotationProvider
                                              .notifier,
                                        )
                                        .setRotation(v);
                                  },
                                  onRotationChangeEnd: (v) {
                                    ref
                                        .read(
                                          buildingMapDragRotationProvider
                                              .notifier,
                                        )
                                        .setRotation(null);
                                    controller.applySheetRotation(
                                      currentSheetId,
                                      v,
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                        if (editMode &&
                            deptHudVisible &&
                            currentSheetId != null)
                          Positioned.fill(
                            child: DepartmentSelectionOverlay(
                              activeDepartments: activeDepartments,
                              floors: floors,
                              onClose: () {
                                ref
                                    .read(
                                      buildingMapDeptSelectionHudVisibleProvider
                                          .notifier,
                                    )
                                    .setVisible(false);
                                ref
                                    .read(buildingMapToolProvider.notifier)
                                    .setMode(MapToolMode.draw);
                              },
                              onSelectDepartment: (department) async {
                                ref
                                    .read(
                                      buildingMapDeptSelectionHudVisibleProvider
                                          .notifier,
                                    )
                                    .setVisible(false);
                                await controller.applyDepartmentPickFromList(
                                  context: context,
                                  department: department,
                                  departments: activeDepartments,
                                  floors: floors,
                                  currentSheetId: currentSheetId,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
