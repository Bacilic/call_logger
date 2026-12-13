/// Είναι η [appVersion] από πριν την εφαρμογή 1.0; `null` όταν ο αριθμός δεν
/// διαβάζεται.
///
/// Με την 1.0 η αρίθμηση των βάσεων ξεκίνησε από την αρχή (v1). Οι εκδόσεις
/// 0.x μετρούσαν ως την 84 της **παλιάς** αρίθμησης: ένα «διαβάζει ως την 84»
/// από αυτές δεν σημαίνει τίποτα για μια βάση v1 — δεν την ανοίγουν σωστά.
bool? isBeforeVersionOne(String appVersion) {
  final version = _parse(appVersion);
  if (version == null) return null;
  return version[0] == 0;
}

/// Μέχρι ποια έκδοση βάσης **της νέας αρίθμησης** διαβάζει η [appVersion],
/// όταν αυτό βγαίνει από τον ίδιο τον αριθμό: 0 για κάθε εφαρμογή πριν από
/// την 1.0, που δεν διαβάζει καμία. `null` για όλες τις άλλες, που το
/// δηλώνουν μόνες τους.
int? legacyReadableSchemaVersion(String appVersion) =>
    isBeforeVersionOne(appVersion) == true ? 0 : null;

/// Η πρώτη έκδοση που ακούει αιτήματα κλεισίματος από άλλον σταθμό.
const String _firstListeningVersion = '0.59.0';

/// Ξέρει η [appVersion] να λαμβάνει αιτήματα κλεισίματος; `false` για τις
/// εκδόσεις πριν από τη λειτουργία, `null` όταν ο αριθμός δεν διαβάζεται.
bool? versionHasShutdownRequests(String appVersion) {
  final version = _parse(appVersion);
  if (version == null) return null;
  return _compare(version, _parse(_firstListeningVersion)!) >= 0;
}

/// «0.59.0» ή «0.59.0+82» → [0, 59, 0]· οτιδήποτε άλλο → `null`.
List<int>? _parse(String raw) {
  final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$')
      .firstMatch(raw.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
}

int _compare(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}
