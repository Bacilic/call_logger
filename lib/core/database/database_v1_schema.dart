import 'package:sqflite_common/sqlite_api.dart';

import 'database_foreign_keys.dart';
import 'database_schema_version.dart';

/// Η έκδοση σχήματος που χτίζει το [applyDatabaseV1Schema].
///
/// Η αρίθμηση ξεκίνησε από την αρχή με την εφαρμογή 1.0: το ιστορικό των
/// παλιών εκδόσεων (2…85) το κρατά το git. Κάθε νέα αλλαγή σχήματος σημειώνεται
/// εδώ, με μία γραμμή, από τη v2 και μετά.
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

/// Ο αριθμός θύρας είναι μοναδικός **μέσα στην ομάδα**: η ομάδα των
/// uplink ξαναμετρά από το 1.
const String kCreateBuildingMapPortsGroupIndex = '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_building_map_ports_object_group_number
      ON building_map_ports(object_id, group_index, number)
    ''';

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
        created_at TEXT,
        updated_at TEXT,
        search_index TEXT,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL,
        FOREIGN KEY (source_call_id) REFERENCES calls(id) ON DELETE SET NULL
      )
    ''';

/// Δημιουργία σχήματος v1 + seed `remote_tool_args`.
/// Χωρίς εξαρτήσεις Flutter — ασφαλές και για εργαλεία γραμμής εντολών
/// (`dart run tool/convert_to_v1.dart`).
Future<void> applyDatabaseV1Schema(Database db) async {
  // Πρώτη εγγραφή: το σήμα της γενιάς (βλ. [kDatabaseApplicationId]).
  await db.execute('PRAGMA application_id = $kDatabaseApplicationId');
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
