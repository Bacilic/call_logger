import 'package:call_logger/core/widgets/dialog_scrollable_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/dialog_snackbar_scope.dart';
import '../../../../core/widgets/draggable_dialog_shell.dart';
import '../../../../core/providers/settings_provider.dart';
import '../../../../core/providers/spell_check_provider.dart';
import '../../../../core/utils/search_text_normalizer.dart';
import '../../../../core/utils/user_similarity_finder.dart';
import '../../../../core/utils/user_identity_normalizer.dart';
import '../../../../core/utils/phone_list_parser.dart';
import '../../../../core/widgets/lexicon_spell_text_form_field.dart';
import '../../../../core/widgets/resizable_text_area.dart';
import '../../../../core/widgets/spell_check_controller.dart';
import '../../../../core/services/lansweeper_agent_identity_reader.dart';
import '../../../../core/services/lansweeper_identity_diagnosis.dart';
import '../../../../core/utils/name_parser.dart';
import '../../../../core/services/lookup_service.dart';
import '../../../calls/models/user_model.dart';
import '../../../calls/provider/lookup_provider.dart';
import '../../providers/directory_provider.dart';
import '../../models/catalog_validation_rules.dart';
import '../../models/department_kind.dart';
import '../../models/full_location_breadcrumb.dart';
import '../../services/catalog_validation_service.dart';
import '../../services/user_equipment_codes.dart';
import '../../services/user_move_consequences.dart';
import 'full_location_line.dart';
import 'location_field_help_icon.dart';
import '../../providers/catalog_validation_provider.dart';
import 'catalog_validation_hint_text.dart';
import 'form_single_save.dart';
import 'user_form_dismiss_guard.dart';
import 'user_form_equipment_chips.dart';
import 'user_form_equipment_link.dart';
import 'user_form_phone_policy.dart';
import 'user_form_save.dart';
import 'user_form_smart_text_field.dart';

/// Διάλογος φόρμας για δημιουργία/επεξεργασία/αντίγραφο χρήστη.
class UserFormDialog extends ConsumerStatefulWidget {
  const UserFormDialog({
    super.key,
    this.initialUser,
    required this.notifier,
    this.isClone = false,
    this.focusedField,
    this.onSaved,
  });

  final UserModel? initialUser;
  final DirectoryNotifier notifier;

  /// True = αντίγραφο: φόρμα προ-συμπληρωμένη, κουμπί «Προσθήκη».
  final bool isClone;
  final String? focusedField;
  final VoidCallback? onSaved;

  @override
  ConsumerState<UserFormDialog> createState() => UserFormDialogState();
}

/// Δημόσιο State: τα πεδία/στιγμιότυπα της φόρμας είναι ορατά στους
/// συνεργάτες της (φρουρός κλεισίματος, πολιτική τηλεφώνων, αποθήκευση).
class UserFormDialogState extends ConsumerState<UserFormDialog>
    with FormSingleSave<UserFormDialog>, DialogSnackbarHost {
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

  /// Φρουρός κλεισίματος (dirty έλεγχος + διάλογος αλλαγών).
  late final UserFormDismissGuard dismissGuard = UserFormDismissGuard(this);

  /// Πολιτική τηλεφώνων (συγκρούσεις τμήματος, αποκλειστικοί αριθμοί).
  late final UserFormPhonePolicy phonePolicy = UserFormPhonePolicy(this);

  /// Ροή αποθήκευσης (επιβεβαιώσεις + εγγραφή).
  late final UserFormSave saveFlow = UserFormSave(this);

  /// Ο εξοπλισμός που κουβαλά ο υπάλληλος (προβολή + άνοιγμα καρτέλας).
  late final UserFormEquipmentLink equipmentLink = UserFormEquipmentLink(this);

  /// Ξανασχεδιασμός της ενότητας εξοπλισμού μετά από αλλαγή στην καρτέλα του.
  void refreshEquipmentSection() {
    if (mounted) setState(() {});
  }

  final formKey = GlobalKey<FormState>();

  /// Αρχικό κείμενο τμήματος όπως στη βάση (εμφάνιση· επαναφορά στον διάλογο μεταφοράς).
  late final String initialDepartmentText;

  /// Κανονικοποιημένο κλειδί αρχικού τμήματος μόνο για σύγκριση dirty / διάλογο.
  late final String snapDepartmentNorm;
  late final String snapLastName;
  late final String snapFirstName;
  late final String snapNickname;
  late final String snapPhone;
  late final String snapNotes;
  late final String snapLocation;
  late final String snapLansweeperUsername;
  late final TextEditingController lastNameController;
  late final SpellCheckController firstNameController;

  /// Πώς φωνάζουν τον άνθρωπο. Χωρίς ορθογραφικό έλεγχο και χωρίς προτάσεις:
  /// τα «Γωγώ» και «Σίσυ» δεν είναι λέξεις λεξικού και δεν επαναλαμβάνονται
  /// αρκετά ώστε μια λίστα προτάσεων να βοηθά.
  late final TextEditingController nicknameController;
  late final TextEditingController phoneController;
  late final SpellCheckController departmentController;

  /// Πού κάθεται ο υπάλληλος. Ο εξοπλισμός του την κληρονομεί όταν δεν έχει δική του.
  late final SpellCheckController locationController;
  late final SpellCheckController notesController;

  /// Ταυτότητα στο Lansweeper (τομέας\όνομα ή email) — βάζει τον υπάλληλο
  /// ως αιτούντα στο ticket. Χωρίς ορθογραφικό έλεγχο: είναι λογαριασμός.
  late final TextEditingController lansweeperUsernameController;

  final FocusNode _lastNameFocusNode = FocusNode();
  final FocusNode _firstNameFocusNode = FocusNode();
  final FocusNode _phoneFocusNode = FocusNode();
  final FocusNode _departmentFocusNode = FocusNode();
  final FocusNode _locationFocusNode = FocusNode();
  final FocusNode _notesFocusNode = FocusNode();
  final FocusNode _lansweeperFocusNode = FocusNode();
  final FocusNode _nicknameFocusNode = FocusNode();

  /// Ταυτότητα πράκτορα (Ρυθμίσεις API) — μέτρο σύγκρισης για την ήπια
  /// υποψία τομέα στο αναγνωριστικό Lansweeper.
  /// Άγνωστη ώσπου να διαβαστεί — δες την ομώνυμη στην καρτέλα τμήματος.
  LansweeperAgentIdentity _lansweeperAgentIdentity =
      const LansweeperAgentIdentity.unavailable();

  bool get isEdit => widget.initialUser != null && !widget.isClone;

  /// Οι τιμές που περιγράφουν το τηλεφωνικό μας κέντρο.
  ///
  /// Χρησιμοποιούνται ως **γνώση** (τι μοιάζει με εσωτερικό), όχι ως κανόνας
  /// προειδοποίησης — γι' αυτό η προεπιλογή όταν δεν έχουν φορτώσει είναι οι
  /// εργοστασιακές τιμές και όχι «δεν ξέρω».
  CatalogValidationRules get catalogValidationRules =>
      ref.read(catalogValidationRulesProvider).value ??
      const CatalogValidationRules();

  /// Τι αλλάζει για τον άνθρωπο με το τμήμα που είναι γραμμένο τώρα.
  ///
  /// Μετριέται εδώ και όχι στην αποθήκευση: η στιγμή που ο χρήστης σκέφτεται
  /// τη μετακίνηση είναι η στιγμή που πληκτρολογεί το τμήμα. Ένας διάλογος στο
  /// τέλος θα ερχόταν αφού είχε ήδη αποφασίσει.
  ///
  /// Το αναγνωριστικό Lansweeper έχει δική του υπόδειξη ακριβώς από κάτω, οπότε
  /// η γραμμή δεν επαναλαμβάνει την προς-εταιρεία κατεύθυνσή του — μιλά μόνο
  /// για τον εξοπλισμό, και για την επιστροφή που ζητά αναγνωριστικό.
  String? get _departmentMoveNote {
    final userId = widget.initialUser?.id;
    if (!isEdit || userId == null) return null;

    final lookup = LookupService.instance;
    return userMoveConsequencesMessage(
      targetKind:
          lookup.findDepartmentByName(departmentController.text)?.kind ??
          DepartmentKind.hospital,
      consequences: judgeUserMove(
        previousKind: lookup.departmentKindById(
          widget.initialUser?.departmentId,
        ),
        targetKind:
            lookup.findDepartmentByName(departmentController.text)?.kind ??
            DepartmentKind.hospital,
        carriedEquipmentCount: UserEquipmentCodes.forUser(userId).length,
        lansweeperIsEmpty: lansweeperUsernameController.text.trim().isEmpty,
      ),
    );
  }

  /// Γεμίζει τα δύο πεδία με τον διαχωρισμό «(Γωγώ) Γεωργία», όταν η καρτέλα
  /// ανοίγει από το εύρημα του «Ελέγχου δεδομένων».
  ///
  /// **Πρόταση, όχι επέμβαση.** Τίποτα δεν γράφεται στη βάση: ο χρήστης βλέπει
  /// τα δύο πεδία χωρισμένα και αποφασίζει. Αν φύγει χωρίς αποθήκευση, ο
  /// φρουρός εξόδου τον ρωτά κανονικά, γιατί τα πεδία διαφέρουν πλέον από τα
  /// αποτυπώματα της εγγραφής.
  ///
  /// Δεν πατά ποτέ πάνω σε συμπληρωμένο ψευδώνυμο.
  void _proposeNicknameMigration() {
    if (nicknameController.text.trim().isNotEmpty) return;
    final split = NameParserUtility.splitNicknameFromName(
      firstNameController.text,
    );
    if (split == null) return;
    firstNameController.text = split.name;
    nicknameController.text = split.nickname;
    _onFieldChanged();
  }

  void _selectAll(TextEditingController c) {
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  @override
  void initState() {
    super.initState();
    final u = widget.initialUser;
    snapLastName = (u?.lastName ?? '').trim();
    snapFirstName = (u?.firstName ?? '').trim();
    snapNickname = (u?.nickname ?? '').trim();
    snapPhone = PhoneListParser.joinPhones(u?.phones ?? const []);
    snapNotes = (u?.notes ?? '').trim();
    snapLocation = (u?.location ?? '').trim();
    snapLansweeperUsername = (u?.lansweeperUsername ?? '').trim();
    initialDepartmentText = (u?.departmentName ?? '').trim();
    snapDepartmentNorm = SearchTextNormalizer.normalizeForSearch(
      initialDepartmentText,
    );

    lastNameController = TextEditingController(text: u?.lastName ?? '');
    firstNameController = SpellCheckController()..text = u?.firstName ?? '';
    nicknameController = TextEditingController(text: u?.nickname ?? '');
    phoneController = TextEditingController(
      text: PhoneListParser.joinPhones(u?.phones ?? const []),
    );
    departmentController = SpellCheckController()..text = initialDepartmentText;
    locationController = SpellCheckController()..text = (u?.location ?? '');
    notesController = SpellCheckController()..text = (u?.notes ?? '');
    lansweeperUsernameController = TextEditingController(
      text: u?.lansweeperUsername ?? '',
    );

    lastNameController.addListener(_onFieldChanged);
    firstNameController.addListener(_onFieldChanged);
    nicknameController.addListener(_onFieldChanged);
    phoneController.addListener(_onFieldChanged);
    departmentController.addListener(_onFieldChanged);
    locationController.addListener(_onFieldChanged);
    notesController.addListener(_onFieldChanged);
    lansweeperUsernameController.addListener(_onFieldChanged);
    _loadLansweeperAgentIdentity();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (widget.focusedField) {
        case 'lastName':
          _lastNameFocusNode.requestFocus();
          _selectAll(lastNameController);
          break;
        case 'phone':
          _phoneFocusNode.requestFocus();
          _selectAll(phoneController);
          break;
        case 'department':
          _departmentFocusNode.requestFocus();
          _selectAll(departmentController);
          break;
        case 'notes':
          _notesFocusNode.requestFocus();
          _selectAll(notesController);
          break;
        case 'lansweeperUsername':
          _lansweeperFocusNode.requestFocus();
          _selectAll(lansweeperUsernameController);
          break;
        case 'nickname':
          _proposeNicknameMigration();
          _nicknameFocusNode.requestFocus();
          _selectAll(nicknameController);
          break;
        case 'firstName':
        default:
          _firstNameFocusNode.requestFocus();
          _selectAll(firstNameController);
          break;
      }
    });
  }

  /// Αποτυχία φόρτωσης = καμία πορτοκαλί υποψία τομέα — ούτε με το εφεδρικό
  /// μέτρο, που θα μπορούσε να είναι άλλος τομέας από τον πραγματικό.
  Future<void> _loadLansweeperAgentIdentity() async {
    final identity = await readLansweeperAgentIdentity();
    if (!mounted) return;
    setState(() => _lansweeperAgentIdentity = identity);
  }

  @override
  void dispose() {
    lastNameController.removeListener(_onFieldChanged);
    firstNameController.removeListener(_onFieldChanged);
    nicknameController.removeListener(_onFieldChanged);
    phoneController.removeListener(_onFieldChanged);
    departmentController.removeListener(_onFieldChanged);
    locationController.removeListener(_onFieldChanged);
    notesController.removeListener(_onFieldChanged);
    lansweeperUsernameController.removeListener(_onFieldChanged);

    _lastNameFocusNode.dispose();
    _firstNameFocusNode.dispose();
    _phoneFocusNode.dispose();
    _departmentFocusNode.dispose();
    _locationFocusNode.dispose();
    _notesFocusNode.dispose();
    _lansweeperFocusNode.dispose();
    _nicknameFocusNode.dispose();

    lastNameController.dispose();
    firstNameController.dispose();
    nicknameController.dispose();
    phoneController.dispose();
    departmentController.dispose();
    locationController.dispose();
    notesController.dispose();
    lansweeperUsernameController.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  String? _requiredValidator(String? v) =>
      (v?.trim().isEmpty ?? true) ? 'Υποχρεωτικό' : null;

  String buildUserDisplayName() {
    final f = firstNameController.text.trim();
    final l = lastNameController.text.trim();
    if (f.isEmpty && l.isEmpty) return '—';
    return '$f $l'.trim();
  }

  String snapDisplayName() {
    final f = snapFirstName.trim();
    final l = snapLastName.trim();
    if (f.isEmpty && l.isEmpty) return '—';
    return '$f $l'.trim();
  }

  bool nameIdentityChanged() {
    return UserIdentityNormalizer.identityKeyForPerson(
          snapFirstName,
          snapLastName,
        ) !=
        UserIdentityNormalizer.identityKeyForPerson(
          firstNameController.text,
          lastNameController.text,
        );
  }

  /// Υπάρχουσες εγγραφές καταλόγου με ίδιο ή παρόμοιο ονοματεπώνυμο,
  /// εκτός τρέχουσας/πηγής αντίγραφου.
  List<UserSimilarityMatch> findSimilarUsers() {
    final int? excludeId =
        widget.initialUser != null && (isEdit || widget.isClone)
        ? widget.initialUser!.id
        : null;
    return UserSimilarityFinder.findSimilarUsers(
      users: widget.notifier.allUsersForUi,
      firstName: firstNameController.text,
      lastName: lastNameController.text,
      excludeUserId: excludeId,
    );
  }

  /// «Κτίριο › Όροφος › Τμήμα › Τοποθεσία» για τον υπάλληλο που επεξεργάζεται.
  ///
  /// Το κτίριο και ο όροφος προκύπτουν από το τμήμα που γράφεται εκείνη τη
  /// στιγμή στη φόρμα, οπότε η γραμμή ακολουθεί την πληκτρολόγηση.
  String _fullLocationText() {
    final lookup = LookupService.instance;
    final deptId = lookup.findDepartmentByName(departmentController.text)?.id;
    return fullLocationBreadcrumb(
      building: lookup.getDepartmentBuilding(deptId),
      floor: lookup.getDepartmentFloor(deptId),
      department: departmentController.text,
      location: locationController.text,
    );
  }

  String get _title {
    if (isEdit) return 'Επεξεργασία Υπαλλήλου';
    if (widget.isClone) return 'Αντίγραφο Υπαλλήλου';
    return 'Νέος Υπάλληλος';
  }

  /// Μοναδικά επώνυμα από κατάλογο· ίδιο [UserIdentityNormalizer] κλειδί επωνύμου → μία πρόταση.
  List<String> _catalogLastNameOptionsSorted() {
    final byKey = <String, String>{};
    for (final u in widget.notifier.allUsersForUi) {
      if (u.isDeleted) continue;
      final last = u.lastName?.trim() ?? '';
      if (last.isEmpty) continue;
      final key = UserIdentityNormalizer.identityKeyForPerson('', last);
      if (key.isEmpty) continue;
      byKey.putIfAbsent(key, () => last);
    }
    final list = byKey.values.toList();
    list.sort(
      (a, b) =>
          SearchTextNormalizer.normalizeForSearch(a)
              .compareTo(SearchTextNormalizer.normalizeForSearch(b)),
    );
    return list;
  }

  /// Μοναδικά ονόματα μόνο από χρήστες με ίδιο κανονικοποιημένο επώνυμο με το πεδίο επωνύμου.
  List<String> _catalogFirstNameOptionsSortedForLast(String lastFieldText) {
    final lastKey = UserIdentityNormalizer.identityKeyForPerson(
      '',
      lastFieldText,
    );
    if (lastKey.isEmpty) return const [];
    final byKey = <String, String>{};
    for (final u in widget.notifier.allUsersForUi) {
      if (u.isDeleted) continue;
      if (UserIdentityNormalizer.identityKeyForPerson('', u.lastName) !=
          lastKey) {
        continue;
      }
      final first = u.firstName?.trim() ?? '';
      if (first.isEmpty) continue;
      final fk = UserIdentityNormalizer.identityKeyForPerson(first, '');
      if (fk.isEmpty) continue;
      byKey.putIfAbsent(fk, () => first);
    }
    final list = byKey.values.toList();
    list.sort(
      (a, b) =>
          SearchTextNormalizer.normalizeForSearch(a)
              .compareTo(SearchTextNormalizer.normalizeForSearch(b)),
    );
    return list;
  }

  Widget _nameAutocompleteOptionsView(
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

  /// Ετικέτα λίστας προτάσεων: «2914 (Φαρμακείο - Βασίλης Πρόβος)».
  /// Μόνο για εμφάνιση — η επιλογή γράφει σκέτο τον αριθμό.
  String _phoneAutocompleteListLabel(String phone) {
    final lookup = LookupService.instance;
    final owners = lookup
        .findUsersByPhone(phone)
        .where((u) => !u.isDeleted)
        .toList();
    final names = owners
        .map((u) => (u.name ?? '').trim())
        .where((n) => n.isNotEmpty)
        .toList();
    String? dept;
    final ownerDeptIds = owners
        .map((u) => u.departmentId)
        .whereType<int>()
        .toSet();
    if (ownerDeptIds.length == 1) {
      dept = lookup.departmentIdToName[ownerDeptIds.single]?.trim();
    } else if (owners.length == 1) {
      dept = (owners.first.departmentName ?? '').trim();
    }
    if (dept == null || dept.isEmpty) {
      final usage = lookup.checkPhoneUsage(phone);
      dept = usage.departmentName?.trim();
    }
    if ((dept == null || dept.isEmpty) && names.isEmpty) {
      return phone;
    }
    if (names.isEmpty) {
      return '$phone ($dept)';
    }
    if (dept == null || dept.isEmpty) {
      return '$phone (${names.join(', ')})';
    }
    return '$phone ($dept - ${names.join(', ')})';
  }

  String _phoneDisplayStringForAutocompleteOption(String option) {
    final text = phoneController.text;
    final offset = phoneController.selection.isValid
        ? phoneController.selection.extentOffset
        : text.length;
    return PhoneListParser.replaceActiveSegment(
      text: text,
      cursor: offset,
      replacement: option,
    ).text;
  }

  Iterable<String> _phoneAutocompleteOptions(TextEditingValue value) {
    final offset = value.selection.isValid
        ? value.selection.extentOffset
        : value.text.length;
    final segment = PhoneListParser.activeSegmentBounds(
      value.text,
      offset,
    ).segmentIn(value.text);
    return PhoneListParser.autocompletePhonesForSegment(
      allKnownPhones: LookupService.instance.getAllKnownPhones(),
      segmentQuery: segment,
    );
  }

  /// «Όνομα και επώνυμο ανάποδα» — μόνο για ονοματεπώνυμο νέο ή αλλαγμένο.
  ///
  /// Σε καρτέλα που ανοίγει χωρίς αλλαγή στο όνομα η ερώτηση έχει ήδη
  /// απαντηθεί: είτε διορθώθηκε, είτε κρίθηκε «Σωστό» στον Έλεγχο δεδομένων.
  /// Χωρίς αυτόν τον φρουρό, η «Μαργαρίτα Ελένη» θα προειδοποιούσε σε κάθε
  /// άνοιγμα της καρτέλας της.
  String? _reversedNameHint(CatalogValidationService? validation) {
    if (validation == null) return null;
    final firstName = firstNameController.text;
    final lastName = lastNameController.text;
    final original = isEdit ? widget.initialUser : null;
    String norm(String? value) =>
        SearchTextNormalizer.normalizeForSearch(value ?? '');
    if (original != null &&
        norm(original.firstName) == norm(firstName) &&
        norm(original.lastName) == norm(lastName)) {
      return null;
    }
    return validation
        .reversedNameVerdict(
          firstName: firstName,
          lastName: lastName,
          catalog: LookupService.instance.reversedNameDetector,
          selfId: original?.id,
        )
        ?.message;
  }

  @override
  Widget build(BuildContext context) {
    ref
        .watch(spellCheckServiceProvider)
        .whenData(firstNameController.attachSpellService);
    ref
        .watch(enableSpellCheckProvider)
        .whenData(firstNameController.setSpellCheckEnabled);
    ref
        .watch(spellCheckServiceProvider)
        .whenData(departmentController.attachSpellService);
    ref
        .watch(enableSpellCheckProvider)
        .whenData(departmentController.setSpellCheckEnabled);

    final lookupAsync = ref.watch(lookupServiceProvider);
    final departmentNames = lookupAsync.maybeWhen(
      data: (bundle) => bundle.service.departments
          .map((d) => d.name.trim())
          .where((name) => name.isNotEmpty)
          .toList(),
      orElse: () => const <String>[],
    );
    final lastNameOptions = _catalogLastNameOptionsSorted();
    final firstNameOptions = _catalogFirstNameOptionsSortedForLast(
      lastNameController.text,
    );
    // Κανόνες επικύρωσης (υποδείξεις, όχι απαγορεύσεις) — όσο φορτώνουν,
    // απλώς δεν εμφανίζονται υποδείξεις.
    final validation = ref
        .watch(catalogValidationServiceProvider)
        .asData
        ?.value;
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
          title: Text(_title),
          builder: (titleHandle) => AlertDialog(
            title: titleHandle,
            // Το οριζόντιο περιθώριο περνά μέσα στο scrollable, ώστε η μπάρα
            // κύλησης να μένει στην άκρη του διαλόγου και όχι πάνω στα πεδία.
            contentPadding: const EdgeInsets.fromLTRB(0, 20, 0, 24),
            content: Form(
              key: formKey,
              child: DialogScrollableContent(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RawAutocomplete<String>(
                      textEditingController: lastNameController,
                      focusNode: _lastNameFocusNode,
                      optionsBuilder: (textEditingValue) {
                        final q = SearchTextNormalizer.normalizeForSearch(
                          textEditingValue.text,
                        );
                        if (q.isEmpty) return lastNameOptions;
                        return lastNameOptions.where(
                          (name) => SearchTextNormalizer.matchesNormalizedQuery(
                            name,
                            q,
                          ),
                        );
                      },
                      displayStringForOption: (option) => option,
                      onSelected: (selection) {
                        lastNameController.text = selection;
                        _onFieldChanged();
                      },
                      fieldViewBuilder: (context, controller, focusNode, _) {
                        return UserFormSmartTextField(
                          controller: controller,
                          focusNode: focusNode,
                          decoration: const InputDecoration(
                            labelText: 'Επώνυμο',
                            border: OutlineInputBorder(),
                          ),
                          validator: _requiredValidator,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => _onFieldChanged(),
                        );
                      },
                      optionsViewBuilder: (context, onSelected, options) {
                        return _nameAutocompleteOptionsView(
                          context,
                          onSelected,
                          options,
                        );
                      },
                    ),
                    CatalogValidationHintText(
                      hint: validation?.lastNameHint(
                        lastName: lastNameController.text,
                        firstName: firstNameController.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Όνομα και ψευδώνυμο στην ίδια γραμμή: ανήκουν στο ίδιο
                    // πράγμα — πώς λέγεται και πώς τον φωνάζουν. Το τύλιγμα σε
                    // Row είναι ΣΤΑΘΕΡΟ, ποτέ υπό όρους: ένα autocomplete που
                    // αλλάζει γονιό ξαναστήνεται και χάνει την εστίασή του.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RawAutocomplete<String>(
                                textEditingController: firstNameController,
                                focusNode: _firstNameFocusNode,
                                optionsBuilder: (textEditingValue) {
                                  if (firstNameOptions.isEmpty) {
                                    return const Iterable<String>.empty();
                                  }
                                  final q =
                                      SearchTextNormalizer.normalizeForSearch(
                                        textEditingValue.text,
                                      );
                                  if (q.isEmpty) return firstNameOptions;
                                  return firstNameOptions.where(
                                    (name) =>
                                        SearchTextNormalizer.matchesNormalizedQuery(
                                          name,
                                          q,
                                        ),
                                  );
                                },
                                displayStringForOption: (option) => option,
                                onSelected: (selection) {
                                  firstNameController.text = selection;
                                  _onFieldChanged();
                                },
                                fieldViewBuilder:
                                    (context, controller, focusNode, _) {
                                      return UserFormSmartTextField(
                                        controller: controller,
                                        focusNode: focusNode,
                                        decoration: const InputDecoration(
                                          labelText: 'Όνομα',
                                          border: OutlineInputBorder(),
                                        ),
                                        validator: _requiredValidator,
                                        textCapitalization:
                                            TextCapitalization.words,
                                        lexiconSpellAssist: true,
                                        onChanged: (_) => _onFieldChanged(),
                                      );
                                    },
                                optionsViewBuilder:
                                    (context, onSelected, options) {
                                      return _nameAutocompleteOptionsView(
                                        context,
                                        onSelected,
                                        options,
                                      );
                                    },
                              ),
                              CatalogValidationHintText(
                                hint: validation?.personNameHint(
                                  firstNameController.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: nicknameController,
                                focusNode: _nicknameFocusNode,
                                decoration: const InputDecoration(
                                  labelText: 'Ψευδώνυμο',
                                  border: OutlineInputBorder(),
                                ),
                                textCapitalization: TextCapitalization.words,
                                onChanged: (_) => _onFieldChanged(),
                              ),
                              CatalogValidationHintText(
                                hint: validation?.nicknameHint(
                                  nickname: nicknameController.text,
                                  firstName: firstNameController.text,
                                  lastName: lastNameController.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    CatalogValidationHintText(
                      hint: _reversedNameHint(validation),
                    ),
                    const SizedBox(height: 12),
                    RawAutocomplete<String>(
                      textEditingController: phoneController,
                      focusNode: _phoneFocusNode,
                      optionsBuilder: _phoneAutocompleteOptions,
                      displayStringForOption:
                          _phoneDisplayStringForAutocompleteOption,
                      onSelected: (option) {
                        final offset = phoneController.selection.isValid
                            ? phoneController.selection.extentOffset
                            : phoneController.text.length;
                        final updated = PhoneListParser.replaceActiveSegment(
                          text: phoneController.text,
                          cursor: offset,
                          replacement: option,
                        );
                        final cursorPos = updated.cursor;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted) return;
                          phoneController.selection = TextSelection.collapsed(
                            offset: cursorPos.clamp(
                              0,
                              phoneController.text.length,
                            ),
                          );
                        });
                        _onFieldChanged();
                      },
                      fieldViewBuilder: (context, controller, focusNode, _) {
                        return UserFormSmartTextField(
                          controller: controller,
                          focusNode: focusNode,
                          decoration: const InputDecoration(
                            labelText: 'Τηλέφωνο',
                            border: OutlineInputBorder(),
                            hintText: 'Πολλαπλά τηλέφωνα χωρισμένα με κόμμα',
                          ),
                          keyboardType: TextInputType.phone,
                          onChanged: (_) => _onFieldChanged(),
                        );
                      },
                      optionsViewBuilder: (context, onSelected, options) {
                        return Align(
                          alignment: Alignment.topLeft,
                          child: Material(
                            elevation: 4,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: 420,
                                maxHeight: 220,
                              ),
                              child: ListView.builder(
                                padding: EdgeInsets.zero,
                                shrinkWrap: true,
                                itemCount: options.length,
                                itemBuilder: (context, index) {
                                  final option = options.elementAt(index);
                                  return ListTile(
                                    dense: true,
                                    title: Text(
                                      _phoneAutocompleteListLabel(option),
                                    ),
                                    onTap: () => onSelected(option),
                                  );
                                },
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    CatalogValidationHintText(
                      hint: validation?.phonesFieldHint(phoneController.text),
                    ),
                    const SizedBox(height: 12),
                    RawAutocomplete<String>(
                      textEditingController: departmentController,
                      focusNode: _departmentFocusNode,
                      optionsBuilder: (textEditingValue) {
                        final q = SearchTextNormalizer.normalizeForSearch(
                          textEditingValue.text,
                        );
                        if (q.isEmpty) return departmentNames;
                        return departmentNames.where(
                          (name) => SearchTextNormalizer.matchesNormalizedQuery(
                            name,
                            q,
                          ),
                        );
                      },
                      displayStringForOption: (option) => option,
                      onSelected: (selection) {
                        departmentController.text = selection;
                        _onFieldChanged();
                      },
                      fieldViewBuilder: (context, controller, focusNode, _) {
                        return UserFormSmartTextField(
                          controller: controller,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            labelText: 'Τμήμα',
                            border: const OutlineInputBorder(),
                            helperText: _departmentMoveNote,
                            helperMaxLines: 3,
                          ),
                          textCapitalization: TextCapitalization.none,
                          lexiconSpellAssist: true,
                          onChanged: (_) => _onFieldChanged(),
                        );
                      },
                      optionsViewBuilder: (context, onSelected, options) {
                        return _nameAutocompleteOptionsView(
                          context,
                          onSelected,
                          options,
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    LexiconSpellTextFormField(
                      controller: locationController,
                      focusNode: _locationFocusNode,
                      decoration: const InputDecoration(
                        labelText: 'Τοποθεσία',
                        border: OutlineInputBorder(),
                        suffixIcon: LocationFieldHelpIcon(),
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    FullLocationLine(text: _fullLocationText()),
                    const SizedBox(height: 12),
                    ResizableTextArea(
                      controller: notesController,
                      focusNode: _notesFocusNode,
                      decoration: const InputDecoration(
                        labelText: 'Σημειώσεις',
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final department = LookupService.instance
                            .findDepartmentByName(departmentController.text);
                        // Εταιρεία ή εξωτερική μονάδα: η τιμή δεν διαβάζεται από
                        // κανέναν, οπότε το πεδίο κρύβεται — αλλά ο controller
                        // κρατά την τιμή και η αποθήκευση τη γράφει ανέγγιχτη.
                        // Άγνωστο τμήμα διαβάζεται ως νοσοκομείο: όσο
                        // πληκτρολογείτε, το πεδίο δεν αναβοσβήνει.
                        if (!(department?.kind.participatesInLansweeper ??
                            true)) {
                          final note = lansweeperIdentityHiddenNote(
                            lansweeperUsernameController.text,
                          );
                          if (note == null) return const SizedBox.shrink();
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              note,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          );
                        }
                        // Προειδοποίηση, ποτέ απαγόρευση: ο κατάλογος έχει πάντα
                        // την εξαίρεση που κανένας κανόνας δεν προέβλεψε. Ποιο
                        // μήνυμα κερδίζει το κρίνει ΜΙΑ καθαρή συνάρτηση — εδώ
                        // μένει μόνο το χρώμα.
                        final hint = lansweeperIdentityFieldHint(
                          identity: lansweeperUsernameController.text,
                          referenceDomain: lansweeperReferenceDomain(
                            agent: _lansweeperAgentIdentity,
                            knownIdentities: [
                              for (final u in LookupService.instance.users)
                                u.lansweeperUsername ?? '',
                            ],
                          ),
                        );
                        final helperColor = switch (hint.tone) {
                          LansweeperIdentityHintTone.error => Theme.of(
                            context,
                          ).colorScheme.error,
                          LansweeperIdentityHintTone.suspicion =>
                            Colors.orange.shade800,
                          LansweeperIdentityHintTone.neutral => null,
                        };
                        return TextFormField(
                          controller: lansweeperUsernameController,
                          focusNode: _lansweeperFocusNode,
                          decoration: InputDecoration(
                            labelText: 'Αναγνωριστικό Lansweeper',
                            hintText: r'τομέας\όνομα.χρήστη ή email',
                            helperText: hint.text,
                            helperMaxLines: 3,
                            helperStyle: helperColor == null
                                ? null
                                : TextStyle(color: helperColor),
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (_) => _onFieldChanged(),
                        );
                      },
                    ),
                    if (equipmentLink.isVisible)
                      UserFormEquipmentChips(
                        entries: equipmentLink.entries,
                        onTapEquipment: equipmentLink.openEquipment,
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saveInProgress ? null : dismissGuard.cancelAndClose,
                child: const Text('Ακύρωση'),
              ),
              FormSaveButton(
                label: isEdit ? 'Αποθήκευση' : 'Προσθήκη',
                saving: saveInProgress,
                onPressed: dismissGuard.isDirty ? saveFlow.save : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
