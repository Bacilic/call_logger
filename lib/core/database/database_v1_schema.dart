import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import '../utils/search_text_normalizer.dart';
import 'database_foreign_keys.dart';
import 'database_schema_version.dart';

/// User-visible schema version (squashed v1· v2 = στήλες τμήμα/τοποθεσία στον εξοπλισμό).
/// v4: departments.name = display, departments.name_key = normalized unique key.
/// v5: phones.department_id for shared-location policy.
/// v6: user_dictionary για προσωπικό λεξικό ορθογραφίας.
/// v7: full_dictionary master λεξικό.
/// v8: user_dictionary.language για φίλτρο γλώσσας στα πρόχειρα (combined lexicon).
/// v9: letters_count + diacritic_mark_count σε full_dictionary και user_dictionary.
/// v10: equipment.remote_params (JSON παραμέτρων απομακρυσμένης σύνδεσης).
/// v11: πίνακας remote_tools, στήλη remote_tool_args.remote_tool_id.
/// v12: remote_tools.arguments_json, remote_tools.test_target_ip (ορίσματα JSON ανά εργαλείο).
/// v13: remote_tools.password (κωδικός ανά εργαλείο για {PASSWORD}).
/// v14: αφαίρεση remote_tools.use_global_password (το {PASSWORD} ακολουθεί πάντα το πεδίο password).
/// v15: remote_tools.deleted_at (soft delete) + equipment.default_remote_tool ως id (TEXT).
/// v16: remote_tools.slug + detection_kind → στήλη role (ToolRole).
/// v17: remote_tools.is_exclusive (αποκλειστική εμφάνιση στο UI κλήσεων).
/// v18: audit_log entity columns + indexes για φίλτρα/side panel.
/// v19: remote_tools — αφαίρεση legacy στηλών (placeholders σε arguments_json).
/// v20: πίνακας `building_map_floors` (φύλλα κάτοψης κτιρίου).
/// v21: `departments.group_name`, `departments.floor_id` (ομαδοποίηση στον χάρτη).
/// v22: `departments.map_label_offset_*`, `departments.map_anchor_offset_*`, `departments.map_custom_name`.
/// v23: `tasks.origin` (πηγή δημιουργίας εκκρεμότητας).
/// v24: `audit_log.search_text` για αναζήτηση τίτλου χωρίς action.
/// v25: backfill `search_text` με ρητές υποενέργειες (προσθήκη/αφαίρεση/αλλαγή).
/// v26: πλήρης στοίχιση `search_text` με UI αλλαγών (1:1 κανονικοποιημένα).
/// v27: lansweeper sync state columns σε `calls` + πίνακας `call_external_links`.
/// v28: phones.is_deleted (soft delete κοινόχρηστων τηλεφώνων).
/// v29: user_dictionary.display_word (ορθογραφημένη μορφή, ξεχωριστά από κλειδί).
/// v30: departments.map_label_font_scale (κλίμακα μεγέθους ετικέτας χάρτη ανά τμήμα).
/// v31: departments.map_label_width / map_label_height (πλαίσιο ετικέτας χάρτη σε px καμβά).
/// v32: κανονικοποίηση audit «συσχέτιση από κλήση» (μόνο δεδομένα, χωρίς αλλαγή σχήματος).
/// v33: ανακατασκευή audit_log.search_text (μόνο δεδομένα — καθαρισμός ευρετηρίου).
/// v34: μετονομασία γενικών ενεργειών audit «ΤΡΟΠΟΠΟΙΗΣΗ» σε ενέργειες ανά οντότητα (μόνο δεδομένα).
/// v35: αναδρομικός καθαρισμός ιστορικού audit (συγχώνευση διπλών εγγραφών, μόνο δεδομένα).
/// v37: `calls.search_index` με τον αριθμό ticket Lansweeper (μόνο δεδομένα).
/// v38: δηλωμένα foreign keys στις σχέσεις που έχουν έναν ιδιοκτήτη
/// (συσχετίσεις, παιδιά, ζωντανές αναφορές) + `PRAGMA foreign_keys = ON`.
/// v39: ανακατασκευή `search_text` του audit με τις συμπληρωμένες ελληνικές
/// ετικέτες πεδίων (μόνο δεδομένα).
/// v40: `tasks.completed_at` — στιγμή ολοκλήρωσης που επιβιώνει της αναίρεσης.
/// v41: `calls.issue_refined` / `solution` / `refined_source` / `refined_at` —
/// το εξευγενισμένο κείμενο που φεύγει προς Lansweeper επιστρέφει στην κλήση.
/// v42: ο `knowledge_base` γίνεται πραγματική Βάση Γνώσης (σύμπτωμα, κατηγορία,
/// κλήση προέλευσης, μετρητής χρήσης, ευρετήριο αναζήτησης).
/// v43: η `calls.issue_refined` καταργείται — κάθε κλήση έχει ΜΙΑ Περιγραφή
/// (`issue`), που η φόρμα Lansweeper αντικαθιστά με το καθαρό κείμενο· όπου
/// υπήρχε καθαρό, γίνεται η νέα τιμή του `issue` και το ευρετήριο ξαναχτίζεται.
/// v44: `users.lansweeper_username` (τομέας\\όνομα ή email του χρήστη στο
/// Lansweeper) και `equipment.lansweeper_asset_name` (όνομα asset) — τα
/// αναγνωριστικά που βάζουν αυτόματα αιτούντα και εξοπλισμό στο ticket.
/// v45: `departments.lansweeper_usernames` — οι γενικοί λογαριασμοί του
/// τμήματος, για κλήσεις όπου ο καλών είναι άγνωστος ή δεν έχει δικό του.
/// v46: διαγραφή των ρυθμίσεων της καταργημένης «Αυτόματης σύνδεσης Help
/// Desk» από το `app_settings` — μαζί και ο αποθηκευμένος κωδικός web
/// console (μόνο δεδομένα).
/// v47: πίνακας `operators` — οι χρήστες της ίδιας της εφαρμογής, ξεχωριστοί
/// από τους υπαλλήλους του καταλόγου (`users`). Κρατά ποιος ταυτίζεται με ποιον
/// λογαριασμό Windows και ποια δικαιώματα του έχουν οριστεί ρητά. Καθαρή
/// προσθήκη, χωρίς δεσμούς προς υπάρχοντες πίνακες: παλαιότερη έκδοση της
/// εφαρμογής συνεχίζει να ανοίγει τη βάση κανονικά.
/// v48: πίνακας `operator_settings` — οι προσωπικές ρυθμίσεις κάθε χρήστη
/// (key-value ανά προφίλ), ώστε να τον ακολουθούν σε όποιον υπολογιστή καθίσει.
/// Καθαρή προσθήκη, χωρίς δεσμούς, για τον ίδιο λόγο με τον `operators`.
/// v49: διαγραφή νεκρών κλειδιών από το `app_settings` — μόνο δεδομένα, καμία
/// αλλαγή δομής. Πρώτο το `vnc_password`: **κωδικός σε απλό κείμενο** μέσα σε
/// πίνακα που φαίνεται από την ίδια την εφαρμογή (Περιήγηση Βάσης).
/// v50: πίνακας `operator_presence` — πότε είδε τελευταία φορά τη βάση ο κάθε
/// χρήστης, από κάθε σταθμό. Καθαρή προσθήκη, χωρίς δεσμούς, όπως οι δύο
/// προηγούμενοι πίνακες των χρηστών.
/// v51: το ιστορικό λέει «Υπάλληλος» και στην αναζήτηση — μετονομασία της
/// ενέργειας «ΤΡΟΠΟΠΟΙΗΣΗ ΧΡΗΣΤΗ» και ξαναχτίσιμο του ευρετηρίου. Μόνο
/// δεδομένα, καμία αλλαγή δομής.
/// v52: `operator_presence.instance` — ποιο ανοιχτό αντίγραφο κρατά το ίχνος.
/// Χωρίς αυτό, η αλλαγή χρήστη άφηνε τον προηγούμενο «συνδεδεμένο» για τρία
/// λεπτά στον ίδιο υπολογιστή με τον νέο.
/// v55: `remote_tools.connect_wait_seconds` — πόσο κλειδώνει το κουμπί μετά
/// από επιβεβαιωμένη εκκίνηση, ώστε τα επαναλαμβανόμενα πατήματα να μην
/// ανοίγουν αλλεπάλληλες συνεδρίες. Καθαρή προσθήκη με προεπιλογή: παλαιότερη
/// έκδοση της εφαρμογής γράφει χωρίς τη στήλη και το DEFAULT τη συμπληρώνει.
/// v57: `operators.avatar_key` — ποιο εικονίδιο φοράει κάθε χρήστης. Καθαρή
/// προσθήκη με κενή προεπιλογή: παλαιότερη έκδοση της εφαρμογής αγνοεί τη
/// στήλη και δείχνει αρχικά, όπως έκανε πάντα.
/// v58: `departments.kind` — νοσοκομείο, εταιρεία ή εξωτερική μονάδα.
/// v59: `users.nickname` — το πώς φωνάζουν τον άνθρωπο, με δικό του πεδίο αντί
/// για παρένθεση μέσα στο «Όνομα». Καθαρή προσθήκη με κενή προεπιλογή· καμία
/// υπάρχουσα εγγραφή δεν μεταφέρεται αυτόματα.
/// v60: `operator_presence.app_version` — ποια έκδοση τρέχει κάθε ανοιχτή
/// συνεδρία. Καθαρή προσθήκη με κενή προεπιλογή· η στήλη γεμίζει μόνη της με
/// τον πρώτο παλμό κάθε εφαρμογής.
/// v61: `tasks.closed_by_operator_id` — ποιος ολοκλήρωσε την εκκρεμότητα.
/// Καθαρή προσθήκη με κενή προεπιλογή: οι ήδη κλεισμένες μένουν κενές, γιατί
/// η απάντηση για εκείνες υπάρχει μόνο στο Ιστορικό και δεν εφευρίσκεται.
/// v62: `task_notifications` — η ουρά «τι περιμένει να δει ο καθένας» για
/// αναθέσεις, αφαιρέσεις ανάθεσης και κλεισίματα ξένων εκκρεμοτήτων. Νέος
/// πίνακας, άδειος: καμία υπάρχουσα εγγραφή δεν γεννά αναδρομικά ειδοποίηση.
/// v65: `tasks.lansweeper_state` / `lansweeper_main_ticket_id` /
/// `lansweeper_last_sync_at` — η εκκρεμότητα θυμάται πλέον αν έγινε αίτημα στο
/// Lansweeper, όπως ήδη θυμάται η κλήση. Καθαρές προσθήκες· οι υπάρχουσες
/// ξεκινούν «ακαταχώρητες», που είναι η αλήθεια για όλες τους.
/// v68: `building_map_floor_images` — η εικόνα κάθε κάτοψης ζει πια μέσα στη
/// βάση, ώστε όλοι οι σταθμοί να βλέπουν την ίδια. Νέος πίνακας, άδειος: τις
/// σημερινές εικόνες τις ανεβάζει ρητά ο διαχειριστής.
/// v69: `building_map_plan_elements` και `building_map_floor_state` — ο νέος,
/// σχεδιασμένος χάρτης (τοίχοι, ανοίγματα, και ό,τι ακολουθήσει) και η
/// κατάσταση κάθε ορόφου (πατρόν, βαθμονόμηση, ενεργός ή όχι). Νέοι πίνακες,
/// άδειοι, χωρίς δεσμούς: ο παλιός χάρτης συνεχίζει όπως ήταν.
/// v70: `building_map_plan_elements.label_dx` / `label_dy` — το όνομα ενός
/// χώρου μετακινείται από το κέντρο του. Καθαρές προσθήκες· κενό = στο κέντρο,
/// όπως ήταν ως τώρα.
/// v71: `building_map_object_kinds`, `building_map_objects` και
/// `building_map_placements` — τα αντικείμενα του νέου χάρτη (εκτυπωτές,
/// έπιπλα…), τα είδη τους, και οι θέσεις υπαλλήλων, τηλεφώνων και εξοπλισμού
/// του Καταλόγου. Νέοι πίνακες, άδειοι, χωρίς δεσμούς· οι πίνακες του
/// Καταλόγου δεν αποκτούν καμία στήλη.
/// v72: `building_map_placements.rotation_degrees` — και τα σύμβολα του
/// Καταλόγου (υπολογιστής, τηλέφωνο, άνθρωπος) γυρίζουν στον χάρτη. Καθαρή
/// προσθήκη· κενό = όρθιο, όπως ως τώρα.
/// v73: `building_map_object_kinds.show_info` — κάθε είδος ορίζει αν δείχνει
/// πληροφορίες με το ποντίκι (π.χ. τα έπιπλα όχι, για να μην κάνουν θόρυβο).
/// Καθαρή προσθήκη· προεπιλογή «ναι», όπως ως τώρα.
/// v74: το δίκτυο του νέου χάρτη — `building_map_objects.rack_u` /
/// `rack_units` / `stack_id` / `stack_unit` (θέση και ύψος σε U μέσα σε
/// καμπίνα, μονάδα stack), και οι πίνακες `building_map_ports`,
/// `building_map_cables`, `building_map_cable_ends`. Καθαρές προσθήκες, νέοι
/// πίνακες άδειοι· οι πίνακες του Καταλόγου δεν αποκτούν καμία στήλη.
/// v75: `building_map_objects.port_type` — το πρόθεμα των θυρών ενός switch
/// στο πρότυπο Cisco (Fa, Gi, Te). Καθαρή προσθήκη· κενό = Gi.
/// v76: `building_map_floor_patterns` — η εικόνα πατρόν φεύγει από τη γραμμή
/// κατάστασης του ορόφου σε δικό της πίνακα, ώστε ούτε η ανάγνωση της
/// κατάστασης ούτε οι αλλαγές στον χάρτη να την κατεβάζουν από το δίκτυο.
/// v77: `building_map_plan_elements.thickness_cm` — κάθε τοίχος του νέου χάρτη
/// έχει δικό του πάχος. Καθαρή προσθήκη· κενό = το πάχος που είχαν όλοι ως
/// τώρα.
/// v78: `building_map_objects.port_separator` — το διαχωριστικό ανάμεσα στο
/// όνομα ενός patch panel και στον αριθμό της θύρας (κενό = αυτόματο), και
/// `building_map_object_kinds.has_network` — αν οι συσκευές του είδους έχουν
/// IP και όνομα Lansweeper.
/// v79: `building_map_objects.rack_from_bottom` — η καμπίνα αριθμεί τα U της
/// από κάτω (1) ή από πάνω (0). Οι υπάρχουσες μένουν από πάνω· οι νέες
/// γεννιούνται από κάτω. Η θέση `rack_u` μετρά πάντα από πάνω.
/// v80: ομάδες θυρών σε μία συσκευή (24 × 1G + 4 × 10G) —
/// `building_map_objects.port_groups` (JSON: πρόθεμα, ταχύτητα, «συνεχίζει»)
/// και `building_map_ports.group_index`· ο αριθμός θύρας γίνεται μοναδικός
/// μέσα στην ομάδα. Οι υπάρχουσες θύρες μένουν στην πρώτη ομάδα, με τα ίδια
/// ονόματα.
/// v81: `building_map_cables.cable_type` — Cat 5e, Cat 6, Cat 6A, Cat 7. Κενό
/// = Cat 5e, η προεπιλογή· τα υπάρχοντα καλώδια μένουν κενά.
/// v82: ο αριθμός της σελίδας μιας συσκευής στο Lansweeper (`AssetID`) —
/// `building_map_objects.lansweeper_asset_id` και `equipment.lansweeper_asset_id`
/// — και το μοντέλο κάθε συσκευής του χάρτη (`building_map_objects.model`).
/// Όλα κενά στα υπάρχοντα.
/// v83: οι τριμηνιαίες αναφορές εξοπλισμού του Lansweeper —
/// `lansweeper_inventory_reports` (μία γραμμή ανά εισαγωγή) και
/// `lansweeper_inventory_assets` (οι συσκευές κάθε αναφοράς, αυτούσιες).
/// Καθαρή προσθήκη πινάκων, χωρίς δεσμούς.
/// v84: `lansweeper_inventory_kept_values` — οι διαφορές με το Lansweeper όπου
/// ο χρήστης κράτησε τη δική του τιμή. Καθαρή προσθήκη πίνακα, χωρίς δεσμούς.
const int databaseSchemaVersionV1 = kDatabaseSchemaVersion;

/// Μία γραμμή για κάθε αναφορά εξοπλισμού του Lansweeper που εισήχθη.
///
/// Οι αναφορές **δεν σβήνονται ποτέ** (απόφαση Διευθυντή 08/12/2026): είναι το
/// μέτρο σύγκρισης της επόμενης και η ιστορική αλήθεια του εξοπλισμού.
///
/// - `exported_at`: πότε κατέβηκε το αρχείο (η ώρα του αρχείου στον δίσκο) —
///   το CSV δεν γράφει μόνο του πότε εξήχθη.
/// - `content_hash`: το αποτύπωμα των bytes του αρχείου. Το ίδιο αρχείο δεν
///   εισάγεται δεύτερη φορά. Το ίδιο το αρχείο **δεν** κρατιέται: όλες οι
///   στήλες του γράφονται αυτούσιες στο `lansweeper_inventory_assets`.
///
/// **Χωρίς δεσμούς ξένου κλειδιού**: παλαιότερη έκδοση της εφαρμογής που
/// ανοίγει τη βάση αγνοεί τους δύο πίνακες χωρίς να εμποδίζεται σε τίποτα.
const String kCreateLansweeperInventoryReportsTable = '''
      CREATE TABLE IF NOT EXISTS lansweeper_inventory_reports (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exported_at TEXT NOT NULL,
        imported_at TEXT NOT NULL,
        imported_by TEXT,
        file_name TEXT NOT NULL,
        asset_count INTEGER NOT NULL,
        content_hash TEXT NOT NULL UNIQUE
      )
    ''';

/// Οι συσκευές κάθε αναφοράς — **όλες οι στήλες ως κείμενο, όπως ήταν στο
/// αρχείο**, χωρίς διόρθωση ή μετατροπή. Μόνο ο αριθμός `AssetID` είναι
/// ακέραιος, γιατί είναι το κλειδί της συσκευής στο Lansweeper.
const String kCreateLansweeperInventoryAssetsTable = '''
      CREATE TABLE IF NOT EXISTS lansweeper_inventory_assets (
        report_id INTEGER NOT NULL,
        asset_id INTEGER NOT NULL,
        link TEXT,
        name TEXT,
        type TEXT,
        ip TEXT,
        mac TEXT,
        manufacturer TEXT,
        model TEXT,
        serial TEXT,
        os TEXT,
        domain TEXT,
        ip_location TEXT,
        status TEXT,
        description TEXT,
        first_seen TEXT,
        last_scan TEXT,
        PRIMARY KEY (report_id, asset_id)
      )
    ''';

/// Οι διαφορές με το Lansweeper όπου ο χρήστης είπε «κράτα τη δική μου τιμή».
///
/// Η απόφαση αφορά **το συγκεκριμένο ζευγάρι τιμών**: τη δική μας
/// (`kept_value`) και του Lansweeper (`lansweeper_value`) όπως ήταν τη στιγμή
/// της απόφασης. Αν αλλάξει οποιαδήποτε από τις δύο (π.χ. νέα IP σε επόμενη
/// αναφορά), η διαφορά ξαναζητά απόφαση. Η διαφορά **δεν κρύβεται**: φαίνεται
/// στη δική της λίστα (απόφαση Διευθυντή 08/12/2026).
///
/// - `subject_kind`: `equipment` ή `mapObject`· `field`: `assetId`, `ip`,
///   `model` — τα ονόματα των απαριθμήσεων της διασταύρωσης.
const String kCreateLansweeperInventoryKeptValuesTable = '''
      CREATE TABLE IF NOT EXISTS lansweeper_inventory_kept_values (
        subject_kind TEXT NOT NULL,
        subject_id INTEGER NOT NULL,
        field TEXT NOT NULL,
        kept_value TEXT NOT NULL,
        lansweeper_value TEXT NOT NULL,
        kept_at TEXT NOT NULL,
        kept_by TEXT,
        PRIMARY KEY (subject_kind, subject_id, field)
      )
    ''';

/// Οι πίνακες των αναφορών Lansweeper (v83).
const List<String> kLansweeperInventorySchema = [
  kCreateLansweeperInventoryReportsTable,
  kCreateLansweeperInventoryAssetsTable,
];

/// Οι αποφάσεις «κράτα τη δική μου τιμή» (v84).
const List<String> kLansweeperKeptValuesSchema = [
  kCreateLansweeperInventoryKeptValuesTable,
];

/// Η εικόνα κάθε κάτοψης ορόφου — **μία και κοινή για όλους τους σταθμούς**.
///
/// Χωριστός πίνακας και όχι στήλες του `building_map_floors`, επίτηδες: η λίστα
/// ορόφων διαβάζεται συχνά και από το δίκτυο, ενώ η εικόνα (εκατοντάδες KB)
/// χρειάζεται μόνο όταν άλλαξε. Ό,τι ζει στον ίδιο πίνακα με τη λίστα θα
/// ταξίδευε με κάθε ανάγνωσή της από ένα ξεχασμένο `SELECT *`.
///
/// Το `previous_*` κρατά την αμέσως προηγούμενη εικόνα για την «Επαναφορά
/// προηγούμενης κάτοψης». Το `image_hash` είναι το αποτύπωμα των bytes: με
/// αυτό κάθε σταθμός ξέρει αν η τοπική του μνήμη είναι ακόμη η σωστή εικόνα.
///
/// **Χωρίς δεσμό ξένου κλειδιού**, όπως οι άλλες προσθήκες: η διαγραφή ορόφου
/// σβήνει ρητά και τη γραμμή της εικόνας του.
const String kCreateBuildingMapFloorImagesTable = '''
      CREATE TABLE IF NOT EXISTS building_map_floor_images (
        floor_id INTEGER PRIMARY KEY,
        image_data BLOB NOT NULL,
        image_hash TEXT NOT NULL,
        previous_image_data BLOB,
        previous_image_hash TEXT
      )
    ''';

/// Τα στοιχεία του **νέου, σχεδιασμένου** χάρτη: κάθε τοίχος, άνοιγμα (και
/// από τα επόμενα βήματα χώρος, κείμενο, διάσταση) είναι μία γραμμή.
///
/// Τα σημεία (`points_json`) είναι σε **εκατοστά πραγματικού χώρου**, όχι σε
/// pixel εικόνας: έτσι το πατρόν αλλάζει χωρίς να μετακινηθεί τίποτα. Το
/// άνοιγμα κρατά τον τοίχο του στο `parent_id` και τα σημεία του ως αποστάσεις
/// από την αρχή του τοίχου.
///
/// **Χωρίς δεσμούς ξένου κλειδιού**, όπως οι άλλες προσθήκες: παλαιότερη
/// έκδοση της εφαρμογής αγνοεί τον πίνακα, και η διαγραφή ορόφου σβήνει ρητά
/// και τα στοιχεία του.
const String kCreateBuildingMapPlanElementsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_plan_elements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        floor_id INTEGER NOT NULL,
        kind TEXT NOT NULL,
        points_json TEXT NOT NULL,
        parent_id INTEGER,
        name TEXT,
        department_id INTEGER,
        font_size REAL,
        rotation_degrees REAL NOT NULL DEFAULT 0,
        label_dx REAL,
        label_dy REAL,
        thickness_cm REAL
      )
    ''';

const String kCreateBuildingMapPlanElementsFloorIndex = '''
      CREATE INDEX IF NOT EXISTS idx_building_map_plan_elements_floor
      ON building_map_plan_elements(floor_id)
    ''';

/// Η κατάσταση του νέου χάρτη **ανά όροφο**: αν είναι ενεργός, πότε άλλαξε
/// τελευταία, και το πατρόν με τη βαθμονόμηση και τη θέση του.
///
/// Τα bytes της εικόνας **δεν** ζουν εδώ, αλλά στο
/// `building_map_floor_patterns`· εδώ μένει το αποτύπωμά της. Η γραμμή αυτή
/// διαβάζεται σε κάθε άνοιγμα ορόφου και γράφεται σε κάθε αλλαγή στον χάρτη.
const String kCreateBuildingMapFloorStateTable = '''
      CREATE TABLE IF NOT EXISTS building_map_floor_state (
        floor_id INTEGER PRIMARY KEY,
        is_active INTEGER NOT NULL DEFAULT 0,
        changed_at TEXT,
        pattern_hash TEXT,
        pattern_cm_per_px REAL NOT NULL DEFAULT 1,
        pattern_center_x REAL NOT NULL DEFAULT 0,
        pattern_center_y REAL NOT NULL DEFAULT 0,
        pattern_rotation_degrees REAL NOT NULL DEFAULT 0,
        pattern_opacity REAL NOT NULL DEFAULT 0.5,
        pattern_hidden INTEGER NOT NULL DEFAULT 0,
        pattern_calibrated INTEGER NOT NULL DEFAULT 0
      )
    ''';

/// Η εικόνα πατρόν κάθε ορόφου (αντίγραφο της κάτοψης ή νέο αρχείο).
///
/// **Χωριστός πίνακας, επίτηδες, και όχι στήλη της κατάστασης.** Η βάση
/// φτάνει σε μια στήλη περνώντας από όσες προηγούνται, και για να αλλάξει
/// έστω έναν αριθμό ξαναδιαβάζει όλη τη γραμμή. Μετρημένο με εικόνα 5 MB:
/// στην ίδια γραμμή, η κατάσταση διάβαζε 5 MB και κάθε αλλαγή στον χάρτη 10 MB,
/// πάνω από το δίκτυο. Οι ρητές στήλες στο ερώτημα δεν το αποτρέπουν.
///
/// Και όχι ο πίνακας εικόνων κάτοψης: εκείνη τη βλέπουν οι συνάδελφοι στον
/// παλιό χάρτη, και ένα νέο αρχείο εκεί θα μετακινούσε τα κουτάκια τους.
///
/// **Χωρίς δεσμό ξένου κλειδιού**, όπως οι άλλες προσθήκες: η διαγραφή ορόφου
/// σβήνει ρητά και την εικόνα του.
const String kCreateBuildingMapFloorPatternsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_floor_patterns (
        floor_id INTEGER PRIMARY KEY,
        image_data BLOB NOT NULL
      )
    ''';

/// Τα **είδη** των αντικειμένων του νέου χάρτη (εκτυπωτής, γραφείο…), όπως τα
/// ορίζει όποιος σχεδιάζει. Η εφαρμογή δεν φέρνει κανένα έτοιμο είδος.
///
/// Το `symbol` είναι το κλειδί ενός από τα έτοιμα σύμβολα· το `name_key` είναι
/// το όνομα χωρίς τόνους και κεφαλαία, ώστε «ΕΚΤΥΠΩΤΗΣ» και «Εκτυπωτής» να μην
/// γίνουν δύο είδη.
const String kCreateBuildingMapObjectKindsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_object_kinds (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        name_key TEXT NOT NULL UNIQUE,
        symbol TEXT NOT NULL,
        has_ports INTEGER NOT NULL DEFAULT 0,
        show_info INTEGER NOT NULL DEFAULT 1,
        has_network INTEGER NOT NULL DEFAULT 1
      )
    ''';

/// Τα **αντικείμενα** του νέου χάρτη — ό,τι ζει μόνο στον χάρτη και όχι στον
/// Κατάλογο (εκτυπωτές, έπιπλα…).
///
/// Θέση (`x`, `y`, το κέντρο) και μέγεθος (`width`, `height`, μόνο για όσα
/// σχεδιάζονται ως παραλληλόγραμμο) σε **εκατοστά πραγματικού χώρου**, όπως τα
/// στοιχεία σχεδίου.
///
/// Μέσα σε καμπίνα (v74): `cabinet_id` η καμπίνα, `rack_u` η πρώτη θέση U
/// από πάνω, `rack_units` πόσα U πιάνει (κενό = 1). Για την ίδια την καμπίνα
/// το `rack_units` είναι πόσα U έχει. Ό,τι είναι μέσα δεν ζωγραφίζεται στον
/// χάρτη· τα `x`, `y` του δεν διαβάζονται. `stack_id` / `stack_unit`: σε ποιο
/// stack ανήκει ένα switch και ποια μονάδα του είναι.
///
/// **Χωρίς δεσμούς ξένου κλειδιού**, όπως οι άλλοι πίνακες του νέου χάρτη: η
/// διαγραφή ορόφου σβήνει ρητά και τα αντικείμενά του.
const String kCreateBuildingMapObjectsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_objects (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        floor_id INTEGER NOT NULL,
        kind_id INTEGER NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL,
        width REAL,
        height REAL,
        rotation_degrees REAL NOT NULL DEFAULT 0,
        name TEXT,
        ip TEXT,
        lansweeper_name TEXT,
        lansweeper_asset_id INTEGER,
        model TEXT,
        notes TEXT,
        cabinet_id INTEGER,
        rack_u INTEGER,
        rack_units INTEGER,
        stack_id INTEGER,
        stack_unit INTEGER,
        port_type TEXT,
        port_separator TEXT,
        port_groups TEXT,
        rack_from_bottom INTEGER NOT NULL DEFAULT 0
      )
    ''';

/// Οι στήλες που πρόσθεσε η v74 στα αντικείμενα — για την αναβάθμιση.
const List<String> kBuildingMapObjectsRackColumns = [
  'rack_u',
  'rack_units',
  'stack_id',
  'stack_unit',
];

const String kCreateBuildingMapObjectsCabinetIndex = '''
      CREATE INDEX IF NOT EXISTS idx_building_map_objects_cabinet
      ON building_map_objects(cabinet_id)
      WHERE cabinet_id IS NOT NULL
    ''';

/// Οι **θύρες** των αντικειμένων του χάρτη (patch panel, switch, πρίζα…):
/// μία γραμμή ανά θύρα, με αριθμό μέσα στο αντικείμενο.
///
/// Το `written_name` είναι ό,τι γράφει πραγματικά η ετικέτα. Το αυτόματο
/// όνομα («RC6.F17») **δεν αποθηκεύεται**· συντίθεται κάθε φορά, ώστε να μη
/// μένει μπαγιάτικο όταν μετονομάζεται η καμπίνα. Για τις θύρες πρίζας, τι
/// είναι συνδεδεμένο: εξοπλισμός του Καταλόγου, αντικείμενο του χάρτη, ή
/// ελεύθερο κείμενο.
const String kCreateBuildingMapPortsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_ports (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        object_id INTEGER NOT NULL,
        group_index INTEGER NOT NULL DEFAULT 0,
        number INTEGER NOT NULL,
        written_name TEXT,
        connected_equipment_id INTEGER,
        connected_object_id INTEGER,
        connected_text TEXT
      )
    ''';

/// Ο αριθμός θύρας είναι μοναδικός **μέσα στην ομάδα** (v80): η ομάδα των
/// uplink ξαναμετρά από το 1. Δεν ανήκει στο [kBuildingMapNetworkSchema],
/// γιατί η αναβάθμιση v74 τρέχει και σε βάσεις όπου ο πίνακας θυρών
/// υπάρχει ήδη χωρίς τη στήλη `group_index`· τη βάζει η v80.
const String kCreateBuildingMapPortsGroupIndex = '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_building_map_ports_object_group_number
      ON building_map_ports(object_id, group_index, number)
    ''';

/// Το ευρετήριο των v74–v79, που σβήνει η v80.
const String kBuildingMapPortsLegacyIndexName =
    'idx_building_map_ports_object_number';

/// Τα **καλώδια**: ένα καλώδιο είναι μία γραμμή εδώ και δύο άκρα στο
/// `building_map_cable_ends`.
const String kCreateBuildingMapCablesTable = '''
      CREATE TABLE IF NOT EXISTS building_map_cables (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        cable_type TEXT
      )
    ''';

/// Τα δύο άκρα κάθε καλωδίου. Η θύρα του patch panel έχει δύο πλευρές:
/// `back` (το μόνιμο καλώδιο προς την πρίζα) και `front` (προς το switch)·
/// οι υπόλοιπες θύρες μία. **Κάθε πλευρά δέχεται ένα καλώδιο** — το φυλά το
/// μοναδικό ευρετήριο, όχι μόνο η οθόνη.
const String kCreateBuildingMapCableEndsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_cable_ends (
        cable_id INTEGER NOT NULL,
        port_id INTEGER NOT NULL,
        side TEXT NOT NULL DEFAULT 'front'
      )
    ''';

const String kCreateBuildingMapCableEndsPortIndex = '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_building_map_cable_ends_port_side
      ON building_map_cable_ends(port_id, side)
    ''';

const String kCreateBuildingMapCableEndsCableIndex = '''
      CREATE INDEX IF NOT EXISTS idx_building_map_cable_ends_cable
      ON building_map_cable_ends(cable_id)
    ''';

/// Οι πίνακες και τα ευρετήρια του δικτύου του νέου χάρτη (v74).
const List<String> kBuildingMapNetworkSchema = [
  kCreateBuildingMapObjectsCabinetIndex,
  kCreateBuildingMapPortsTable,
  kCreateBuildingMapCablesTable,
  kCreateBuildingMapCableEndsTable,
  kCreateBuildingMapCableEndsPortIndex,
  kCreateBuildingMapCableEndsCableIndex,
];

const String kCreateBuildingMapObjectsFloorIndex = '''
      CREATE INDEX IF NOT EXISTS idx_building_map_objects_floor
      ON building_map_objects(floor_id)
    ''';

const String kCreateBuildingMapObjectsKindIndex = '''
      CREATE INDEX IF NOT EXISTS idx_building_map_objects_kind
      ON building_map_objects(kind_id)
    ''';

/// Οι **θέσεις** στον χάρτη υπαλλήλων, τηλεφώνων και εξοπλισμού του
/// Καταλόγου. Ο χάρτης κρατά μόνο τη θέση· όνομα, αριθμός και κωδικός
/// διαβάζονται πάντα από τον Κατάλογο.
///
/// `entity_type` = `user`, `phone` ή `equipment`. Ο υπάλληλος μπορεί να έχει
/// πολλές γραμμές (δουλεύει σε δύο γραφεία)· τηλέφωνο και εξοπλισμός **το πολύ
/// μία** — το φυλά το μοναδικό ευρετήριο, όχι μόνο η οθόνη.
const String kCreateBuildingMapPlacementsTable = '''
      CREATE TABLE IF NOT EXISTS building_map_placements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_type TEXT NOT NULL,
        entity_id INTEGER NOT NULL,
        floor_id INTEGER NOT NULL,
        x REAL NOT NULL,
        y REAL NOT NULL,
        rotation_degrees REAL NOT NULL DEFAULT 0
      )
    ''';

const String kCreateBuildingMapPlacementsFloorIndex = '''
      CREATE INDEX IF NOT EXISTS idx_building_map_placements_floor
      ON building_map_placements(floor_id)
    ''';

const String kCreateBuildingMapPlacementsSingleIndex = '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_building_map_placements_single
      ON building_map_placements(entity_type, entity_id)
      WHERE entity_type IN ('phone', 'equipment')
    ''';

/// Όλοι οι πίνακες και τα ευρετήρια των αντικειμένων του νέου χάρτη (v71).
const List<String> kBuildingMapObjectsSchema = [
  kCreateBuildingMapObjectKindsTable,
  kCreateBuildingMapObjectsTable,
  kCreateBuildingMapObjectsFloorIndex,
  kCreateBuildingMapObjectsKindIndex,
  kCreateBuildingMapPlacementsTable,
  kCreateBuildingMapPlacementsFloorIndex,
  kCreateBuildingMapPlacementsSingleIndex,
];

/// Οι χρήστες της εφαρμογής — αυτοί που κάθονται μπροστά στην οθόνη.
///
/// **Δεν έχει δεσμούς (foreign keys) προς κανέναν άλλο πίνακα, και δεν πρέπει
/// να αποκτήσει.** Παλαιότερη έκδοση της εφαρμογής που ανοίγει αυτή τη βάση
/// αγνοεί όσους πίνακες δεν γνωρίζει· ένας δεσμός όμως προς πίνακα που *ξέρει*
/// θα εμπόδιζε τις δικές της διαγραφές, και τότε η βάση θα της απαγορευόταν.
/// Ο πίνακας του Ιστορικού Εφαρμογής.
///
/// Γραμμένος σε σταθερά ώστε οι έλεγχοι να στήνουν **τον ίδιο** πίνακα με την
/// παραγωγή. Όσο ζούσε μόνο μέσα στη δημιουργία σχήματος, κάθε έλεγχος τον
/// ξανάγραφε με το χέρι — και μια νέα στήλη θα έμενε έξω από τα αντίγραφα
/// χωρίς να παραπονεθεί κανείς.
const String kCreateAuditLogTable = '''
      CREATE TABLE IF NOT EXISTS audit_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        action TEXT,
        timestamp TEXT,
        user_performing TEXT,
        details TEXT,
        entity_type TEXT,
        entity_id INTEGER,
        entity_name TEXT,
        search_text TEXT,
        old_values_json TEXT,
        new_values_json TEXT
      )
    ''';

const String kCreateOperatorsTable = '''
      CREATE TABLE IF NOT EXISTS operators (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        display_name TEXT NOT NULL,
        windows_account TEXT,
        is_admin INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        permissions_json TEXT,
        avatar_key TEXT,
        created_at TEXT NOT NULL
      )
''';

/// Ένας λογαριασμός Windows ανήκει σε έναν χρήστη — αλλά τα προφίλ χωρίς
/// λογαριασμό (αυτόνομα) είναι όσα θέλει κανείς, γι' αυτό το ευρετήριο αγνοεί
/// τις κενές τιμές.
const String kCreateOperatorsWindowsAccountIndex = '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_operators_windows_account
      ON operators(windows_account)
      WHERE windows_account IS NOT NULL
''';

/// Οι προσωπικές ρυθμίσεις κάθε χρήστη — «δικό μου, όπου κι αν κάτσω».
///
/// **Χωρίς δεσμούς (foreign keys), όπως και ο `operators`** — ίδιο σκεπτικό
/// συμβατότητας με παλαιότερες εκδόσεις. Η σχέση με τον χρήστη κρατιέται μόνο
/// μέσω του `operator_id`· ορφανές εγγραφές καθαρίζονται από την εφαρμογή,
/// όχι από τη βάση.
const String kCreateOperatorSettingsTable = '''
      CREATE TABLE IF NOT EXISTS operator_settings (
        operator_id INTEGER NOT NULL,
        key TEXT NOT NULL,
        value TEXT,
        PRIMARY KEY (operator_id, key)
      )
''';

/// Πότε είδε τελευταία φορά τη βάση ο κάθε χρήστης, **από κάθε σταθμό**.
///
/// Το SQLite δεν κρατά λίστα συνδέσεων — είναι αρχείο, όχι διακομιστής. Κανείς
/// δεν μπορεί να ρωτήσει «ποιος με έχει ανοιχτό τώρα». Αντ' αυτού κάθε ανοιχτή
/// εφαρμογή ανανεώνει τη δική της γραμμή κάθε λίγο· «συνδεδεμένος» σημαίνει
/// **σημάδι νεότερο από το όριο παλαιότητας**, ποτέ βεβαιότητα. Απότομο
/// κλείσιμο ή πτώση δικτύου αφήνει τη γραμμή να παλιώσει μόνη της.
///
/// Κλειδί ο συνδυασμός **χρήστη και σταθμού**: το ίδιο προφίλ μπορεί να
/// χρησιμοποιείται από δύο θέσεις ταυτόχρονα (κοινόχρηστο προφίλ τμήματος), και
/// μία γραμμή ανά πρόσωπο θα έσβηνε σιωπηλά τη μία θέση με την άλλη.
///
/// **Χωρίς δεσμούς (foreign keys)**, όπως οι `operators` και `operator_settings`
/// — ίδιο σκεπτικό συμβατότητας με παλαιότερες εκδόσεις.
const String kCreateOperatorPresenceTable = '''
      CREATE TABLE IF NOT EXISTS operator_presence (
        operator_id INTEGER NOT NULL,
        station TEXT NOT NULL,
        last_seen_at TEXT NOT NULL,
        instance TEXT,
        app_version TEXT,
        PRIMARY KEY (operator_id, station)
      )
''';

/// Ο πίνακας της Βάσης Γνώσης: μία «συνταγή» ανά είδος βλάβης.
///
/// Δεν είναι αρχείο των ticket — εκείνο ζει στην ίδια την κλήση. Εδώ μένει ό,τι
/// αξίζει να ξαναδιαβαστεί: το σύμπτωμα όπως το λέει ο χρήστης στο τηλέφωνο και
/// η λύση όπως γράφτηκε καθαρά. Το `symptom` είναι το κλειδί ταιριάσματος, γι'
/// αυτό κρατιέται στη γλώσσα του καλούντα και όχι στη γλώσσα του ticket.
const String kCreateKnowledgeBaseTable = '''
      CREATE TABLE IF NOT EXISTS knowledge_base (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        topic TEXT,
        symptom TEXT,
        content TEXT,
        tags TEXT,
        category_id INTEGER,
        source_call_id INTEGER,
        times_used INTEGER NOT NULL DEFAULT 0,
        last_used_at TEXT,
        created_at TEXT,
        updated_at TEXT,
        search_index TEXT,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL,
        FOREIGN KEY (source_call_id) REFERENCES calls(id) ON DELETE SET NULL
      )
    ''';

/// Προεπιλογές διαδρομών (ίδιες με SettingsService — χωρίς εξάρτηση Flutter εδώ).
const String kDefaultVncExecutablePath =
    r'C:\Program Files\TightVNC\tvnviewer.exe';
const String kDefaultAnydeskExecutablePath =
    r'C:\Program Files (x86)\AnyDesk\AnyDesk.exe';
const String kDefaultMstscExecutablePath = r'C:\Windows\System32\mstsc.exe';

/// Δημιουργία σχήματος v1 + seed `remote_tool_args`.
/// Χωρίς εξαρτήσεις Flutter — ασφαλές για `dart run tool/migrate_to_v1.dart`.
Future<void> applyDatabaseV1Schema(Database db) async {
  await db.execute('''
      CREATE TABLE calls (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT,
        time TEXT,
        caller_id INTEGER,
        equipment_id INTEGER,
        caller_text TEXT,
        phone_text TEXT,
        department_text TEXT,
        equipment_text TEXT,
        issue TEXT,
        solution TEXT,
        title TEXT,
        refined_source TEXT,
        refined_at TEXT,
        category_text TEXT,
        category_id INTEGER,
        status TEXT,
        duration INTEGER,
        is_priority INTEGER DEFAULT 0,
        search_index TEXT,
        lansweeper_state TEXT NOT NULL DEFAULT 'unsent',
        lansweeper_main_ticket_id TEXT,
        lansweeper_last_sync_at TEXT,
        is_deleted INTEGER DEFAULT 0,
        created_by_operator_id INTEGER
      )
    ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_calls_lansweeper_state ON calls(lansweeper_state)',
  );

  await db.execute('''
      CREATE TABLE IF NOT EXISTS call_external_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        call_id INTEGER NOT NULL,
        external_id TEXT NOT NULL,
        provider TEXT NOT NULL,
        created_at TEXT NOT NULL,
        metadata TEXT,
        FOREIGN KEY (call_id) REFERENCES calls(id) ON DELETE CASCADE
      )
    ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_call_external_links_call_provider ON call_external_links(call_id, provider)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_call_external_links_created_at ON call_external_links(created_at)',
  );

  await db.execute(kCreateUsersTable);

  await db.execute(kCreatePhonesTable);

  await db.execute(kCreateDepartmentPhonesTable);

  await db.execute(kCreateUserPhonesTable);

  await db.execute(kCreateEquipmentTable);

  await db.execute(kCreateUserEquipmentTable);

  await db.execute(kCreateDepartmentsTable);

  await db.execute('''
      CREATE TABLE building_map_floors (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        label TEXT NOT NULL,
        floor_group TEXT,
        image_path TEXT NOT NULL,
        rotation_degrees REAL NOT NULL DEFAULT 0
      )
    ''');

  await db.execute(kCreateBuildingMapFloorImagesTable);
  await db.execute(kCreateBuildingMapPlanElementsTable);
  await db.execute(kCreateBuildingMapPlanElementsFloorIndex);
  await db.execute(kCreateBuildingMapFloorStateTable);
  await db.execute(kCreateBuildingMapFloorPatternsTable);
  for (final statement in kBuildingMapObjectsSchema) {
    await db.execute(statement);
  }
  for (final statement in kBuildingMapNetworkSchema) {
    await db.execute(statement);
  }
  await db.execute(kCreateBuildingMapPortsGroupIndex);

  await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

  await db.execute(kCreateTasksTable);

  await db.execute(kCreateTaskNotificationsTable);
  await db.execute(kCreateTaskNotificationsRecipientIndex);

  await db.execute(kCreateKnowledgeBaseTable);

  await db.execute(kCreateAuditLogTable);
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_timestamp ON audit_log(timestamp)',
  );
  // Το φίλτρο του Ιστορικού διαλέγει είδος ή ενέργεια ΚΑΙ ταξινομεί κατά
  // χρόνο. Ένα ευρετήριο μόνο στη στήλη του φίλτρου αφήνει τη βάση να
  // ταξινομεί στο χέρι: μετρημένο σε 200.000 γραμμές, 249 ms αντί για 0,3 ms.
  // Η χρονική στήλη μέσα στο ίδιο ευρετήριο δίνει τη σειρά δωρεάν.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_action_timestamp ON audit_log(action, timestamp)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_entity_type_timestamp ON audit_log(entity_type, timestamp)',
  );
  // Μένει για το «ιστορικό αυτής της καρτέλας», που ψάχνει συγκεκριμένο
  // entity_id — εκεί το παραπάνω δεν βοηθά.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_entity_type_entity_id ON audit_log(entity_type, entity_id)',
  );

  await db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');

  await db.execute(kCreateOperatorsTable);
  await db.execute(kCreateOperatorsWindowsAccountIndex);
  await db.execute(kCreateOperatorSettingsTable);
  await db.execute(kCreateOperatorPresenceTable);

  for (final statement in [
    ...kLansweeperInventorySchema,
    ...kLansweeperKeptValuesSchema,
  ]) {
    await db.execute(statement);
  }

  await db.execute('''
      CREATE TABLE IF NOT EXISTS remote_tools (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        role TEXT NOT NULL,
        executable_path TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        suggested_values TEXT,
        icon_asset_key TEXT,
        arguments_json TEXT,
        test_target_ip TEXT,
        is_exclusive INTEGER NOT NULL DEFAULT 0,
        connect_wait_seconds INTEGER NOT NULL DEFAULT 30,
        deleted_at TEXT
      )
    ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_remote_tools_role ON remote_tools(role)',
  );

  await db.execute(kCreateRemoteToolArgsTable);
  await seedRemoteToolsAndArgsIfEmpty(db);

  await db.execute(kCreateServersTable);
  await seedServersIfEmpty(db);

  await db.execute('''
      CREATE TABLE IF NOT EXISTS user_dictionary (
        word TEXT PRIMARY KEY,
        display_word TEXT,
        language TEXT,
        letters_count INTEGER NOT NULL DEFAULT 0,
        diacritic_mark_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

  await db.execute('''
      CREATE TABLE IF NOT EXISTS full_dictionary (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word TEXT NOT NULL UNIQUE,
        normalized_word TEXT NOT NULL,
        source TEXT NOT NULL,
        language TEXT NOT NULL,
        category TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT (datetime('now')),
        letters_count INTEGER NOT NULL DEFAULT 0,
        diacritic_mark_count INTEGER NOT NULL DEFAULT 0
      )
    ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_norm ON full_dictionary(normalized_word)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_filters ON full_dictionary(language, source, category)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_letters_count ON full_dictionary(letters_count)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_full_dictionary_diacritic_mark_count ON full_dictionary(diacritic_mark_count)',
  );
}

/// Διακομιστές με στοιχεία διαχειριστή.
///
/// Ο κωδικός μένει σε **καθαρό κείμενο**, ρητή απόφαση του χρήστη στα πρότυπα
/// των εργαλείων απομακρυσμένης σύνδεσης. Όποιος ανοίγει τη βάση τον βλέπει.
const String kCreateServersTable = '''
      CREATE TABLE IF NOT EXISTS servers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        host TEXT NOT NULL,
        admin_user TEXT NOT NULL DEFAULT 'Administrator',
        admin_password TEXT NOT NULL DEFAULT '',
        is_default INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        deleted_at TEXT
      )
    ''';

/// Οι δύο γνωστοί διακομιστές, **χωρίς κωδικό** — τον ξέρει μόνο ο χρήστης.
///
/// Μπαίνουν ώστε η οθόνη να μη γεννιέται άδεια και ο χειριστής να χρειάζεται
/// μόνο να συμπληρώσει κωδικό. Τρέχει μόνο σε **κενό** πίνακα: όποιος σβήσει
/// μια γραμμή δεν την ξαναβρίσκει μπροστά του στο επόμενο άνοιγμα.
Future<void> seedServersIfEmpty(Database db) async {
  final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM servers');
  final count = rows.isNotEmpty ? (rows.first['c'] as int? ?? 0) : 0;
  if (count > 0) return;

  await db.insert('servers', {
    'name': 'Medico κύριος',
    'host': '192.168.13.82',
    'admin_user': 'Administrator',
    'admin_password': '',
    'is_default': 1,
    'sort_order': 1,
  });
  await db.insert('servers', {
    'name': 'Medico δευτερεύων',
    'host': '192.168.13.83',
    'admin_user': 'Administrator',
    'admin_password': '',
    'is_default': 0,
    'sort_order': 2,
  });
}

/// Σύνδεση `remote_tool_args` με `remote_tools` όταν υπάρχουν γραμμές.
/// Δεν γίνεται πλέον αυτόματο seed εγγραφών `remote_tools` — προστίθενται από τις ρυθμίσεις.
Future<void> seedRemoteToolsAndArgsIfEmpty(Database db) async {
  final result = await db.rawQuery('SELECT COUNT(*) AS c FROM remote_tools');
  final count = result.isNotEmpty ? (result.first['c'] as int? ?? 0) : 0;
  if (count == 0) return;

  final argsCount = await db.rawQuery(
    'SELECT COUNT(*) AS c FROM remote_tool_args',
  );
  final ac = argsCount.isNotEmpty ? (argsCount.first['c'] as int? ?? 0) : 0;
  if (ac > 0) {
    await db.rawUpdate('''
UPDATE remote_tool_args
SET remote_tool_id = (
  SELECT id FROM remote_tools WHERE role = remote_tool_args.tool_name LIMIT 1
)
WHERE remote_tool_id IS NULL AND tool_name IS NOT NULL
''');
  }
}

/// Κλειδιά `app_settings` (ίδια με SettingsService).
const String kAppSettingKeyVncPaths = 'vnc_paths';
const String kAppSettingKeyAnydeskPath = 'anydesk_path';
const String kAppSettingKeyRemoteSurfaceApps = 'remote_surface_apps';

/// Αναβάθμιση σε v11: πίνακας `remote_tools`, στήλη `remote_tool_args.remote_tool_id`, μεταφορά διαδρομών.
Future<void> migrateDatabaseToV11(Database db) async {
  await db.execute('''
CREATE TABLE IF NOT EXISTS remote_tools (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  executable_path TEXT NOT NULL,
  launch_mode TEXT NOT NULL,
  config_template TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1,
  detection_kind TEXT,
  vnc_host_prefix TEXT,
  suggested_values TEXT,
  icon_asset_key TEXT,
  default_username TEXT
)
''');

  final argInfo = await db.rawQuery('PRAGMA table_info(remote_tool_args)');
  final argNames = argInfo.map((r) => r['name'] as String).toSet();
  if (!argNames.contains('remote_tool_id')) {
    await db.execute(
      'ALTER TABLE remote_tool_args ADD COLUMN remote_tool_id INTEGER',
    );
  }

  await seedRemoteToolsAndArgsIfEmpty(db);

  Future<String?> appSetting(String key) async {
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final v = rows.first['value'];
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  final vncJson = await appSetting(kAppSettingKeyVncPaths);
  if (vncJson != null) {
    try {
      final decoded = jsonDecode(vncJson);
      if (decoded is List && decoded.isNotEmpty) {
        final first = decoded.first?.toString().trim();
        if (first != null && first.isNotEmpty) {
          await db.update(
            'remote_tools',
            {'executable_path': first},
            where: 'slug = ?',
            whereArgs: ['vnc'],
          );
        }
      }
    } catch (_) {}
  }

  final anydeskPath = await appSetting(kAppSettingKeyAnydeskPath);
  if (anydeskPath != null && anydeskPath.isNotEmpty) {
    await db.update(
      'remote_tools',
      {'executable_path': anydeskPath},
      where: 'slug = ?',
      whereArgs: ['anydesk'],
    );
  }

  final csvRaw = await appSetting(kAppSettingKeyRemoteSurfaceApps);
  if (csvRaw != null && csvRaw.isNotEmpty) {
    final parts = csvRaw
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isNotEmpty) {
      await db.update('remote_tools', {'is_active': 0});
      final tools = await db.query('remote_tools', columns: ['id', 'name']);
      for (final row in tools) {
        final name = (row['name'] as String?)?.trim().toLowerCase() ?? '';
        if (name.isEmpty) continue;
        if (parts.contains(name)) {
          await db.update(
            'remote_tools',
            {'is_active': 1},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
        }
      }
      final stillActive = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM remote_tools WHERE is_active = 1',
      );
      final n = stillActive.isNotEmpty
          ? (stillActive.first['c'] as int? ?? 0)
          : 0;
      if (n == 0) {
        await db.update('remote_tools', {'is_active': 1});
      }
    }
  }
}

/// Αναβάθμιση σε v12: στήλες `arguments_json`, `test_target_ip` + backfill από `remote_tool_args`.
Future<void> migrateDatabaseToV12(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('arguments_json')) {
    await db.execute('ALTER TABLE remote_tools ADD COLUMN arguments_json TEXT');
  }
  if (!names.contains('test_target_ip')) {
    await db.execute('ALTER TABLE remote_tools ADD COLUMN test_target_ip TEXT');
  }

  final tools = await db.query('remote_tools');
  for (final row in tools) {
    final id = row['id'] as int;
    final existing = row['arguments_json'] as String?;
    if (existing != null && existing.trim().isNotEmpty) continue;

    final args = await db.query(
      'remote_tool_args',
      where: 'remote_tool_id = ?',
      whereArgs: [id],
      orderBy: 'id ASC',
    );
    if (args.isEmpty) continue;
    final list = <Map<String, dynamic>>[];
    for (final a in args) {
      list.add({
        'value': a['arg_flag']?.toString() ?? '',
        'description': a['description']?.toString() ?? '',
        'is_active': ((a['is_active'] as int?) ?? 0) == 1,
      });
    }
    await db.update(
      'remote_tools',
      {'arguments_json': jsonEncode(list)},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

/// Αναβάθμιση σε v13: στήλη `password` (ανά εργαλείο, NULL για υπάρχοντα rows).
Future<void> migrateDatabaseToV13(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('password')) {
    await db.execute('ALTER TABLE remote_tools ADD COLUMN password TEXT');
  }
}

/// Αναβάθμιση σε v14: αφαίρεση `use_global_password` (αν υπάρχει).
Future<void> migrateDatabaseToV14(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('use_global_password')) return;
  try {
    await db.execute(
      'ALTER TABLE remote_tools DROP COLUMN use_global_password',
    );
  } catch (_) {
    // Παλιό SQLite χωρίς DROP COLUMN: η στήλη παραμένει αχρησιμοποίητη.
  }
}

/// Αναβάθμιση σε v15: `remote_tools.deleted_at` + μετατροπή `equipment.default_remote_tool` σε id.
Future<void> migrateDatabaseToV15(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  final rtNames = info.map((r) => r['name'] as String).toSet();
  if (!rtNames.contains('deleted_at')) {
    await db.execute('ALTER TABLE remote_tools ADD COLUMN deleted_at TEXT');
  }

  final tools = await db.query('remote_tools', columns: ['id', 'name', 'slug']);
  final toolById = {for (final r in tools) r['id'] as int: r};
  final equipmentRows = await db.query(
    'equipment',
    columns: ['id', 'default_remote_tool'],
  );

  int? resolveDefaultToId(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final asInt = int.tryParse(t);
    if (asInt != null) {
      return toolById.containsKey(asInt) ? asInt : null;
    }
    final lower = t.toLowerCase();
    for (final r in tools) {
      final id = r['id'] as int;
      final name = (r['name'] as String?)?.trim().toLowerCase() ?? '';
      final slug = (r['slug'] as String?)?.trim().toLowerCase() ?? '';
      if (name == lower || slug == lower) return id;
    }
    for (final r in tools) {
      final name = (r['name'] as String?)?.toLowerCase() ?? '';
      if (name.contains(lower) && lower.length >= 3) {
        final id = r['id'] as int;
        if (lower.contains('anydesk') && name.contains('anydesk')) return id;
        if (lower.contains('vnc') && name.contains('vnc')) return id;
        if ((lower.contains('rdp') || lower.contains('remote desktop')) &&
            (name.contains('rdp') || name.contains('remote'))) {
          return id;
        }
      }
    }
    return null;
  }

  for (final row in equipmentRows) {
    final idEq = row['id'] as int?;
    final raw = row['default_remote_tool'] as String?;
    if (idEq == null) continue;
    if (raw == null || raw.trim().isEmpty) continue;
    final newId = resolveDefaultToId(raw);
    await db.update(
      'equipment',
      {'default_remote_tool': newId != null ? '$newId' : null},
      where: 'id = ?',
      whereArgs: [idEq],
    );
  }
}

/// v16: `slug` + `detection_kind` → `role`· αναδημιουργία `remote_tools` με διατήρηση ids.
Future<void> migrateDatabaseToV16(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (names.contains('role') && !names.contains('slug')) {
    return;
  }
  if (!names.contains('slug')) {
    return;
  }

  final oldRows = await db.query('remote_tools');

  String mapRole(String? slug, String? detectionKind) {
    final s = slug?.trim().toLowerCase() ?? '';
    if (s == 'vnc' || s == 'rdp' || s == 'anydesk') {
      return s;
    }
    final dk = detectionKind?.trim().toLowerCase() ?? '';
    if (dk == 'anydesk_like') {
      return 'anydesk';
    }
    if (dk == 'vnc_host') {
      return 'vnc';
    }
    if (dk == 'rdp_host') {
      return 'rdp';
    }
    return 'generic';
  }

  await db.execute('PRAGMA foreign_keys = OFF');
  await db.execute('DROP TABLE IF EXISTS remote_tools');
  await db.execute('''
CREATE TABLE remote_tools (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  role TEXT NOT NULL,
  executable_path TEXT NOT NULL,
  launch_mode TEXT NOT NULL,
  config_template TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1,
  vnc_host_prefix TEXT,
  suggested_values TEXT,
  icon_asset_key TEXT,
  default_username TEXT,
  password TEXT,
  arguments_json TEXT,
  test_target_ip TEXT,
  is_exclusive INTEGER NOT NULL DEFAULT 0,
  deleted_at TEXT
)
''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_remote_tools_role ON remote_tools(role)',
  );

  for (final row in oldRows) {
    final idRaw = row['id'];
    final id = idRaw is int ? idRaw : (idRaw as num).toInt();
    final role = mapRole(
      row['slug'] as String?,
      row['detection_kind'] as String?,
    );
    await db.insert('remote_tools', {
      'id': id,
      'name': row['name'] ?? '',
      'role': role,
      'executable_path': row['executable_path'] ?? '',
      'launch_mode': (row['launch_mode'] as String?)?.trim().isNotEmpty == true
          ? row['launch_mode']
          : 'direct_exec',
      'config_template': row['config_template'],
      'sort_order': row['sort_order'] ?? 0,
      'is_active': row['is_active'] ?? 1,
      'vnc_host_prefix': row['vnc_host_prefix'],
      'suggested_values': row['suggested_values'],
      'icon_asset_key': row['icon_asset_key'],
      'default_username': row['default_username'],
      'password': row['password'],
      'arguments_json': row['arguments_json'],
      'test_target_ip': row['test_target_ip'],
      'is_exclusive': row['is_exclusive'] ?? 0,
      'deleted_at': row['deleted_at'],
    });
  }

  await db.execute('PRAGMA foreign_keys = ON');
  await seedRemoteToolsAndArgsIfEmpty(db);
}

/// v17: `remote_tools.is_exclusive` (0/1) για καταστολή μη αποκλειστικών εργαλείων.
Future<void> migrateDatabaseToV17(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('is_exclusive')) {
    await db.execute(
      'ALTER TABLE remote_tools ADD COLUMN is_exclusive INTEGER NOT NULL DEFAULT 0',
    );
  }
}

/// v18: στήλες οντότητας + JSON στο `audit_log` και ευρετήρια απόδοσης.
Future<void> migrateDatabaseToV18(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(audit_log)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('entity_type')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN entity_type TEXT');
  }
  if (!names.contains('entity_id')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN entity_id INTEGER');
  }
  if (!names.contains('entity_name')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN entity_name TEXT');
  }
  if (!names.contains('old_values_json')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN old_values_json TEXT');
  }
  if (!names.contains('new_values_json')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN new_values_json TEXT');
  }
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_timestamp ON audit_log(timestamp)',
  );
  // Το φίλτρο του Ιστορικού διαλέγει είδος ή ενέργεια ΚΑΙ ταξινομεί κατά
  // χρόνο. Ένα ευρετήριο μόνο στη στήλη του φίλτρου αφήνει τη βάση να
  // ταξινομεί στο χέρι: μετρημένο σε 200.000 γραμμές, 249 ms αντί για 0,3 ms.
  // Η χρονική στήλη μέσα στο ίδιο ευρετήριο δίνει τη σειρά δωρεάν.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_action_timestamp ON audit_log(action, timestamp)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_entity_type_timestamp ON audit_log(entity_type, timestamp)',
  );
  // Μένει για το «ιστορικό αυτής της καρτέλας», που ψάχνει συγκεκριμένο
  // entity_id — εκεί το παραπάνω δεν βοηθά.
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_audit_log_entity_type_entity_id ON audit_log(entity_type, entity_id)',
  );
}

/// v19: αφαίρεση legacy στηλών από `remote_tools` (μετά migration σε arguments_json).
Future<void> migrateDatabaseToV19(Database db) async {
  try {
    Future<void> dropColumnIfExists(String column) async {
      final info = await db.rawQuery('PRAGMA table_info(remote_tools)');
      final names = info.map((r) => r['name'] as String).toSet();
      if (!names.contains(column)) return;
      await db.execute('ALTER TABLE remote_tools DROP COLUMN $column');
    }

    await dropColumnIfExists('vnc_host_prefix');
    await dropColumnIfExists('default_username');
    await dropColumnIfExists('password');
    await dropColumnIfExists('config_template');
  } catch (_) {
    // Παλαιότερο SQLite χωρίς DROP COLUMN: οι στήλες μπορεί να παραμείνουν· το [RemoteTool.fromMap] τις αγνοεί.
  }
}

/// v20: φύλλα κάτοψης για χάρτη κτιρίου (`departments.map_floor` → `building_map_floors.id`).
Future<void> migrateDatabaseToV20(Database db) async {
  await db.execute('''
CREATE TABLE IF NOT EXISTS building_map_floors (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  label TEXT NOT NULL,
  floor_group TEXT,
  image_path TEXT NOT NULL,
  rotation_degrees REAL NOT NULL DEFAULT 0
)
''');
  await ensureDepartmentsMapRotationColumn(db);
}

Future<void> ensureDepartmentsMapRotationColumn(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('map_rotation')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_rotation REAL DEFAULT 0.0',
    );
  }
}

/// Προσθέτει (idempotent) τη στήλη `departments.map_hidden` (0/1) για απόκρυψη
/// τμήματος από τον χάρτη χωρίς απώλεια γεωμετρίας. Εκτελείται σε κάθε άνοιγμα
/// βάσης — δεν απαιτεί αλλαγή [_kDatabaseSchemaVersion].
Future<void> ensureDepartmentsMapHiddenColumn(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('map_hidden')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_hidden INTEGER NOT NULL DEFAULT 0',
    );
  }
}

/// v21: ομαδοποίηση τμημάτων στο HUD επιλογής (`group_name`, `floor_id` → `building_map_floors`).
Future<void> migrateDatabaseToV21(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('group_name')) {
    await db.execute('ALTER TABLE departments ADD COLUMN group_name TEXT');
  }
  if (!names.contains('floor_id')) {
    await db.execute('ALTER TABLE departments ADD COLUMN floor_id INTEGER');
  }
}

/// v22: offsets ετικέτας/anchor και προσαρμοσμένο όνομα ετικέτας στον χάρτη.
Future<void> migrateDatabaseToV22(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('map_label_offset_x')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_label_offset_x REAL',
    );
  }
  if (!names.contains('map_label_offset_y')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_label_offset_y REAL',
    );
  }
  if (!names.contains('map_anchor_offset_x')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_anchor_offset_x REAL',
    );
  }
  if (!names.contains('map_anchor_offset_y')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_anchor_offset_y REAL',
    );
  }
  if (!names.contains('map_custom_name')) {
    await db.execute('ALTER TABLE departments ADD COLUMN map_custom_name TEXT');
  }
}

/// v23: πηγή δημιουργίας εκκρεμότητας (`manual_fab`, `call_linked`, `quick_add`, `legacy`).
Future<void> migrateDatabaseToV23(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(tasks)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('origin')) {
    await db.execute('ALTER TABLE tasks ADD COLUMN origin TEXT');
  }
  await db.rawUpdate(
    "UPDATE tasks SET origin = 'legacy' WHERE origin IS NULL OR TRIM(origin) = ''",
  );
}

/// v24: `audit_log.search_text` για αναζήτηση σε subject/changes/details (χωρίς action).
Future<void> migrateDatabaseToV24(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(audit_log)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('search_text')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN search_text TEXT');
  }

  final rows = await db.query(
    'audit_log',
    columns: [
      'id',
      'details',
      'entity_type',
      'entity_name',
      'old_values_json',
      'new_values_json',
      'search_text',
    ],
  );
  if (rows.isEmpty) return;

  final batch = db.batch();
  for (final row in rows) {
    final idRaw = row['id'];
    if (idRaw == null) continue;
    final id = idRaw is int ? idRaw : (idRaw as num).toInt();
    final existing = (row['search_text'] as String?)?.trim() ?? '';
    if (existing.isNotEmpty) continue;
    final next = _buildAuditSearchTextForMigration(
      details: row['details'] as String?,
      entityType: row['entity_type'] as String?,
      entityName: row['entity_name'] as String?,
      oldValuesJson: row['old_values_json'] as String?,
      newValuesJson: row['new_values_json'] as String?,
    );
    batch.update(
      'audit_log',
      {'search_text': next},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
  await batch.commit(noResult: true);
}

String _buildAuditSearchTextForMigration({
  String? details,
  String? entityType,
  String? entityName,
  String? oldValuesJson,
  String? newValuesJson,
}) {
  final parts = <String>[];
  final normalizedEntityType = (entityType ?? '').trim();
  void add(String? raw) {
    final t = raw?.trim() ?? '';
    if (t.isNotEmpty) parts.add(t);
  }

  add(entityName);
  add(_entityTypeGreekForMigration(entityType));
  add(details);

  final oldMap =
      _decodeMapForMigration(oldValuesJson) ?? const <String, dynamic>{};
  final newMap =
      _decodeMapForMigration(newValuesJson) ?? const <String, dynamic>{};
  final keys = oldMap.keys.toSet().union(newMap.keys.toSet()).toList()..sort();
  for (final key in keys) {
    final oldValue = oldMap[key];
    final newValue = newMap[key];
    if (_valuesEqualForMigration(oldValue, newValue)) continue;
    final label = _fieldLabelForMigration(normalizedEntityType, key);
    if (label.isNotEmpty) add(label);
    final oldText = _stringifyValueForMigration(key, oldValue);
    final newText = _stringifyValueForMigration(key, newValue);
    if (oldText.isNotEmpty) add(oldText);
    if (newText.isNotEmpty) add(newText);
    add(
      _subactionSearchTextForMigration(
        entityType: normalizedEntityType,
        field: key,
        label: label,
        oldValue: oldValue,
        oldText: oldText,
        newValue: newValue,
        newText: newText,
      ),
    );
  }

  return SearchTextNormalizer.normalizeForSearch(parts.join(' '));
}

/// v25: αναδόμηση `search_text` για όλες τις γραμμές ώστε να περιλαμβάνουν υποενέργειες.
Future<void> migrateDatabaseToV25(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(audit_log)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('search_text')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN search_text TEXT');
  }

  final rows = await db.query(
    'audit_log',
    columns: [
      'id',
      'details',
      'entity_type',
      'entity_name',
      'old_values_json',
      'new_values_json',
      'search_text',
    ],
  );
  if (rows.isEmpty) return;

  final batch = db.batch();
  for (final row in rows) {
    final idRaw = row['id'];
    if (idRaw == null) continue;
    final id = idRaw is int ? idRaw : (idRaw as num).toInt();
    final next = _buildAuditSearchTextForMigration(
      details: row['details'] as String?,
      entityType: row['entity_type'] as String?,
      entityName: row['entity_name'] as String?,
      oldValuesJson: row['old_values_json'] as String?,
      newValuesJson: row['new_values_json'] as String?,
    );
    final current = SearchTextNormalizer.normalizeForSearch(
      (row['search_text'] as String?) ?? '',
    );
    if (current == next) continue;
    batch.update(
      'audit_log',
      {'search_text': next},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
  await batch.commit(noResult: true);
}

/// v26: πλήρης αναδόμηση `search_text` ώστε να ταιριάζει με UI διατυπώσεις.
Future<void> migrateDatabaseToV26(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(audit_log)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('search_text')) {
    await db.execute('ALTER TABLE audit_log ADD COLUMN search_text TEXT');
  }

  final rows = await db.query(
    'audit_log',
    columns: [
      'id',
      'details',
      'entity_type',
      'entity_name',
      'old_values_json',
      'new_values_json',
      'search_text',
    ],
  );
  if (rows.isEmpty) return;

  final batch = db.batch();
  for (final row in rows) {
    final idRaw = row['id'];
    if (idRaw == null) continue;
    final id = idRaw is int ? idRaw : (idRaw as num).toInt();
    final next = _buildAuditSearchTextForMigration(
      details: row['details'] as String?,
      entityType: row['entity_type'] as String?,
      entityName: row['entity_name'] as String?,
      oldValuesJson: row['old_values_json'] as String?,
      newValuesJson: row['new_values_json'] as String?,
    );
    final current = SearchTextNormalizer.normalizeForSearch(
      (row['search_text'] as String?) ?? '',
    );
    if (current == next) continue;
    batch.update(
      'audit_log',
      {'search_text': next},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
  await batch.commit(noResult: true);
}

/// v27: lansweeper sync columns σε `calls` και ιστορικός πίνακας `call_external_links`.
Future<void> migrateDatabaseToV27(Database db) async {
  final callInfo = await db.rawQuery('PRAGMA table_info(calls)');
  final callColumns = callInfo.map((r) => r['name'] as String).toSet();
  if (!callColumns.contains('lansweeper_state')) {
    await db.execute(
      "ALTER TABLE calls ADD COLUMN lansweeper_state TEXT NOT NULL DEFAULT 'unsent'",
    );
  }
  if (!callColumns.contains('lansweeper_main_ticket_id')) {
    await db.execute(
      'ALTER TABLE calls ADD COLUMN lansweeper_main_ticket_id TEXT',
    );
  }
  if (!callColumns.contains('lansweeper_last_sync_at')) {
    await db.execute(
      'ALTER TABLE calls ADD COLUMN lansweeper_last_sync_at TEXT',
    );
  }
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_calls_lansweeper_state ON calls(lansweeper_state)',
  );

  await db.execute('''
    CREATE TABLE IF NOT EXISTS call_external_links (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      call_id INTEGER NOT NULL,
      external_id TEXT NOT NULL,
      provider TEXT NOT NULL,
      created_at TEXT NOT NULL,
      metadata TEXT
    )
  ''');
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_call_external_links_call_provider ON call_external_links(call_id, provider)',
  );
  await db.execute(
    'CREATE INDEX IF NOT EXISTS idx_call_external_links_created_at ON call_external_links(created_at)',
  );
}

/// v30: κλίμακα μεγέθους ετικέτας χάρτη ανά τμήμα (`NULL` = προεπιλογή 1.0).
Future<void> migrateDatabaseToV30(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('map_label_font_scale')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_label_font_scale REAL',
    );
  }
}

/// v31: διαστάσεις πλαισίου ετικέτας χάρτη (`NULL` = προεπιλογές 150×50 px).
Future<void> migrateDatabaseToV31(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(departments)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('map_label_width')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_label_width REAL DEFAULT 150.0',
    );
  }
  if (!names.contains('map_label_height')) {
    await db.execute(
      'ALTER TABLE departments ADD COLUMN map_label_height REAL DEFAULT 50.0',
    );
  }
}

/// v29: `user_dictionary.display_word` + backfill από `word`.
Future<void> migrateDatabaseToV29(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(user_dictionary)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('display_word')) {
    await db.execute(
      'ALTER TABLE user_dictionary ADD COLUMN display_word TEXT',
    );
  }
  await db.execute('''
    UPDATE user_dictionary
    SET display_word = word
    WHERE display_word IS NULL OR TRIM(display_word) = ''
  ''');
}

/// v28: soft delete για εγγραφές `phones`.
Future<void> migrateDatabaseToV28(Database db) async {
  final info = await db.rawQuery('PRAGMA table_info(phones)');
  final names = info.map((r) => r['name'] as String).toSet();
  if (!names.contains('is_deleted')) {
    await db.execute(
      'ALTER TABLE phones ADD COLUMN is_deleted INTEGER NOT NULL DEFAULT 0',
    );
  }
}

Map<String, dynamic>? _decodeMapForMigration(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final d = jsonDecode(raw);
    if (d is Map<String, dynamic>) return d;
    if (d is Map) return Map<String, dynamic>.from(d);
  } catch (_) {}
  return null;
}

String _entityTypeGreekForMigration(String? type) {
  switch ((type ?? '').trim()) {
    case 'user':
      return 'χρηστης';
    case 'department':
      return 'τμημα';
    case 'equipment':
      return 'εξοπλισμος';
    case 'category':
      return 'κατηγορια';
    case 'task':
      return 'εκκρεμοτητα';
    case 'call':
      return 'κληση';
    case 'bulk_users':
      return 'μαζικη ενημερωση χρηστων';
    case 'bulk_departments':
      return 'μαζικη ενημερωση τμηματων';
    case 'bulk_equipment':
      return 'μαζικη ενημερωση εξοπλισμου';
    case 'import_data':
      return 'εισαγωγη δεδομενων';
    case 'maintenance':
      return 'συντηρηση βασης';
    case 'backup':
      return 'αντιγραφο ασφαλειας';
    case 'phone':
      return 'τηλεφωνο';
    default:
      return '';
  }
}

String _fieldLabelForMigration(String entityType, String field) {
  const labels = <String, String>{
    'name': 'ονομα',
    'email': 'email',
    'phone': 'τηλεφωνο',
    'status': 'κατασταση',
    'priority': 'προτεραιοτητα',
    'due_date': 'προθεσμια',
    'title': 'τιτλος',
    'description': 'περιγραφη',
    'solution_notes': 'λυση',
    'department_id': 'τμημα',
    'department_text': 'τμημα',
    'equipment_id': 'εξοπλισμος',
    'equipment_text': 'εξοπλισμος',
    'caller_id': 'χρηστης',
    'caller_text': 'χρηστης',
    'phone_text': 'τηλεφωνο',
    'category_text': 'κατηγορια',
    'category_id': 'κατηγορια',
    'issue': 'θεμα',
    // Η στήλη issue_refined καταργήθηκε (v43), αλλά παλιές εγγραφές του
    // Ιστορικού την αναφέρουν — η ετικέτα μένει για να αποδίδονται σωστά.
    'issue_refined': 'αναλυτικη περιγραφη',
    'solution': 'λυση',
    'topic': 'τιτλοσ αρθρου',
    'symptom': 'συμπτωμα',
    'content': 'λυση αρθρου',
    'tags': 'λεξεισ-κλειδια',
    'type': 'τυπος',
    'remote_params': 'παραμετροι απομακρυσμενης',
    'linked_users': 'συνδεδεμενοι χρηστες',
    'linked_equipment': 'συνδεδεμενος εξοπλισμος',
    'linked_phone_numbers': 'τηλεφωνα',
    'linked_user_id': 'χρηστης',
    'color': 'χρωμα',
    'building': 'κτηριο',
    'map_floor': 'οροφος',
    'floor_id': 'οροφος',
    'notes': 'σημειωσεις',
    'map_x': 'θεσης χ',
    'map_y': 'θεσης υ',
    'map_width': 'πλατους',
    'map_height': 'υψους',
    'map_rotation': 'περιστροφης',
    'map_label_offset_x': 'μετατοπισης ετικετας χ',
    'map_label_offset_y': 'μετατοπισης ετικετας υ',
    'map_anchor_offset_x': 'μετατοπισης αγκυρας χ',
    'map_anchor_offset_y': 'μετατοπισης αγκυρας υ',
    'map_custom_name': 'προσαρμοσμενου ονοματος',
    'map_hidden': 'ορατοτητας',
    'kind': 'ειδους',
  };
  final label = labels[field];
  if (label != null) return label;
  if (entityType.trim().isEmpty) return 'πεδιου $field';
  return 'πεδιου $field';
}

String _stringifyValueForMigration(String field, dynamic value) {
  if (value == null) return '';
  if (field == 'status') {
    final raw = value.toString().trim().toLowerCase();
    const map = <String, String>{
      'pending': 'εκκρεμης',
      'completed': 'ολοκληρωμενη',
      'closed': 'κλειστη',
      'open': 'ανοιχτη',
      'in_progress': 'σε εξελιξη',
    };
    return map[raw] ?? raw;
  }
  if (field == 'priority') {
    final raw = value.toString().trim().toLowerCase();
    const map = <String, String>{
      'low': 'χαμηλη',
      'normal': 'κανονικη',
      'medium': 'μεσαια',
      'high': 'υψηλη',
      'urgent': 'επειγουσα',
    };
    return map[raw] ?? raw;
  }
  if (field == 'color') {
    return _friendlyColorForMigration(value.toString());
  }
  if (field == 'map_floor') {
    return _formatFloorValueForMigration(value) ?? 'χωρις οροφο';
  }
  if (value is List) {
    return '${value.length} στοιχεια';
  }
  if (value is Map) {
    return 'δομημενα δεδομενα';
  }
  return '$value'.trim();
}

String _subactionSearchTextForMigration({
  required String entityType,
  required String field,
  required String label,
  required dynamic oldValue,
  required String oldText,
  required dynamic newValue,
  required String newText,
}) {
  if (entityType == 'department' && field == 'map_floor') {
    final oldFloor = _formatFloorValueForMigration(oldValue);
    final newFloor = _formatFloorValueForMigration(newValue);
    if ((oldFloor == null || oldFloor == 'χωρις οροφο') &&
        newFloor != null &&
        newFloor != 'χωρις οροφο') {
      return 'προσθηκη στον οροφο $newFloor';
    }
    if (oldFloor != null &&
        oldFloor != 'χωρις οροφο' &&
        (newFloor == null || newFloor == 'χωρις οροφο')) {
      return 'αφαιρεση απο οροφο $oldFloor';
    }
    if (oldFloor != null && newFloor != null) {
      return 'αλλαγη οροφου απο $oldFloor σε $newFloor';
    }
  }

  if (entityType == 'phone' && field == 'linked_user_id') {
    final oldUser = _hasMeaningfulValueForMigration(oldValue)
        ? '#$oldValue'
        : null;
    final newUser = _hasMeaningfulValueForMigration(newValue)
        ? '#$newValue'
        : null;
    if (oldUser == null && newUser != null) return 'συνδεση σε χρηστη $newUser';
    if (oldUser != null && newUser == null) {
      return 'αποσυνδεση απο χρηστη $oldUser';
    }
    if (oldUser != null && newUser != null) {
      return 'μεταφορα απο χρηστη $oldUser σε $newUser';
    }
  }
  if (entityType == 'phone' && field == 'department_id') {
    final oldDepartment = _hasMeaningfulValueForMigration(oldValue)
        ? '#$oldValue'
        : null;
    final newDepartment = _hasMeaningfulValueForMigration(newValue)
        ? '#$newValue'
        : null;
    if (oldDepartment == null && newDepartment != null) {
      return 'συνδεση σε τμημα $newDepartment';
    }
    if (oldDepartment != null && newDepartment == null) {
      return 'αποσυνδεση απο τμημα $oldDepartment';
    }
    if (oldDepartment != null && newDepartment != null) {
      return 'μεταφορα απο τμημα $oldDepartment σε $newDepartment';
    }
  }

  final hasOld = _hasMeaningfulValueForMigration(oldValue);
  final hasNew = _hasMeaningfulValueForMigration(newValue);
  if (!hasOld && hasNew) {
    return 'προσθηκη $label $newText';
  }
  if (hasOld && !hasNew) {
    return 'αφαιρεση $label $oldText';
  }
  if (hasOld && hasNew) {
    return 'αλλαγη $label απο $oldText σε $newText';
  }
  return '';
}

bool _hasMeaningfulValueForMigration(dynamic value) {
  if (value == null) return false;
  if (value is String) return value.trim().isNotEmpty;
  if (value is List) return value.isNotEmpty;
  if (value is Map) return value.isNotEmpty;
  return '$value'.trim().isNotEmpty;
}

bool _valuesEqualForMigration(dynamic a, dynamic b) {
  if (a == null && b == null) return true;
  if (a is List || a is Map || b is List || b is Map) {
    try {
      return jsonEncode(a) == jsonEncode(b);
    } catch (_) {
      return '$a' == '$b';
    }
  }
  return '${a ?? ''}' == '${b ?? ''}';
}

String _friendlyColorForMigration(String raw) {
  final normalized = raw.trim().toUpperCase();
  const known = <String, String>{
    '#1976D2': 'μπλε',
    '#EF5350': 'κοκκινο',
    '#4CAF50': 'πρασινο',
    '#FFC107': 'κιτρινο',
    '#9C27B0': 'μωβ',
  };
  return known[normalized] ?? raw.trim();
}

String? _formatFloorValueForMigration(dynamic value) {
  if (value == null) return 'χωρις οροφο';
  final text = value.toString().trim();
  if (text.isEmpty) return 'χωρις οροφο';
  return text;
}
