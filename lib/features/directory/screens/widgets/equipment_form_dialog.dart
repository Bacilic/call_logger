import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'directory_conflict_dialog.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/database/department_repository.dart';
import '../../../../core/providers/flow_anchor.dart';
import '../../../../core/services/crash_log_service.dart';
import '../../../../core/widgets/database_persistence_error_snackbar.dart';
import '../../../../core/widgets/dialog_scrollable_content.dart';
import '../../../../core/widgets/dialog_snackbar_scope.dart';
import '../../../../core/widgets/draggable_dialog_shell.dart';
import '../../../../core/services/lansweeper_asset_page.dart';
import '../../../../core/services/lansweeper_asset_target.dart';
import '../../../../core/services/lookup_service.dart';
import 'bulk_user_action_pickers.dart';
import '../../../../core/database/audit_diff_helper.dart';
import '../../../../core/database/audit_service.dart';
import '../../../../core/services/save_confirmation_summary.dart';
import '../../../../core/widgets/audit_summary_rich_text.dart';
import '../../../../core/utils/name_parser.dart';
import '../../../../core/utils/search_text_normalizer.dart';
import '../../../../core/widgets/lexicon_spell_text_form_field.dart';
import '../../../../core/widgets/resizable_text_area.dart';
import '../../../../core/widgets/section_card.dart';
import '../../../../core/widgets/spell_check_controller.dart';
import '../../../calls/models/equipment_model.dart';
import '../../../calls/models/user_model.dart';
import '../../../calls/provider/lookup_provider.dart';
import '../../../calls/provider/smart_entity_selector_provider.dart';
import '../../../calls/provider/remote_paths_provider.dart';
import '../../../../core/models/remote_tool.dart';
import '../../../calls/utils/equipment_remote_param_key.dart';
import '../../models/equipment_column.dart';
import '../../models/equipment_location_field_state.dart';
import '../../models/full_location_breadcrumb.dart';
import '../../providers/catalog_validation_provider.dart';
import '../../providers/equipment_directory_provider.dart';
import 'catalog_validation_hint_text.dart';
import 'equipment_location_follow_row.dart';
import 'full_location_line.dart';
import 'location_field_help_icon.dart';
import 'equipment_form_dismiss_guard.dart';
import 'equipment_form_header.dart';
import 'equipment_form_remote_params.dart';
import 'form_single_save.dart';
import 'lansweeper_asset_page_button.dart';
import '../../../lansweeper_inventory/providers/lansweeper_latest_inventory_provider.dart';
import '../../../lansweeper_inventory/services/lansweeper_inventory_crosscheck.dart';
import '../../../lansweeper_inventory/services/lansweeper_inventory_hints.dart';
import '../../../lansweeper_inventory/widgets/lansweeper_field_hint_line.dart';

/// Διάλογος φόρμας για δημιουργία/επεξεργασία/αντίγραφο εξοπλισμού.
/// Το πλάτος του περιεχομένου: σταθερό, ώστε οι δύο κάρτες δίπλα-δίπλα να
/// μη στενεύουν ή φαρδαίνουν ανάλογα με το μακρύτερο κείμενο.
const double _kDialogContentWidth = 720;

/// Η πράσινη πινελιά της κάρτας Lansweeper.
const Color _kLansweeperAccent = Color(0xFF0F7B4F);

/// Η φόρμα δεν αποθηκεύει μηχάνημα που δεν ανήκει πουθενά.
const String kEquipmentWithoutDepartmentRejection =
    'Ο εξοπλισμός πρέπει να ανήκει σε τμήμα. Συμπληρώστε το «Τμήμα» ή '
    'έναν κάτοχο που έχει τμήμα.';

class EquipmentFormDialog extends ConsumerStatefulWidget {
  const EquipmentFormDialog({
    super.key,
    this.initialEquipment,
    this.initialOwner,
    required this.notifier,
    this.isClone = false,
    this.focusedField,
    this.onSaved,
  });

  final EquipmentModel? initialEquipment;

  /// Κάτοχος για προσυμπλήρωση (από `user_equipment` / γραμμή καταλόγου).
  final UserModel? initialOwner;
  final EquipmentDirectoryNotifier notifier;
  final bool isClone;
  final String? focusedField;
  final VoidCallback? onSaved;

  @override
  ConsumerState<EquipmentFormDialog> createState() =>
      EquipmentFormDialogState();
}

/// Δημόσιο State: τα πεδία της φόρμας είναι ορατά στους συνεργάτες της
/// (φρουρός κλεισίματος, παράμετροι απομακρυσμένης σύνδεσης).
///
/// Διαβάζει providers με το δικό του `ref` — ποτέ με του καλούντος, που
/// μπορεί να πάψει να υπάρχει όσο τρέχει μια αποθήκευση.
class EquipmentFormDialogState extends ConsumerState<EquipmentFormDialog>
    with FormSingleSave<EquipmentFormDialog>, DialogSnackbarHost {
  /// Κλείνει **αυτή** τη φόρμα — ποτέ ό,τι τυχαίνει να είναι από πάνω της.
  ///
  /// Το `Navigator.pop()` κλείνει την **κορυφαία** διαδρομή, όχι τη δική μας.
  /// Συνήθως ταυτίζονται· παύουν να ταυτίζονται μόλις μείνει ανοιχτός ένας
  /// θυγατρικός διάλογος επιβεβαίωσης. Τότε η φόρμα κλείνει τον ξένο διάλογο
  /// δίνοντάς του **λάθος τύπο απάντησης**, και η εφαρμογή σταματά με σφάλμα.
  ///
  /// Όταν κάποιος θυγατρικός διάλογος είναι ακόμη ανοιχτός, **δεν κλείνουμε
  /// τίποτα**: ο χρήστης απαντά πρώτα εκεί.
  void closeForm([bool? result]) {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    Navigator.of(context).pop(result);
  }

  /// Μήνυμα απόρριψης αποθήκευσης (διπλότυπος κωδικός, άγνωστος κάτοχος,
  /// χωρίς τμήμα): η φόρμα μένει ανοιχτή, οπότε φαίνεται **μέσα** της.
  void _showRejectionSnackBar(SnackBar snackBar) =>
      showDialogSnackBar(snackBar);

  /// Φρουρός κλεισίματος (υπογραφή/dirty + διάλογοι αλλαγών).
  late final EquipmentFormDismissGuard dismissGuard = EquipmentFormDismissGuard(
    this,
  );

  /// Παράμετροι απομακρυσμένης σύνδεσης (Ζώνες Α/Β).
  late final EquipmentFormRemoteParams remoteParams = EquipmentFormRemoteParams(
    this,
  );

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController codeController;
  late final SpellCheckController notesController;

  /// Όνομα asset στο Lansweeper. Κενό = ισχύει ο κοινός κανόνας του VNC
  /// («PC + κωδικός»), που φαίνεται αχνά μέσα στο πεδίο.
  late final TextEditingController lansweeperAssetNameController;

  /// Η σελίδα του μηχανήματος στο Lansweeper: ο αριθμός ή ολόκληρη η
  /// διεύθυνση — κρατιέται μόνο ο αριθμός (δες `parseLansweeperAssetId`).
  late final TextEditingController lansweeperAssetIdController;
  late final TextEditingController ownerController;
  late final FocusNode _ownerFocusNode;
  bool ownerTextInitialized = false;

  late final TextEditingController departmentController;
  late final FocusNode _departmentFocusNode;
  bool equipmentDepartmentTextInitialized = false;

  /// Εστίαση από τον πίνακα: διπλό κλικ σε κελί ανοίγει τη φόρμα στο πεδίο
  /// εκείνης της στήλης.
  late final FocusNode _codeFocusNode;
  late final FocusNode _locationFocusNode;
  late final FocusNode _notesFocusNode;

  late final SpellCheckController locationController;

  /// Η κατάσταση του πεδίου τοποθεσίας (διακόπτης + δική του τιμή + του κατόχου).
  late EquipmentLocationFieldState locationState;

  bool get locationFollowsOwner => locationState.followsOwner;

  int? selectedUserId;

  /// Αποφυγή επανάληψης postFrame για συγχρονισμό τμήματος/τοποθεσίας από κάτοχο.
  int? _deptLocScheduledForUserId;

  /// Προεπιλεγμένο εργαλείο (id)· υπολογίζεται από τα επιλεγμένα chips κατά `sort_order`.
  int? defaultRemoteToolId;

  /// Αποκλειστικό εργαλείο για κλήση (id)· αποθηκεύεται στο `remote_params`.
  int? exclusiveRemoteToolId;

  /// Τιμές παραμέτρων ανά κλειδί εργαλείου (συγχρονίζεται με `remote_params`).
  final Map<String, String> remoteParamValues = {};

  /// Εργαλεία με ανοιχτό πεδίο επεξεργασίας (επιλεγμένο FilterChip).
  final Set<String> expandedRemoteKeys = {};
  final Map<String, TextEditingController> remoteParamControllers = {};

  /// Μία φορά μετά φόρτωση καταλόγου: αφαίρεση κλειδιών που δεν αντιστοιχούν σε ενεργό εργαλείο.
  bool didPruneUnknownRemoteKeys = false;

  bool get isEdit => widget.initialEquipment != null && !widget.isClone;

  /// Στιγμιότυπο αρχικής κατάστασης μετά ολοκλήρωση bootstrap (prefill/async).
  late String initialFormSignature;
  bool formBaselineCaptured = false;

  bool get _canSubmitSave =>
      dismissGuard.isDirty &&
      (isEdit ? true : dismissGuard.createHasRequiredFields);

  /// Σηματοδοτεί αλλαγή φόρμας (rebuild) — χρησιμοποιείται και από συνεργάτες.
  void markFormChanged() => setState(() {});

  Map<String, String> _remoteParamsForSave(
    List<RemoteToolFormPair> pairs,
    List<RemoteTool> catalog,
  ) {
    for (final k in expandedRemoteKeys.toList()) {
      remoteParams.syncValueFromController(k);
    }
    final out = <String, String>{};
    for (final k in expandedRemoteKeys) {
      final v = (remoteParamValues[k] ?? '').trim();
      if (v.isEmpty) continue;
      final norm = remoteParams.isHostAddressParamKey(k, catalog, pairs)
          ? v.replaceAll(',', '.')
          : v;
      out[k] = norm;
    }
    for (final entry in remoteParamValues.entries) {
      if (expandedRemoteKeys.contains(entry.key)) continue;
      if (EquipmentRemoteParamKey.isReservedKey(entry.key)) continue;
      final v = entry.value.trim();
      if (v.isEmpty) continue;
      final norm = remoteParams.isHostAddressParamKey(entry.key, catalog, pairs)
          ? v.replaceAll(',', '.')
          : v;
      out[EquipmentRemoteParamKey.remoteParamStashKeyFor(entry.key)] = norm;
    }
    final effectiveId =
        (exclusiveRemoteToolId != null &&
            expandedRemoteKeys.contains('$exclusiveRemoteToolId'))
        ? exclusiveRemoteToolId
        : null;
    return EquipmentRemoteParamKey.withExclusiveToolId(out, effectiveId);
  }

  /// **Όλοι** οι κάτοχοι τη στιγμή που άνοιξε η καρτέλα — η καρτέλα δείχνει
  /// μόνο τον πρώτο, αλλά τους κρατά όλους όπως ήταν.
  late final List<int> _ownersAtOpen;

  @override
  void initState() {
    super.initState();
    final e = widget.initialEquipment;
    remoteParams.initFromEquipment(e);
    codeController = TextEditingController(text: e?.code ?? '');
    notesController = SpellCheckController()..text = (e?.notes ?? '');
    lansweeperAssetNameController = TextEditingController(
      text: e?.lansweeperAssetName ?? '',
    );
    lansweeperAssetIdController = TextEditingController(
      text: e?.lansweeperAssetId?.toString() ?? '',
    );
    ownerController = TextEditingController();
    _ownerFocusNode = FocusNode();
    departmentController = TextEditingController();
    _departmentFocusNode = FocusNode();
    _codeFocusNode = FocusNode();
    _locationFocusNode = FocusNode();
    _notesFocusNode = FocusNode();
    locationState = EquipmentLocationFieldState.fromStored(
      storedLocation: e?.location,
      ownerLocation: widget.initialOwner?.location,
    );
    locationController = SpellCheckController()
      ..text = locationState.displayText;
    selectedUserId = widget.initialOwner?.id;
    _ownersAtOpen = widget.notifier.cardOwnersAtOpen(
      e?.id,
      shownOwnerId: widget.initialOwner?.id,
    );
    // Το «κύριο» εργαλείο είναι πλέον υπολογιζόμενο (σειρά προτεραιότητας) — δεν
    // αποθηκεύεται. Κρατιέται null ώστε το `default_remote_tool` να καθαρίζει.
    defaultRemoteToolId = null;
    // Πάντα (και σε νέο εξοπλισμό): γεμίζει τα πεδία παραμέτρων ανά εργαλείο από
    // τον κατάλογο ώστε να αποδοθούν όλες οι Ζώνες.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      remoteParams.pruneAfterCatalogLoad();
    });
    if (selectedUserId == null) {
      ownerTextInitialized = true;
    }
    for (final c in [
      codeController,
      lansweeperAssetNameController,
      lansweeperAssetIdController,
      ownerController,
      departmentController,
      locationController,
    ]) {
      c.addListener(markFormChanged);
    }
    notesController.addListener(markFormChanged);
    // Ο κατάλογος φορτώνει ασύγχρονα: ό,τι χρειάζεται ονόματα περιμένει εδώ.
    ref.listenManual(lookupServiceProvider, (_, _) => refreshFromCatalog());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Και για την περίπτωση που ο κατάλογος ήταν ήδη φορτωμένος όταν
      // άνοιξε η φόρμα — τότε ο ακροατής από πάνω δεν έχει τι να αναγγείλει.
      refreshFromCatalog();
      dismissGuard.tryCaptureFormBaseline();
      _applyRequestedFocus();
    });
  }

  /// Εστίαση στο πεδίο που ζήτησε ο καλών (διπλό κλικ σε κελί του πίνακα).
  ///
  /// Τα κλειδιά είναι τα `key` των στηλών του καταλόγου εξοπλισμού. Στήλες
  /// χωρίς αντίστοιχο επεξεργάσιμο πεδίο (`id`, `phone`, παράμετροι και κύριο
  /// εργαλείο) δεν εστιάζουν πουθενά: το `null` αφήνει τη φόρμα όπως ανοίγει,
  /// αντί να στείλει τον κέρσορα σε άσχετο πεδίο.
  void _applyRequestedFocus() {
    final target = switch (widget.focusedField) {
      'code' => _codeFocusNode,
      'owner' => _ownerFocusNode,
      'department' => _departmentFocusNode,
      'location' => _locationFocusNode,
      'notes' => _notesFocusNode,
      _ => null,
    };
    if (target == null) return;
    target.requestFocus();
    // Το κείμενο επιλέγεται ολόκληρο ώστε η πληκτρολόγηση να το αντικαθιστά —
    // ίδια συμπεριφορά με τις φόρμες υπαλλήλου και τμήματος.
    final controller = switch (widget.focusedField) {
      'code' => codeController,
      'department' => departmentController,
      'location' => locationController,
      'notes' => notesController,
      _ => null,
    };
    if (controller == null) return;
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }

  @override
  void dispose() {
    for (final c in [
      codeController,
      lansweeperAssetNameController,
      lansweeperAssetIdController,
      ownerController,
      departmentController,
      locationController,
    ]) {
      c.removeListener(markFormChanged);
    }
    notesController.removeListener(markFormChanged);
    codeController.dispose();
    lansweeperAssetNameController.dispose();
    lansweeperAssetIdController.dispose();
    notesController.dispose();
    for (final c in remoteParamControllers.values) {
      c.dispose();
    }
    remoteParamControllers.clear();
    ownerController.dispose();
    _ownerFocusNode.dispose();
    departmentController.dispose();
    _departmentFocusNode.dispose();
    locationController.dispose();
    _codeFocusNode.dispose();
    _locationFocusNode.dispose();
    _notesFocusNode.dispose();
    super.dispose();
  }

  /// Εναλλαγή του διακόπτη «Ακολουθεί τη θέση του κατόχου».
  ///
  /// Η απόφαση ανήκει στο [EquipmentLocationFieldState]· εδώ μένει μόνο ο
  /// συγχρονισμός του ορατού κειμένου.
  void setLocationFollowsOwner(bool follows) {
    setState(() {
      locationState = follows
          ? locationState.follow()
          : locationState.unfollow();
      locationController.text = locationState.displayText;
    });
  }

  /// Η κατάσταση με ενσωματωμένο ό,τι έχει πληκτρολογηθεί.
  ///
  /// Όσο ο διακόπτης είναι αναμμένος το πεδίο είναι μη επεξεργάσιμο, οπότε το
  /// κείμενό του δεν εκφράζει πρόθεση του χρήστη και αγνοείται.
  EquipmentLocationFieldState get effectiveLocationState =>
      locationState.followsOwner
      ? locationState
      : locationState.typed(locationController.text);

  /// Ο κάτοχος άλλαξε — η αναφορά ανανεώνεται, η δική του θέση μένει.
  void syncLocationOwner(String? ownerLocation) {
    final next = locationState.withOwnerLocation(ownerLocation);
    if (next.displayText == locationState.displayText) {
      locationState = next;
      return;
    }
    locationState = next;
    locationController.text = next.displayText;
  }

  /// Το τμήμα ακολουθεί τον κάτοχο — η τοποθεσία **όχι**.
  ///
  /// Αν αντιγραφόταν, θα γινόταν ρητή τιμή του εξοπλισμού: ο εξοπλισμός θα
  /// κρατούσε για πάντα το γραφείο που είχε ο κάτοχος τη στιγμή της σύνδεσης,
  /// και μια μετακόμιση του ανθρώπου δεν θα τον ακολουθούσε.
  void _applyDepartmentFromUser(UserModel u) {
    departmentController.text = u.departmentName?.trim() ?? '';
  }

  void _applyDepartmentLocationFromEquipment(EquipmentModel? e) {
    final did = e?.departmentId;
    if (did != null) {
      departmentController.text =
          LookupService.instance.getDepartmentName(did)?.trim() ?? '';
    } else {
      departmentController.text = '';
    }
    locationController.text = (e?.location ?? '').trim();
  }

  /// Συμπληρώνει από τον κατάλογο ό,τι δεν μπορούσε να ξέρει το [initState].
  ///
  /// Τα πεδία Κάτοχος και Τμήμα δείχνουν **ονόματα**, ενώ ο εξοπλισμός κρατά
  /// αναγνωριστικά· τα ονόματα τα ξέρει μόνο ο κατάλογος, που φορτώνει
  /// ασύγχρονα. Ώσπου να φτάσει, τα δύο πεδία δεν έχουν τι να δείξουν.
  ///
  /// Καλείται από **τρία** σημεία και από πουθενά αλλού: όταν φτάνει ή
  /// ανανεώνεται ο κατάλογος, μετά το πρώτο καρέ για την περίπτωση που ήταν
  /// ήδη φορτωμένος, και όταν ο χρήστης διαλέγει κάτοχο. Ποτέ μέσα από
  /// `build` — η ζωγραφική δεν αλλάζει κατάσταση.
  void refreshFromCatalog() {
    if (!mounted) return;
    final service = ref.read(lookupServiceProvider).asData?.value.service;
    if (service == null) return;
    if (_applyCatalogSync(service)) setState(() {});
    dismissGuard.tryCaptureFormBaseline();
  }

  /// Οι τέσσερις συμπληρώσεις, με τη σειρά που τις ζητά η φόρμα.
  ///
  /// Επιστρέφει `true` όταν άλλαξε κάτι που πρέπει να ξαναζωγραφιστεί.
  bool _applyCatalogSync(LookupService service) {
    var changed = false;

    // 1. Το τμήμα του ίδιου του εξοπλισμού — μόνο όσο δεν υπάρχει κάτοχος να
    //    το υπαγορεύσει· αλλιώς το τμήμα βγαίνει από εκείνον.
    if (!equipmentDepartmentTextInitialized) {
      if (widget.initialOwner?.id == null) {
        final departmentId = widget.initialEquipment?.departmentId;
        if (departmentId != null) {
          final name = service.getDepartmentName(departmentId)?.trim() ?? '';
          if (name.isNotEmpty) departmentController.text = name;
        }
      }
      equipmentDepartmentTextInitialized = true;
      changed = true;
    }

    final ownerId = selectedUserId;
    if (ownerId == null) {
      _deptLocScheduledForUserId = null;
      return changed;
    }
    final owner = service.findUserById(ownerId);

    // 2. Ο κάτοχος κλειδώνει το τμήμα πάνω του.
    if (_deptLocScheduledForUserId != ownerId && owner != null) {
      _deptLocScheduledForUserId = ownerId;
      _applyDepartmentFromUser(owner);
      changed = true;
    }

    // 3. Η αναφορά στη θέση του κατόχου ακολουθεί ό,τι λέει ο κατάλογος.
    if (locationState.ownerLocation != (owner?.location ?? '').trim()) {
      syncLocationOwner(owner?.location);
      changed = true;
    }

    // 4. Το όνομα του κατόχου στο πεδίο.
    if (!ownerTextInitialized) {
      if (owner != null) {
        ownerController.text = owner.fullNameWithDepartment;
      }
      ownerTextInitialized = true;
      changed = true;
    }

    return changed;
  }

  Widget _departmentAutocompleteOptionsView(
    BuildContext context,
    void Function(String) onSelected,
    Iterable<String> options,
  ) {
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360, maxHeight: 220),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, index) {
              final option = options.elementAt(index);
              return ListTile(
                dense: true,
                title: Text(option),
                onTap: () => onSelected(option),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Κανονικοποιημένο πλήρες όνομα, χωρίς το «(Τμήμα)» που προστίθεται για
  /// εμφάνιση σε λίστες.
  static String _ownerNameKey(String raw) {
    return SearchTextNormalizer.normalizeForSearch(
      NameParserUtility.stripDisplayDecorations(raw),
    );
  }

  /// Δένει τον κάτοχο ΜΟΝΟ σε υπαρκτό υπάλληλο: επιλογή από τη λίστα ή
  /// μονοσήμαντη ακριβής αντιστοίχιση ονόματος.
  ///
  /// Ποτέ δεν δημιουργεί υπάλληλο και ποτέ δεν μαντεύει «το πρώτο αποτέλεσμα
  /// της αναζήτησης» — ένα τυπογραφικό λάθος πρέπει να σταματά την αποθήκευση,
  /// όχι να γεννά οντότητα-φάντασμα ή να αναθέτει τον εξοπλισμό σε άλλον.
  ///
  /// Επιστρέφει `error != null` όταν το κείμενο δεν δένει σε κανέναν.
  ({int? userId, String? error}) resolveOwnerBinding(
    String ownerText,
    LookupService? lookupService,
  ) {
    final text = ownerText.trim();
    if (text.isEmpty) return (userId: null, error: null);
    if (lookupService == null) {
      return (
        userId: null,
        error: 'Ο κατάλογος υπαλλήλων δεν έχει φορτώσει ακόμη.',
      );
    }

    final key = _ownerNameKey(text);
    final matches = lookupService.users
        .where(
          (u) =>
              u.id != null &&
              _ownerNameKey(u.name ?? u.fullNameWithDepartment) == key,
        )
        .toList();

    if (matches.isEmpty) {
      return (
        userId: null,
        error:
            'Δεν υπάρχει υπάλληλος «$text». Επιλέξτε υπάλληλο από τη λίστα ή '
            'δημιουργήστε τον πρώτα στην καρτέλα Υπάλληλοι.',
      );
    }
    if (matches.length > 1) {
      // Συνωνυμία: μόνο η ρητή επιλογή από τη λίστα ξεχωρίζει ποιον εννοεί.
      final picked = matches.where((u) => u.id == selectedUserId).firstOrNull;
      if (picked != null) return (userId: picked.id, error: null);
      return (
        userId: null,
        error:
            'Υπάρχουν ${matches.length} υπάλληλοι με το όνομα «$text». '
            'Επιλέξτε τον σωστό από τη λίστα.',
      );
    }
    final owner = matches.first;
    if (!lookupService.userCanOwnEquipment(owner)) {
      final departmentName =
          lookupService.getDepartmentName(owner.departmentId)?.trim() ?? '';
      final where = departmentName.isEmpty ? '' : ' («$departmentName»)';
      return (
        userId: null,
        error:
            'Ο/Η «$text»$where ανήκει σε εξωτερικό συνεργάτη και δεν μπορεί να '
            'είναι κάτοχος εξοπλισμού του νοσοκομείου.',
      );
    }
    return (userId: owner.id, error: null);
  }

  /// Η αυτόματη τιμή που θα σταλεί όταν το πεδίο Lansweeper μείνει κενό —
  /// ίδιος κανόνας με το VNC («PC + κωδικός», IP μένει IP).
  String? _lansweeperAutoSuggestion() => lansweeperAssetTargetFor(
    storedAssetName: null,
    equipmentCode: codeController.text,
  )?.value;

  /// Τι λέει η πιο πρόσφατη αναφορά του Lansweeper για τα δύο πεδία της
  /// κάρτας — υπόδειξη, ποτέ εμπόδιο. Χωρίς αναφορά, τίποτα.
  LansweeperFormHints lansweeperHints(WidgetRef ref) {
    final snapshot = ref.watch(lansweeperLatestInventoryProvider).value;
    if (snapshot == null) return kNoLansweeperHints;
    return lansweeperFormHints(
      snapshot: snapshot,
      lookupName:
          equipmentLansweeperName(
            storedName: lansweeperAssetNameController.text,
            code: codeController.text,
          ) ??
          '',
      assetIdText: lansweeperAssetIdController.text,
    );
  }

  /// null, κενό ή "Κανένα" → null· αλλιώς επιστρέφει το trim string.
  String? _requiredValidator(String? v) =>
      (v?.trim().isEmpty ?? true) ? 'Υποχρεωτικό' : null;

  /// Η «Αποθήκευση» της φόρμας — μία τη φορά: πάτημα όσο τρέχει ήδη μια
  /// αποθήκευση δεν κάνει τίποτα.
  Future<void> save() => runSingleSave(_save);

  /// Η σελίδα στο Lansweeper: με έγκυρο αριθμό εμφανίζεται το κουμπί που την
  /// ανοίγει· λάθος κείμενο κρατά τη φόρμα ανοιχτή, με το μήνυμα.
  ///
  /// Με κενό πεδίο, αν η αναφορά του Lansweeper ξέρει τη συσκευή
  /// ([reportAssetId]), το κουμπί ανοίγει εκείνη τη σελίδα.
  Widget _lansweeperAssetIdField({int? reportAssetId}) {
    final text = lansweeperAssetIdController.text;
    final id =
        parseLansweeperAssetId(text).id ??
        (text.trim().isEmpty ? reportAssetId : null);
    return TextFormField(
      controller: lansweeperAssetIdController,
      decoration: InputDecoration(
        labelText: 'Σελίδα Lansweeper (AssetID)',
        helperText: id == null
            ? 'Επικολλήστε τη διεύθυνση της σελίδας του μηχανήματος.'
            : null,
        helperMaxLines: 2,
        errorMaxLines: 2,
        border: const OutlineInputBorder(),
        suffixIcon: id == null ? null : LansweeperAssetPageButton(assetId: id),
      ),
      validator: (text) => parseLansweeperAssetId(text ?? '').error,
      onChanged: (_) => setState(() {}),
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    for (final k in expandedRemoteKeys.toList()) {
      remoteParams.syncValueFromController(k);
    }
    try {
      await _savePersist();
    } catch (e, st) {
      if (!mounted) return;
      showDatabasePersistenceErrorSnackBar(messageContext, e, st);
    }
  }

  /// Ο κάτοχος που φαίνεται αλλάζει σε υπάλληλο **άλλου** τμήματος, ενώ το
  /// μηχάνημα το κρατούν κι άλλοι στο τμήμα τους: ένα μηχάνημα δεν ανήκει σε
  /// δύο τμήματα, οπότε ρωτιέται αν μεταφέρεται και φεύγει από εκείνους.
  ///
  /// `false` = δεν χρειάζεται ερώτηση· `true` = «Μεταφορά»· `null` = «Άκυρο».
  Future<bool?> _confirmMoveAwayFromCoOwners({
    required int? chosenOwnerId,
    required String code,
  }) async {
    final shown = widget.initialOwner?.id;
    if (chosenOwnerId == null || chosenOwnerId == shown) return false;
    final lookup = LookupService.instance;
    final chosen = lookup.findUserById(chosenOwnerId);
    final targetDepartmentId = chosen?.departmentId;
    final others = [
      for (final id in _ownersAtOpen)
        if (id != shown && id != chosenOwnerId) ?lookup.findUserById(id),
    ];
    final elsewhere = others
        .where((u) => u.departmentId != targetDepartmentId)
        .toList();
    if (elsewhere.isEmpty) return false;

    final names = [for (final u in elsewhere) (u.name ?? '').trim()]
        .where((n) => n.isNotEmpty)
        .join(', ');
    final targetName =
        lookup.getDepartmentName(targetDepartmentId)?.trim() ?? '';
    if (!mounted) return null;
    final approved = await showBulkConfirmDialog(
      context,
      title: 'Κοινός εξοπλισμός',
      message:
          'Ο εξοπλισμός $code μοιράζεται με: $names — μεταφέρεται στο '
          'τμήμα «$targetName» και φεύγει από τους υπόλοιπους κατόχους;',
      confirmLabel: 'Μεταφορά',
    );
    return approved ? true : null;
  }

  Future<void> _savePersist() async {
    // Οι εγγραφές κρατούν όσο απαντά η βάση· αν η φόρμα κλείσει στο μεταξύ, η
    // ανανέωση της οθόνης κλήσεων γίνεται ούτως ή άλλως.
    final container = FlowAnchor.of(context).container;
    final asyncLookup = ref.read(lookupServiceProvider);
    final lookup = asyncLookup.value?.service;
    final ownerText = ownerController.text.trim();
    final ownerBinding = resolveOwnerBinding(ownerText, lookup);
    if (ownerBinding.error != null) {
      if (!mounted) return;
      _showRejectionSnackBar(
        SnackBar(
          content: Text(ownerBinding.error!),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 6),
        ),
      );
      return;
    }
    final userId = ownerBinding.userId;
    final code = codeController.text.trim();

    // Κάθε απόρριψη γίνεται ΠΡΙΝ από την πρώτη εγγραφή (παρακάτω μπορεί να
    // δημιουργηθεί νέο τμήμα) — και πριν από την ερώτηση διένεξης: δεν έχει
    // νόημα να ρωτηθεί κάτι για αποθήκευση που δεν θα γίνει.
    if (widget.notifier.hasDuplicateCode(
      code,
      excludeId: isEdit ? widget.initialEquipment?.id : null,
    )) {
      _showRejectionSnackBar(
        const SnackBar(
          content: Text(
            'Υπάρχει ήδη εξοπλισμός με αυτόν τον κωδικό. Διορθώστε τα δεδομένα.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Κάθε μηχάνημα του νοσοκομείου ανήκει σε τμήμα — άμεσα ή μέσω κατόχου
    // που έχει τμήμα. Ακόμη και τα χαλασμένα ανήκουν σε κάποια αποθήκη.
    final ownerDepartmentId = userId == null
        ? null
        : lookup?.findUserById(userId)?.departmentId;
    if (departmentController.text.trim().isEmpty && ownerDepartmentId == null) {
      _showRejectionSnackBar(
        const SnackBar(
          content: Text(kEquipmentWithoutDepartmentRejection),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // «Κάποιος πρόλαβε;» ρωτιέται ΠΡΙΝ από την πρώτη εγγραφή: αμέσως παρακάτω
    // μπορεί να δημιουργηθεί νέο τμήμα, και μια «ακύρωση» μετά από αυτό δεν
    // θα ακύρωνε τίποτα.
    var keepMine = false;
    final initial = widget.initialEquipment;
    if (isEdit && initial != null) {
      final answer = await askDirectoryConflictBeforeWrites(
        context,
        probe: () => widget.notifier.equipmentStaleConflict(
          initial,
          ownersAtOpen: _ownersAtOpen,
        ),
      );
      if (!mounted) return;
      if (answer == DirectoryConflictAnswer.keepTheirs) {
        showDirectorySaveCancelledSnackBar(messageContext);
        return;
      }
      keepMine = answer == DirectoryConflictAnswer.keepMine;
    }

    // Κοινό μηχάνημα που αλλάζει κάτοχο προς άλλο τμήμα: ρωτιέται η τύχη του
    // μηχανήματος, πριν από κάθε εγγραφή. «Άκυρο» = πίσω στη φόρμα.
    final releaseOtherOwners = await _confirmMoveAwayFromCoOwners(
      chosenOwnerId: userId,
      code: codeController.text.trim(),
    );
    if (releaseOtherOwners == null || !mounted) return;

    final deptText = departmentController.text.trim();
    final int? equipmentDepartmentId;
    if (deptText.isEmpty) {
      equipmentDepartmentId = null;
    } else {
      final dbDept = await DatabaseHelper.instance.database;
      equipmentDepartmentId = await DepartmentRepository(dbDept)
          .getOrCreateDepartmentIdByName(deptText);
    }
    // Χωρίς κάτοχο δεν υπάρχει τι να ακολουθήσει: ισχύει ό,τι γράφτηκε.
    final locTrim = userId == null
        ? locationController.text.trim()
        : (effectiveLocationState.valueToStore ?? '');
    final pairs = await ref.read(remoteToolFormPairsProvider.future);
    final catalog = await ref.read(remoteToolsCatalogProvider.future);
    final remoteParamsMap = _remoteParamsForSave(pairs, catalog);
    final equipment = EquipmentModel(
      id: isEdit ? widget.initialEquipment?.id : null,
      code: code.isEmpty ? null : code,
      notes: notesController.text.trim().isEmpty
          ? null
          : notesController.text.trim(),
      remoteParams: remoteParamsMap,
      defaultRemoteTool: null,
      departmentId: equipmentDepartmentId,
      location: locTrim.isEmpty ? null : locTrim,
      lansweeperAssetName: lansweeperAssetNameController.text.trim().isEmpty
          ? null
          : lansweeperAssetNameController.text.trim(),
      lansweeperAssetId: parseLansweeperAssetId(
        lansweeperAssetIdController.text,
      ).id,
    );
    if (isEdit) {
      // Η διένεξη ρωτήθηκε ήδη πριν από τις εγγραφές. Ο φρουρός εδώ πιάνει
      // μόνο όποιον πρόλαβε στο ελάχιστο διάστημα από τότε — εκτός αν ο
      // χρήστης απάντησε ήδη «Κράτα τη δική μου αλλαγή».
      if (!mounted) return;
      final saved = await saveDirectoryRecordWithConflictPrompt(
        context,
        save: ({required force}) => widget.notifier.updateEquipment(
          equipment,
          expected: force || keepMine ? null : widget.initialEquipment,
          force: force || keepMine,
          ownersAtOpen: _ownersAtOpen,
          ownerUserId: userId,
          shownOwnerUserId: widget.initialOwner?.id,
          releaseOtherOwners: releaseOtherOwners,
        ),
      );
      if (!saved) {
        if (mounted) showDirectorySaveCancelledSnackBar(messageContext);
        return;
      }
      final savedMessage = await _buildEditSaveConfirmationMessage(
        equipment: equipment,
        catalog: catalog,
        newRemoteParams: remoteParamsMap,
      );
      final callsRefreshed = await _refreshCallSelectorsAfterSave(container);
      if (!mounted) return;
      _closeAfterSave(callsRefreshed: callsRefreshed, message: savedMessage);
      return;
    }
    await widget.notifier.addEquipment(equipment, ownerUserId: userId);
    final callsRefreshed = await _refreshCallSelectorsAfterSave(container);
    if (!mounted) return;
    _closeAfterSave(
      callsRefreshed: callsRefreshed,
      message: 'Δημιουργήθηκε εξοπλισμός «$code»',
    );
  }

  /// Η εγγραφή έγινε: η οθόνη κλήσεων οφείλει να δει τις νέες τιμές ακόμη κι
  /// αν η φόρμα έκλεισε στο μεταξύ, γι' αυτό δουλεύει με τον κάτοχο των
  /// providers και όχι με το `ref` της φόρμας (`FlowAnchor`). `false` όταν η
  /// ανανέωση απέτυχε.
  Future<bool> _refreshCallSelectorsAfterSave(
    ProviderContainer container,
  ) async {
    try {
      container.invalidate(lookupServiceProvider);
      await refreshSelectedEquipmentInAllSelectorsOn(container);
      return true;
    } catch (error, stack) {
      // Ο χρήστης βλέπει την προειδοποίηση· η αιτία μένει στο αρχείο
      // σφαλμάτων, αλλιώς δεν υπάρχει τρόπος να βρεθεί γιατί έγινε.
      CrashLogService.instanceOrNull?.logError(error, stack, fatal: false);
      return false;
    }
  }

  void _closeAfterSave({
    required bool callsRefreshed,
    required String message,
  }) {
    widget.onSaved?.call();
    closeForm(true);
    if (callsRefreshed) {
      showSaveConfirmationSnackBar(context, message);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Αποθηκεύτηκε, αλλά η οθόνη κλήσεων ίσως δείχνει παλιές τιμές — επιλέξτε ξανά τον εξοπλισμό.',
        ),
        backgroundColor: Colors.orange,
      ),
    );
  }

  Future<String> _buildEditSaveConfirmationMessage({
    required EquipmentModel equipment,
    required List<RemoteTool> catalog,
    required Map<String, String> newRemoteParams,
  }) async {
    final oldMap = Map<String, dynamic>.from(widget.initialEquipment!.toMap())
      ..remove('remote_params');
    final newMap = Map<String, dynamic>.from(equipment.toMap())
      ..remove('remote_params');
    final fieldMessage = buildSaveConfirmationMessage(
      entityType: AuditEntityTypes.equipment,
      entityLabel: equipment.code ?? '',
      oldMap: oldMap,
      newMap: newMap,
      isNew: false,
    );

    final initial = widget.initialEquipment?.remoteParams ?? const {};
    final toolNames = {for (final tool in catalog) tool.id: tool.name};
    final remoteLines = AuditDiffHelper.describeRemoteParamsDiffLines(
      oldValue: initial,
      newValue: newRemoteParams,
      toolNames: toolNames,
    );

    if (remoteLines.isEmpty) return fieldMessage;

    if (fieldMessage == kSaveConfirmationNoChangesMessage) {
      return 'Αποθηκεύτηκε — εξοπλισμός «${equipment.code}»\n'
          '${remoteLines.join('\n')}';
    }
    return '$fieldMessage\n${remoteLines.join('\n')}';
  }

  String get _title {
    if (isEdit) return 'Επεξεργασία εξοπλισμού';
    if (widget.isClone) return 'Αντίγραφο εξοπλισμού';
    return 'Νέος εξοπλισμός';
  }

  @override
  Widget build(BuildContext context) {
    // Κανόνες επικύρωσης (υποδείξεις, όχι απαγορεύσεις) — όσο φορτώνουν,
    // απλώς δεν εμφανίζονται υποδείξεις.
    final validation = ref
        .watch(catalogValidationServiceProvider)
        .asData
        ?.value;
    // Το φύλλο μηνυμάτων κρατά τις απορρίψεις πάνω από το σκούρο φόντο, και
    // δίνει πίσω στον φρουρό το κλικ έξω και το Esc.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        // Όσο γράφεται η αποθήκευση, η φόρμα δεν κλείνει — κλείνει μόνη της
        // μόλις τελειώσει.
        if (didPop || saveInProgress) return;
        await dismissGuard.requestClose();
      },
      child: DialogSnackbarScope(
        messengerKey: dialogMessengerKey,
        messageContextKey: dialogMessageContextKey,
        child: DraggableDialogShell(
          title: EquipmentFormHeader(
            title: _title,
            onClose: saveInProgress ? null : dismissGuard.requestClose,
          ),
          builder: (titleHandle) => AlertDialog(
            title: titleHandle,
            titlePadding: EdgeInsets.zero,
            // Η χρωματιστή κεφαλίδα ακολουθεί τις στρογγυλεμένες γωνίες.
            clipBehavior: Clip.antiAlias,
            // Το οριζόντιο περιθώριο περνά μέσα στο scrollable, ώστε η μπάρα
            // κύλησης να μένει στην άκρη του διαλόγου και όχι πάνω στα πεδία.
            contentPadding: const EdgeInsets.fromLTRB(0, 16, 0, 20),
            content: Form(
              key: _formKey,
              child: DialogScrollableContent(
                child: SizedBox(
                  width: _kDialogContentWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: codeController,
                        focusNode: _codeFocusNode,
                        decoration: const InputDecoration(
                          labelText: 'Κωδικός *',
                          prefixIcon: Icon(Icons.tag),
                          border: OutlineInputBorder(),
                        ),
                        validator: _requiredValidator,
                        onChanged: (_) => setState(() {}),
                      ),
                      CatalogValidationHintText(
                        hint: validation?.equipmentCodeFieldHint(
                          codeController.text,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SectionCard(
                              icon: Icons.info_outline,
                              title: 'Βασικά στοιχεία',
                              child: ResizableTextArea(
                                controller: notesController,
                                focusNode: _notesFocusNode,
                                decoration: const InputDecoration(
                                  labelText: 'Σημειώσεις',
                                  hintText:
                                      'Προσθέστε σημειώσεις για τον εξοπλισμό…',
                                  border: OutlineInputBorder(),
                                  alignLabelWithHint: true,
                                ),
                                minLines: 5,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SectionCard(
                              icon: Icons.computer_outlined,
                              title: 'Lansweeper',
                              accent: _kLansweeperAccent,
                              child: Consumer(
                                builder: (context, ref, _) {
                                  final hints = lansweeperHints(ref);
                                  final snapshot = ref
                                      .watch(lansweeperLatestInventoryProvider)
                                      .value;
                                  final device = hints.device;
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      TextFormField(
                                        controller:
                                            lansweeperAssetNameController,
                                        decoration: InputDecoration(
                                          labelText: 'Αναγνωριστικό Lansweeper',
                                          hintText:
                                              _lansweeperAutoSuggestion() ??
                                              'Όνομα asset ή IP',
                                          // Η αυτόματη τιμή γράφεται ΜΕΣΑ στο κείμενο βοήθειας:
                                          // ως υπόδειξη του πεδίου φαίνεται μόνο με εστίαση, και
                                          // η ερώτηση «τι θα σταλεί;» δεν πρέπει να απαιτεί κλικ.
                                          helperText:
                                              _lansweeperAutoSuggestion() ==
                                                  null
                                              ? 'Όνομα asset (ή IP) για τη σύνδεση του '
                                                    'εξοπλισμού στο ticket του Lansweeper.'
                                              : 'Κενό = στέλνεται αυτόματα η τιμή '
                                                    '${_lansweeperAutoSuggestion()}',
                                          helperMaxLines: 2,
                                          border: const OutlineInputBorder(),
                                        ),
                                        onChanged: (_) => setState(() {}),
                                      ),
                                      LansweeperFieldHintLine(
                                        hint: hints.name,
                                        onFill: (_) {},
                                      ),
                                      const SizedBox(height: 12),
                                      _lansweeperAssetIdField(
                                        reportAssetId: device?.assetId,
                                      ),
                                      LansweeperFieldHintLine(
                                        hint: hints.assetId,
                                        onFill: (value) =>
                                            lansweeperAssetIdController.text =
                                                value,
                                      ),
                                      if (snapshot != null && device != null)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 8,
                                            left: 4,
                                          ),
                                          child: Text(
                                            lansweeperDeviceStatusLine(
                                              snapshot,
                                              device,
                                            ),
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Consumer(
                        builder: (context, ref, _) {
                          final pairsAsync = ref.watch(
                            remoteToolFormPairsProvider,
                          );
                          final catalogAsync = ref.watch(
                            remoteToolsCatalogProvider,
                          );
                          return pairsAsync.when(
                            data: (pairs) => catalogAsync.when(
                              data: (catalog) {
                                // Η IP που ξέρει το Lansweeper, για τις
                                // υποδείξεις κάτω από τα πεδία διεύθυνσης.
                                remoteParams.lansweeperDevice = lansweeperHints(
                                  ref,
                                ).device;
                                final sections = remoteParams.buildSections(
                                  pairs,
                                  catalog,
                                  validation,
                                );
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SectionCard(
                                      icon: Icons.phone_in_talk_outlined,
                                      title: 'Εμφάνιση στην κλήση',
                                      child: sections.visibility,
                                    ),
                                    if (sections.params case final params?) ...[
                                      const SizedBox(height: 14),
                                      SectionCard(
                                        icon: Icons.screen_share_outlined,
                                        title: 'Απομακρυσμένη σύνδεση',
                                        child: params,
                                      ),
                                    ],
                                  ],
                                );
                              },
                              loading: () => const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: LinearProgressIndicator(minHeight: 2),
                              ),
                              error: (err, _) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Text(
                                  'Κατάλογος εργαλείων: $err',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ),
                            loading: () => const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: LinearProgressIndicator(minHeight: 2),
                            ),
                            error: (err, _) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                'Δεν φορτώθηκαν εργαλεία: $err',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Consumer(
                        builder: (context, ref, _) {
                          final async = ref.watch(lookupServiceProvider);
                          return async.when(
                            data: (bundle) {
                              final service = bundle.service;
                              // Εταιρεία και εξωτερική μονάδα δεν γίνονται
                              // κάτοχοι εξοπλισμού — δεν προσφέρονται καν.
                              final departmentNames = service.departments
                                  .where(
                                    (d) =>
                                        !d.isDeleted && d.kind.canOwnEquipment,
                                  )
                                  .map((d) => d.name.trim())
                                  .where((name) => name.isNotEmpty)
                                  .toList();
                              final holderLocksDeptLoc = selectedUserId != null;
                              final owner = selectedUserId == null
                                  ? null
                                  : service.findUserById(selectedUserId!);
                              final breadcrumbDeptId =
                                  owner?.departmentId ??
                                  service
                                      .findDepartmentByName(
                                        departmentController.text,
                                      )
                                      ?.id;
                              final fullLocation = fullLocationBreadcrumb(
                                building: service.getDepartmentBuilding(
                                  breadcrumbDeptId,
                                ),
                                floor: service.getDepartmentFloor(
                                  breadcrumbDeptId,
                                ),
                                department: departmentController.text,
                                location: holderLocksDeptLoc
                                    ? effectiveLocationState.displayText
                                    : locationController.text,
                              );
                              // Η ένδειξη απόκλισης ζει κάτω από την
                              // Τοποθεσία, ώστε η αναδίπλωσή της να απλώνεται
                              // στη δική της στήλη· ο διακόπτης και η πλήρης
                              // θέση μοιράζονται τη γραμμή από κάτω (απόφαση
                              // Διευθυντή 19/11/2026).
                              final fieldsRow = Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        RawAutocomplete<String>(
                                          textEditingController:
                                              departmentController,
                                          focusNode: _departmentFocusNode,
                                          optionsBuilder: (textEditingValue) {
                                            if (holderLocksDeptLoc) {
                                              return const Iterable<
                                                String
                                              >.empty();
                                            }
                                            final q =
                                                SearchTextNormalizer.normalizeForSearch(
                                                  textEditingValue.text,
                                                );
                                            if (q.isEmpty) {
                                              return departmentNames;
                                            }
                                            return departmentNames
                                                .where(
                                                  (name) =>
                                                      SearchTextNormalizer.matchesNormalizedQuery(
                                                        name,
                                                        q,
                                                      ),
                                                )
                                                .toList();
                                          },
                                          displayStringForOption: (option) =>
                                              option,
                                          onSelected: (selection) {
                                            if (!holderLocksDeptLoc) {
                                              departmentController.text =
                                                  selection;
                                            }
                                          },
                                          fieldViewBuilder:
                                              (
                                                context,
                                                controller,
                                                focusNode,
                                                _,
                                              ) {
                                                return TextField(
                                                  controller: controller,
                                                  focusNode: focusNode,
                                                  enabled: !holderLocksDeptLoc,
                                                  decoration: InputDecoration(
                                                    labelText: 'Τμήμα',
                                                    prefixIcon: const Icon(
                                                      Icons.apartment_outlined,
                                                    ),
                                                    suffixIcon: const Icon(
                                                      Icons.arrow_drop_down,
                                                    ),
                                                    border:
                                                        const OutlineInputBorder(),
                                                    helperText:
                                                        holderLocksDeptLoc
                                                        ? 'Καθορίζεται από τον κάτοχο'
                                                        : null,
                                                  ),
                                                );
                                              },
                                          optionsViewBuilder:
                                              (context, onSelected, options) {
                                                return _departmentAutocompleteOptionsView(
                                                  context,
                                                  onSelected,
                                                  options,
                                                );
                                              },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    // Η ένδειξη απόκλισης ζει στο helper του
                                    // πεδίου: αναδιπλώνεται μέσα στο πλάτος του
                                    // χωρίς να τεντώνει τον διάλογο, όπως θα
                                    // έκανε ένα ελεύθερο Text.
                                    child: LexiconSpellTextFormField(
                                      controller: locationController,
                                      focusNode: _locationFocusNode,
                                      readOnly:
                                          holderLocksDeptLoc &&
                                          locationFollowsOwner,
                                      style:
                                          holderLocksDeptLoc &&
                                              locationFollowsOwner
                                          ? TextStyle(
                                              color: Theme.of(context)
                                                  .disabledColor,
                                            )
                                          : null,
                                      decoration: InputDecoration(
                                        labelText: 'Τοποθεσία',
                                        prefixIcon: const Icon(
                                          Icons.place_outlined,
                                        ),
                                        border: const OutlineInputBorder(),
                                        suffixIcon:
                                            const LocationFieldHelpIcon(),
                                        helperText:
                                            holderLocksDeptLoc &&
                                                effectiveLocationState.diverges
                                            ? '⚠ ${equipmentLocationDivergenceNotice(ownerName: owner?.name ?? '', ownerLocation: owner?.location)}'
                                            : null,
                                        helperMaxLines: 3,
                                        helperStyle: const TextStyle(
                                          color: Color(0xFFE65100),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  fieldsRow,
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      if (holderLocksDeptLoc) ...[
                                        EquipmentLocationFollowRow(
                                          followsOwner: locationFollowsOwner,
                                          onChanged: setLocationFollowsOwner,
                                        ),
                                        const SizedBox(width: 16),
                                      ],
                                      Expanded(
                                        child: FullLocationLine(
                                          text: fullLocation,
                                          singleLine: true,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                            loading: () => const Row(
                              children: [
                                Expanded(
                                  child: InputDecorator(
                                    decoration: InputDecoration(
                                      labelText: 'Τμήμα',
                                      border: OutlineInputBorder(),
                                    ),
                                    child: Text('Φόρτωση...'),
                                  ),
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: InputDecorator(
                                    decoration: InputDecoration(
                                      labelText: 'Τοποθεσία',
                                      border: OutlineInputBorder(),
                                    ),
                                    child: SizedBox.shrink(),
                                  ),
                                ),
                              ],
                            ),
                            error: (_, _) => const Row(
                              children: [
                                Expanded(
                                  child: InputDecorator(
                                    decoration: InputDecoration(
                                      labelText: 'Τμήμα',
                                      border: OutlineInputBorder(),
                                    ),
                                    child: Text('Σφάλμα φόρτωσης'),
                                  ),
                                ),
                                SizedBox(width: 8),
                                Expanded(child: SizedBox.shrink()),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Consumer(
                        builder: (context, ref, _) {
                          final async = ref.watch(lookupServiceProvider);
                          return async.when(
                            data: (bundle) {
                              final service = bundle.service;
                              final theme = Theme.of(context);
                              return Autocomplete<String>(
                                displayStringForOption: (String option) =>
                                    option,
                                focusNode: _ownerFocusNode,
                                textEditingController: ownerController,
                                optionsBuilder: (TextEditingValue value) {
                                  final q =
                                      SearchTextNormalizer.normalizeForSearch(
                                        value.text,
                                      );
                                  final users = q.isEmpty
                                      ? service.users
                                      : service.searchUsersByQuery(
                                          value.text.trim(),
                                        );
                                  return users
                                      // Υπάλληλος εταιρείας δεν προσφέρεται ως
                                      // κάτοχος: ο εξοπλισμός θα ακολουθούσε τη
                                      // θέση του και θα κατέληγε στην εταιρεία.
                                      .where(
                                        (u) =>
                                            u.id != null &&
                                            service.userCanOwnEquipment(u),
                                      )
                                      .map((u) => u.fullNameWithDepartment)
                                      .where(
                                        (option) =>
                                            SearchTextNormalizer.matchesNormalizedQuery(
                                              option,
                                              q,
                                            ),
                                      )
                                      .toList();
                                },
                                onSelected: (String selection) {
                                  final u = service.users
                                      .where(
                                        (user) =>
                                            user.fullNameWithDepartment ==
                                            selection,
                                      )
                                      .firstOrNull;
                                  if (u != null && u.id != null) {
                                    setState(() {
                                      selectedUserId = u.id;
                                      _deptLocScheduledForUserId = u.id;
                                      ownerController.text =
                                          u.name ?? u.fullNameWithDepartment;
                                      _applyDepartmentFromUser(u);
                                    });
                                    // Η θέση του νέου κατόχου έρχεται από τον
                                    // κατάλογο, από την ίδια πόρτα με τα υπόλοιπα.
                                    refreshFromCatalog();
                                  }
                                },
                                fieldViewBuilder:
                                    (
                                      context,
                                      textController,
                                      focusNode,
                                      onFieldSubmitted,
                                    ) {
                                      return TextField(
                                        controller: textController,
                                        focusNode: focusNode,
                                        decoration: InputDecoration(
                                          labelText: 'Κάτοχος',
                                          prefixIcon: const Icon(
                                            Icons.person_outline,
                                          ),
                                          hintText: 'Επίλεξε υπάλληλο από τη λίστα ή άφησε κενό (Άγνωστος κάτοχος)',
                                          hintStyle: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant
                                                    .withValues(alpha: 0.7),
                                              ),
                                          border: const OutlineInputBorder(),
                                          suffixIcon: Semantics(
                                            label: 'Καθαρισμός Κατόχου',
                                            child: IconButton(
                                              icon: const Icon(
                                                Icons.close,
                                                size: 20,
                                              ),
                                              onPressed: () {
                                                textController.clear();
                                                setState(() {
                                                  selectedUserId = null;
                                                  _deptLocScheduledForUserId =
                                                      null;
                                                  _applyDepartmentLocationFromEquipment(
                                                    widget.initialEquipment,
                                                  );
                                                });
                                              },
                                              tooltip: 'Καθαρισμός Κατόχου',
                                            ),
                                          ),
                                        ),
                                        onChanged: (value) {
                                          if (value.trim().isEmpty) {
                                            setState(() {
                                              selectedUserId = null;
                                              _deptLocScheduledForUserId = null;
                                              _applyDepartmentLocationFromEquipment(
                                                widget.initialEquipment,
                                              );
                                            });
                                            return;
                                          }
                                          // Πληκτρολόγηση πάνω σε επιλεγμένο
                                          // υπάλληλο σπάει το δέσιμο: αλλιώς
                                          // το τμήμα/τοποθεσία θα έμεναν
                                          // κλειδωμένα σε άσχετο πρόσωπο.
                                          final bound = selectedUserId;
                                          if (bound == null) return;
                                          final u = service.users
                                              .where((x) => x.id == bound)
                                              .firstOrNull;
                                          if (u == null) return;
                                          final stillMatches =
                                              _ownerNameKey(value) ==
                                              _ownerNameKey(
                                                u.name ??
                                                    u.fullNameWithDepartment,
                                              );
                                          if (!stillMatches) {
                                            setState(() {
                                              selectedUserId = null;
                                              _deptLocScheduledForUserId = null;
                                            });
                                          }
                                        },
                                      );
                                    },
                              );
                            },
                            loading: () => const InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Κάτοχος',
                                border: OutlineInputBorder(),
                              ),
                              child: Text('Φόρτωση...'),
                            ),
                            error: (_, e) => const InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Κάτοχος',
                                border: OutlineInputBorder(),
                              ),
                              child: Text('Σφάλμα φόρτωσης'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            actions: [
              FilledButton.tonal(
                onPressed: saveInProgress ? null : dismissGuard.cancelAndClose,
                child: const Text('Ακύρωση'),
              ),
              FormSaveButton(
                label: isEdit ? 'Αποθήκευση' : 'Προσθήκη',
                icon: Icons.save_outlined,
                saving: saveInProgress,
                onPressed: _canSubmitSave ? save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
