// Οι δηλωμένοι κανόνες σχέσεων (foreign keys) του σχήματος.
//
// **Γιατί δεν μπαίνουν παντού.** Οι στήλες-δείκτες του σχήματος δεν είναι όλες
// το ίδιο πράγμα:
//
// - **Συσχετίσεις** (`user_phones`, `department_phones`, `user_equipment`) και
//   **παιδιά** (`call_external_links`, `remote_tool_args`) δεν έχουν νόημα χωρίς
//   τον γονιό τους → `ON DELETE CASCADE`.
// - **Ζωντανές αναφορές** (`users.department_id`, `tasks.call_id`, …) επιβιώνουν
//   ορφανές, απλώς χάνουν τον δεσμό → `ON DELETE SET NULL`.
// - **Ιστορικά στιγμιότυπα** (`calls.caller_id`, `calls.equipment_id`,
//   `tasks.caller_id`, …) μένουν **σκόπιμα χωρίς κανόνα**. Κάθε μία έχει δίπλα
//   της αδελφή στήλη κειμένου (`caller_text`, `equipment_text`) ακριβώς επειδή
//   η κλήση κρατά τι ίσχυε τη μέρα που έγινε. Ένα `ON DELETE SET NULL` εκεί θα
//   πήγαινε πίσω και θα άλλαζε ιστορικά δεδομένα — και θα έσβηνε τη δυνατότητα
//   «δείξε μου όλες τις κλήσεις αυτού του υπαλλήλου». Αυτές τις φυλάει ο
//   Έλεγχος Ακεραιότητας, που τις αναφέρει χωρίς να τις πειράζει.

import 'package:sqflite_common/sqlite_api.dart';

const String kCreateCallExternalLinksTable = '''
CREATE TABLE IF NOT EXISTS call_external_links (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  call_id INTEGER NOT NULL,
  external_id TEXT NOT NULL,
  provider TEXT NOT NULL,
  created_at TEXT NOT NULL,
  metadata TEXT,
  FOREIGN KEY (call_id) REFERENCES calls(id) ON DELETE CASCADE
)
''';

const String kCreateUsersTable = '''
CREATE TABLE users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  last_name TEXT NOT NULL,
  first_name TEXT NOT NULL,
  nickname TEXT,
  department_id INTEGER,
  location TEXT,
  notes TEXT,
  lansweeper_username TEXT,
  is_deleted INTEGER DEFAULT 0,
  FOREIGN KEY (department_id) REFERENCES departments(id) ON DELETE SET NULL
)
''';

const String kCreatePhonesTable = '''
CREATE TABLE phones (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  number TEXT UNIQUE NOT NULL,
  department_id INTEGER,
  is_deleted INTEGER DEFAULT 0,
  FOREIGN KEY (department_id) REFERENCES departments(id) ON DELETE SET NULL
)
''';

const String kCreateDepartmentPhonesTable = '''
CREATE TABLE department_phones (
  department_id INTEGER NOT NULL,
  phone_id INTEGER NOT NULL,
  PRIMARY KEY (department_id, phone_id),
  FOREIGN KEY (department_id) REFERENCES departments(id) ON DELETE CASCADE,
  FOREIGN KEY (phone_id) REFERENCES phones(id) ON DELETE CASCADE
)
''';

const String kCreateUserPhonesTable = '''
CREATE TABLE user_phones (
  user_id INTEGER NOT NULL,
  phone_id INTEGER NOT NULL,
  PRIMARY KEY (user_id, phone_id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (phone_id) REFERENCES phones(id) ON DELETE CASCADE
)
''';

const String kCreateEquipmentTable = '''
CREATE TABLE equipment (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  code_equipment TEXT,
  notes TEXT,
  remote_params TEXT,
  default_remote_tool TEXT,
  department_id INTEGER,
  location TEXT,
  lansweeper_asset_name TEXT,
  lansweeper_asset_id INTEGER,
  is_deleted INTEGER DEFAULT 0,
  FOREIGN KEY (department_id) REFERENCES departments(id) ON DELETE SET NULL
)
''';

const String kCreateUserEquipmentTable = '''
CREATE TABLE user_equipment (
  user_id INTEGER NOT NULL,
  equipment_id INTEGER NOT NULL,
  PRIMARY KEY (user_id, equipment_id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (equipment_id) REFERENCES equipment(id) ON DELETE CASCADE
)
''';

const String kCreateRemoteToolArgsTable = '''
CREATE TABLE IF NOT EXISTS remote_tool_args (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  remote_tool_id INTEGER,
  tool_name TEXT,
  arg_flag TEXT,
  description TEXT,
  is_active INTEGER DEFAULT 0,
  FOREIGN KEY (remote_tool_id) REFERENCES remote_tools(id) ON DELETE CASCADE
)
''';

const String kCreateDepartmentsTable = '''
CREATE TABLE departments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  name_key TEXT UNIQUE NOT NULL,
  building TEXT,
  color TEXT DEFAULT '#1976D2',
  notes TEXT,
  map_floor TEXT,
  map_x REAL DEFAULT 0.0,
  map_y REAL DEFAULT 0.0,
  map_width REAL DEFAULT 0.0,
  map_height REAL DEFAULT 0.0,
  map_rotation REAL DEFAULT 0.0,
  map_label_offset_x REAL,
  map_label_offset_y REAL,
  map_anchor_offset_x REAL,
  map_anchor_offset_y REAL,
  map_custom_name TEXT,
  map_label_font_scale REAL,
  map_label_width REAL DEFAULT 150.0,
  map_label_height REAL DEFAULT 50.0,
  group_name TEXT,
  floor_id INTEGER,
  lansweeper_usernames TEXT,
  kind TEXT NOT NULL DEFAULT 'hospital',
  map_hidden INTEGER NOT NULL DEFAULT 0,
  is_deleted INTEGER DEFAULT 0,
  FOREIGN KEY (floor_id) REFERENCES building_map_floors(id) ON DELETE SET NULL
)
''';

const String kCreateTasksTable = '''
CREATE TABLE tasks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT,
  description TEXT,
  due_date TEXT,
  snooze_history_json TEXT,
  status TEXT,
  call_id INTEGER,
  priority INTEGER,
  solution_notes TEXT,
  snooze_until TEXT,
  caller_id INTEGER,
  equipment_id INTEGER,
  department_id INTEGER,
  phone_id INTEGER,
  phone_text TEXT,
  user_text TEXT,
  equipment_text TEXT,
  department_text TEXT,
  created_at TEXT,
  updated_at TEXT,
  completed_at TEXT,
  origin TEXT DEFAULT 'legacy',
  search_index TEXT,
  is_deleted INTEGER DEFAULT 0,
  created_by_operator_id INTEGER,
  assigned_operator_id INTEGER,
  closed_by_operator_id INTEGER,
  lansweeper_state TEXT NOT NULL DEFAULT 'unsent',
  lansweeper_main_ticket_id TEXT,
  lansweeper_last_sync_at TEXT,
  category_id INTEGER,
  category_text TEXT,
  FOREIGN KEY (call_id) REFERENCES calls(id) ON DELETE SET NULL
)
''';

/// Οι ειδοποιήσεις που περιμένουν έναν άνθρωπο να τις δει.
///
/// **Ουρά, όχι ιστορικό.** Η γραμμή σβήνεται μόλις ιδωθεί· το μόνιμο ίχνος του
/// «ποιος τι έκανε» ζει στο `audit_log` και δεν διπλογράφεται εδώ.
///
/// **Χωρίς δεσμό προς `tasks` ή `operators`**, όπως κάθε άλλη αναφορά σε
/// χειριστή: η ανάγνωση ενώνεται με τους δύο πίνακες και ό,τι δεν βρεθεί απλώς
/// δεν εμφανίζεται. Ένας δεσμός θα έσερνε τον πίνακα μέσα στο ξαναχτίσιμο των
/// ξένων κλειδιών χωρίς να λύνει κάτι που δεν λύνει ήδη η ένωση.
const String kCreateTaskNotificationsTable = '''
CREATE TABLE IF NOT EXISTS task_notifications (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  recipient_operator_id INTEGER NOT NULL,
  task_id INTEGER NOT NULL,
  kind TEXT NOT NULL,
  actor_operator_id INTEGER,
  created_at TEXT NOT NULL
)
''';

/// Η μόνη ερώτηση που κάνει η εφαρμογή σε αυτόν τον πίνακα: «τι περιμένει
/// ΕΜΕΝΑ;». Κάθε κύκλος του φρουρού τη ρωτά — αξίζει ευρετήριο.
const String kCreateTaskNotificationsRecipientIndex =
    'CREATE INDEX IF NOT EXISTS idx_task_notifications_recipient '
    'ON task_notifications(recipient_operator_id)';

/// Ενεργοποιεί τους κανόνες για **αυτή** τη σύνδεση.
///
/// Είναι ρύθμιση της σύνδεσης, όχι ιδιότητα του αρχείου: κάθε διαδρομή που
/// ανοίγει τη βάση οφείλει να την περάσει, αλλιώς οι κανόνες σιωπούν εκεί.
Future<void> enableForeignKeys(DatabaseExecutor db) async {
  await db.execute('PRAGMA foreign_keys = ON');
}

/// `true` όταν οι κανόνες είναι ενεργοί στη συγκεκριμένη σύνδεση.
Future<bool> areForeignKeysEnabled(DatabaseExecutor db) async {
  final rows = await db.rawQuery('PRAGMA foreign_keys');
  if (rows.isEmpty) return false;
  final value = rows.first.values.firstOrNull;
  if (value is int) return value == 1;
  if (value is bool) return value;
  return value?.toString() == '1';
}

/// Οι γραμμές που παραβιάζουν κανόνα — κενή λίστα σε υγιή βάση.
Future<List<Map<String, Object?>>> foreignKeyViolations(
  DatabaseExecutor db,
) async {
  return db.rawQuery('PRAGMA foreign_key_check');
}
