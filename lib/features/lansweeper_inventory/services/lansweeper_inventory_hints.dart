import 'package:intl/intl.dart';

import '../../../core/services/lansweeper_asset_page.dart';
import '../models/lansweeper_inventory_asset.dart';
import 'lansweeper_inventory_crosscheck.dart';

final DateFormat _day = DateFormat('dd/MM/yyyy');

/// Η πιο πρόσφατη αναφορά του Lansweeper, έτοιμη για αναζήτηση από τις φόρμες.
class LansweeperInventorySnapshot {
  LansweeperInventorySnapshot({
    required this.report,
    required List<LansweeperInventoryAsset> assets,
  }) : index = LansweeperInventoryIndex(assets);

  final LansweeperInventoryReport report;
  final LansweeperInventoryIndex index;

  /// «την αναφορά της 08/12/2026» — για τα κείμενα των υποδείξεων.
  String get reportDate => _day.format(report.exportedAt);
}

/// Μία υπόδειξη κάτω από ένα πεδίο φόρμας. **Ποτέ δεν εμποδίζει** την
/// αποθήκευση· απλώς λέει τι γράφει το Lansweeper.
class LansweeperFieldHint {
  const LansweeperFieldHint(this.message, {this.fillValue});

  final String message;

  /// Η τιμή που γράφει το κουμπί «Συμπλήρωση». `null` = χωρίς κουμπί.
  final String? fillValue;
}

/// Οι υποδείξεις μιας φόρμας, ανά πεδίο. `null` = τίποτα να πει.
///
/// [device]: η συσκευή της αναφοράς που αντιστοιχεί στη φόρμα — εκείνη του
/// αριθμού, ή χωρίς αριθμό το μοναδικό ταίρι του ονόματος. `null` = καμία
/// σίγουρη αντιστοιχία (άγνωστο ή διπλό όνομα, αριθμός άλλης συσκευής).
typedef LansweeperFormHints = ({
  LansweeperFieldHint? name,
  LansweeperFieldHint? assetId,
  LansweeperFieldHint? ip,
  LansweeperInventoryAsset? device,
});

const LansweeperFormHints kNoLansweeperHints = (
  name: null,
  assetId: null,
  ip: null,
  device: null,
);

/// Ζωντανός έλεγχος των πεδίων Lansweeper μιας φόρμας απέναντι στην πιο
/// πρόσφατη αναφορά.
///
/// - [lookupName]: το όνομα με το οποίο ψάχνεται η συσκευή (για τον
///   εξοπλισμό, το «Αναγνωριστικό» ή αλλιώς «PC» + κωδικός). Κενό = καμία
///   υπόδειξη ονόματος.
/// - [assetIdText]: ό,τι γράφει το πεδίο «Σελίδα Lansweeper» — αριθμός ή
///   διεύθυνση. Κείμενο που δεν βγάζει αριθμό το κρίνει ο έλεγχος μορφής.
/// - [ip]: μόνο για τις συσκευές του χάρτη· `null` = η φόρμα δεν έχει IP.
///
/// Ίδιοι κανόνες με τη λίστα «Διασταύρωση με Lansweeper»: ακριβές όνομα, ο
/// αριθμός κρίνεται από τον κάτοχό του στην αναφορά, και η IP συγκρίνεται με
/// τη συσκευή στην οποία δείχνει ο αριθμός (ή, χωρίς αριθμό, με το μοναδικό
/// ταίρι του ονόματος).
LansweeperFormHints lansweeperFormHints({
  required LansweeperInventorySnapshot snapshot,
  required String lookupName,
  required String assetIdText,
  String? ip,
}) {
  final index = snapshot.index;
  final date = snapshot.reportDate;
  final name = lookupName.trim();
  final matches = name.isEmpty
      ? const <LansweeperInventoryAsset>[]
      : index.byName(name);
  final unique = matches.length == 1 ? matches.single : null;

  LansweeperFieldHint? nameHint;
  if (name.isNotEmpty && matches.isEmpty) {
    nameHint = LansweeperFieldHint(
      'Το «$name» δεν υπάρχει στην αναφορά Lansweeper της $date. Ίσως είναι '
      'νεότερο από αυτήν.',
    );
  } else if (matches.length > 1) {
    final ids = matches.map((a) => a.assetId).join(', ');
    nameHint = LansweeperFieldHint(
      'Το «$name» υπάρχει ${matches.length} φορές στο Lansweeper '
      '(AssetID $ids).',
    );
  }

  final parsed = parseLansweeperAssetId(assetIdText);
  final storedId = parsed.error == null ? parsed.id : null;
  LansweeperFieldHint? assetIdHint;
  LansweeperInventoryAsset? reference;
  final fill = unique == null ? null : '${unique.assetId}';
  if (parsed.error != null) {
    // Το πεδίο δείχνει ήδη το μήνυμα μορφής· η αναφορά δεν έχει τι να πει.
  } else if (storedId == null) {
    if (unique != null) {
      assetIdHint = LansweeperFieldHint(
        'Στο Lansweeper το «${unique.name.trim()}» έχει τον αριθμό '
        '${unique.assetId}.',
        fillValue: fill,
      );
    }
    reference = unique;
  } else {
    final owner = index.byId(storedId);
    if (owner == null) {
      assetIdHint = LansweeperFieldHint(
        'Ο αριθμός $storedId δεν υπάρχει στην αναφορά Lansweeper της $date.'
        '${unique == null ? '' : ' Το «${unique.name.trim()}» έχει τον ${unique.assetId}.'}',
        fillValue: fill,
      );
      reference = unique;
    } else if (name.isNotEmpty &&
        LansweeperInventoryIndex.nameKey(owner.name) !=
            LansweeperInventoryIndex.nameKey(name)) {
      assetIdHint = LansweeperFieldHint(
        'Ο αριθμός $storedId ανήκει στο «${owner.name.trim()}» του '
        'Lansweeper, όχι στο «$name».'
        '${unique == null ? '' : ' Το «$name» έχει τον ${unique.assetId}.'}',
        fillValue: fill,
      );
      reference = unique;
    } else {
      reference = owner;
    }
  }

  LansweeperFieldHint? ipHint;
  if (ip != null && reference != null) {
    final mine = ip.trim();
    final theirs = reference.ip.trim();
    if (theirs.isNotEmpty && mine != theirs) {
      final when = _scanSuffix(reference);
      ipHint = LansweeperFieldHint(
        mine.isEmpty
            ? 'Στο Lansweeper η IP είναι $theirs$when.'
            : 'Στο Lansweeper η IP είναι $theirs$when, όχι $mine.',
        fillValue: theirs,
      );
    }
  }

  return (name: nameHint, assetId: assetIdHint, ip: ipHint, device: reference);
}

/// Η υπόδειξη κάτω από ένα πεδίο διεύθυνσης απομακρυσμένης σύνδεσης (VNC,
/// απομακρυσμένη επιφάνεια) του εξοπλισμού.
///
/// Μιλά μόνο όταν το πεδίο γράφει **IP** διαφορετική από του Lansweeper. Κενό
/// πεδίο ή όνομα υπολογιστή (π.χ. «PC3438») δεν κρίνονται: το όνομα βρίσκει
/// τον υπολογιστή όποια IP κι αν πάρει.
LansweeperFieldHint? lansweeperRemoteAddressHint({
  required LansweeperInventoryAsset? device,
  required String value,
}) {
  if (device == null) return null;
  final mine = value.trim();
  final theirs = device.ip.trim();
  if (theirs.isEmpty || !_ipv4.hasMatch(mine) || mine == theirs) return null;
  return LansweeperFieldHint(
    'Στο Lansweeper η IP του «${device.name.trim()}» είναι $theirs'
    '${_scanSuffix(device)}, όχι $mine.',
    fillValue: theirs,
  );
}

final RegExp _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

String _scanSuffix(LansweeperInventoryAsset device) {
  final scan = device.lastScan.trim();
  return scan.isEmpty ? '' : ' (σάρωση ${scan.split(' ').first})';
}

/// Η γραμμή «τι λέει το Lansweeper» της φόρμας εξοπλισμού: όνομα, κατάσταση
/// και τελευταία σάρωση της συσκευής, με την ημερομηνία της αναφοράς.
String lansweeperDeviceStatusLine(
  LansweeperInventorySnapshot snapshot,
  LansweeperInventoryAsset device,
) {
  final status = device.status.trim();
  final scan = device.lastScan.trim();
  final parts = [
    'Στο Lansweeper: «${device.name.trim()}»',
    if (status.isNotEmpty) 'κατάσταση $status',
    if (scan.isNotEmpty) 'τελευταία σάρωση ${scan.split(' ').first}',
  ].join(' · ');
  return '$parts (αναφορά ${snapshot.reportDate})';
}
