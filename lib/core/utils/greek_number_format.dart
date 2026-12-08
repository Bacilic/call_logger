/// Αριθμοί που διαβάζει άνθρωπος: η υποδιαστολή είναι πάντα κόμμα.
///
/// Η τελεία σε ελληνικά μάτια διαβάζεται ως διαχωριστικό χιλιάδων — «1.50 MB»
/// μοιάζει με χίλια πεντακόσια.
library;

/// [value] με [fractionDigits] δεκαδικά και ελληνική υποδιαστολή («33,3»).
String formatDecimalEl(num value, int fractionDigits) =>
    value.toStringAsFixed(fractionDigits).replaceAll('.', ',');

/// Μέγεθος αρχείου: «512 B», «1,5 KB», «850 KB», «1,5 MB», «2,0 GB».
///
/// Κάτω από 100 μονάδες ένα δεκαδικό, από εκεί και πάνω ακέραιο.
String formatFileSizeEl(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${formatDecimalEl(value, value >= 100 ? 0 : 1)} ${units[unit]}';
}
