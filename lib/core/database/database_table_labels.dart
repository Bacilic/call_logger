import '../utils/search_text_normalizer.dart';

/// Ελληνική απόδοση ονόματος πίνακα για ό,τι διαβάζει ο χρήστης.
///
/// Τα ονόματα των πινάκων μένουν αγγλικά μέσα στη βάση· εδώ μεταφράζονται μόνο
/// για εμφάνιση. Κάθε κείμενο του Ελέγχου Ακεραιότητας που αναφέρει πίνακα
/// περνά από εδώ, ώστε το ίδιο πράγμα να λέγεται παντού με το ίδιο όνομα.
///
/// Άγνωστος πίνακας επιστρέφεται ως έχει — προτιμότερο από το να εξαφανιστεί.
String databaseTableLabelEl(String? tableName) {
  final name = tableName?.trim() ?? '';
  if (name.isEmpty) return '—';
  return switch (name) {
    'calls' => 'Κλήσεις',
    'tasks' => 'Εκκρεμότητες',
    // «Υπάλληλοι» και όχι «Χρήστες»: ο πίνακας κρατά το προσωπικό του
    // νοσοκομείου. Οι «Χρήστες» είναι πλέον όσοι χειρίζονται την εφαρμογή
    // (`operators`) — δύο έννοιες δεν μοιράζονται την ίδια λέξη.
    'users' => 'Υπάλληλοι',
    'operators' => 'Χρήστες',
    'operator_settings' => 'Ρυθμίσεις χρηστών',
    'operator_presence' => 'Παρουσία χρηστών',
    'servers' => 'Διακομιστές',
    'task_notifications' => 'Ειδοποιήσεις εκκρεμοτήτων',
    'phones' => 'Τηλέφωνα',
    'departments' => 'Τμήματα',
    'equipment' => 'Εξοπλισμός',
    'categories' => 'Κατηγορίες',
    'user_phones' => 'Συσχέτιση υπαλλήλου–τηλεφώνου',
    'user_equipment' => 'Συσχέτιση υπαλλήλου–εξοπλισμού',
    'department_phones' => 'Συσχέτιση τμήματος–τηλεφώνου',
    'call_external_links' => 'Εξωτερικός σύνδεσμος κλήσης',
    'building_map_floors' => 'Όροφοι χάρτη κτιρίου',
    'building_map_floor_images' => 'Εικόνες κατόψεων',
    'building_map_plan_elements' => 'Στοιχεία σχεδίου χάρτη',
    'building_map_floor_state' => 'Κατάσταση ορόφων χάρτη',
    'building_map_floor_patterns' => 'Εικόνες πατρόν ορόφων',
    'building_map_object_kinds' => 'Είδη αντικειμένων χάρτη',
    'building_map_objects' => 'Αντικείμενα χάρτη',
    'building_map_placements' => 'Θέσεις στον χάρτη',
    'building_map_ports' => 'Θύρες χάρτη',
    'building_map_cables' => 'Καλώδια χάρτη',
    'building_map_cable_ends' => 'Άκρα καλωδίων χάρτη',
    'audit_log' => 'Ιστορικό εφαρμογής',
    'app_settings' => 'Ρυθμίσεις εφαρμογής',
    'remote_tools' => 'Εργαλεία απομακρυσμένης',
    'remote_tool_args' => 'Ορίσματα εργαλείων',
    'full_dictionary' => 'Λεξικό',
    // Εδώ το «χρήστη» είναι σωστό: το προσωπικό λεξικό ορθογραφίας ανήκει σε
    // αυτόν που χειρίζεται την εφαρμογή, όχι σε υπάλληλο του καταλόγου.
    'user_dictionary' => 'Λεξικό χρήστη',
    'knowledge_base' => 'Βάση Γνώσης',
    'lansweeper_inventory_reports' => 'Αναφορές Lansweeper',
    'lansweeper_inventory_assets' => 'Συσκευές αναφορών Lansweeper',
    'lansweeper_inventory_kept_values' => 'Τιμές που κρατήθηκαν (Lansweeper)',
    _ => name,
  };
}

/// Ελληνική απόδοση του `entity_type` μιας εγγραφής ιστορικού.
///
/// Διαφορετικό λεξιλόγιο από το [databaseTableLabelEl]: εκεί μιλάμε για
/// πίνακες (πληθυντικός), εδώ για μία οντότητα (ενικός).
String databaseEntityTypeLabelEl(String? entityType) {
  final type = entityType?.trim() ?? '';
  if (type.isEmpty) return '—';
  return switch (type) {
    'user' => 'Υπάλληλος',
    'department' => 'Τμήμα',
    'equipment' => 'Εξοπλισμός',
    'category' => 'Κατηγορία',
    'task' => 'Εκκρεμότητα',
    'call' => 'Κλήση',
    'phone' => 'Τηλέφωνο',
    'knowledge' => 'Άρθρο Βάσης Γνώσης',
    // «Χρήστης» = όποιος χειρίζεται την εφαρμογή. Ο «Υπάλληλος» από πάνω είναι
    // άνθρωπος του νοσοκομείου· οι δύο λέξεις χώρισαν δρόμους στην v51 και δεν
    // επιτρέπεται να ξανασυναντηθούν.
    'operator' => 'Χρήστης',
    // Οι μαζικές ενημερώσεις δεν είναι οντότητα: αφορούν υπαλλήλους, τμήματα
    // ή εξοπλισμό, και η ενέργεια «Μαζική ενημέρωση» λέει τα υπόλοιπα.
    'bulk_users' => 'Υπάλληλος',
    'bulk_departments' => 'Τμήμα',
    'bulk_equipment' => 'Εξοπλισμός',
    // Καμία λειτουργία δεν γράφει πια αυτόν τον τύπο· μένει για τις εγγραφές
    // παλιότερων εκδόσεων, αλλά έφυγε από το φίλτρο.
    'import_data' => 'Δεδομένα εισαγωγής',
    'maintenance' => 'Βάση Δεδομένων',
    'backup' => 'Αντίγραφο ασφαλείας',
    'building_map' => 'Χάρτης',
    'setting' => 'Ρύθμιση',
    'remote_tool' => 'Εργαλείο σύνδεσης',
    'server' => 'Διακομιστής',
    _ => type,
  };
}

/// Η ίδια ετικέτα του [databaseEntityTypeLabelEl], σε μορφή ευρετηρίου.
///
/// Το κείμενο αναζήτησης του ιστορικού γράφεται τη στιγμή της καταγραφής και
/// μένει αόρατο· αν το συντάξει κανείς χωριστά, αποκλίνει σιωπηλά από την
/// οθόνη και η αναζήτηση σπάει χωρίς να το πάρει είδηση κανείς. Γι' αυτό
/// παράγεται **από** την ετικέτα και ποτέ δίπλα της.
///
/// Άγνωστος ή κενός τύπος δεν γράφει τίποτα: το ωμό αγγλικό όνομα δεν έχει
/// θέση μέσα σε ελληνικό ευρετήριο.
String databaseEntityTypeSearchLabelEl(String? entityType) {
  final type = entityType?.trim() ?? '';
  if (type.isEmpty) return '';
  final label = databaseEntityTypeLabelEl(type);
  if (label == type || label == '—') return '';
  return SearchTextNormalizer.normalizeForSearch(label);
}

/// «Τμήματα (`departments`)» — ελληνικό όνομα με το τεχνικό δίπλα.
///
/// Για τα ευρήματα που έρχονται ωμά από τη SQLite (`PRAGMA foreign_key_check`):
/// ο χρήστης διαβάζει ελληνικά, αλλά το όνομα του πίνακα μένει ορατό ώστε το
/// εύρημα να παραμένει διαγνώσιμο.
String databaseTableLabelWithTechnicalEl(String? tableName) {
  final name = tableName?.trim() ?? '';
  if (name.isEmpty) return '—';
  final label = databaseTableLabelEl(name);
  if (label == name) return name;
  return '$label ($name)';
}
