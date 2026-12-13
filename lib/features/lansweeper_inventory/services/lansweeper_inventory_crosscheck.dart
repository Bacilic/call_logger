import '../../../core/database/lansweeper_inventory_repository.dart';
import '../../../core/services/lansweeper_asset_target.dart';
import '../models/lansweeper_inventory_asset.dart';
import '../models/lansweeper_inventory_finding.dart';

/// Η αναφορά σε μορφή γρήγορης αναζήτησης: κατά αριθμό και κατά όνομα.
///
/// Τα ονόματα του Lansweeper **δεν** είναι μοναδικά (π.χ. «KEY» 23 φορές), γι'
/// αυτό κάθε όνομα δίνει λίστα. Η ταύτιση είναι **ακριβής** (χωρίς διάκριση
/// κεφαλαίων και κενών στα άκρα) — ποτέ μισό όνομα.
class LansweeperInventoryIndex {
  LansweeperInventoryIndex(Iterable<LansweeperInventoryAsset> assets) {
    for (final asset in assets) {
      _byId[asset.assetId] = asset;
      final key = nameKey(asset.name);
      if (key.isEmpty) continue;
      (_byName[key] ??= []).add(asset);
    }
  }

  final Map<int, LansweeperInventoryAsset> _byId = {};
  final Map<String, List<LansweeperInventoryAsset>> _byName = {};

  static String nameKey(String name) => name.trim().toUpperCase();

  LansweeperInventoryAsset? byId(int assetId) => _byId[assetId];

  List<LansweeperInventoryAsset> byName(String name) =>
      _byName[nameKey(name)] ?? const [];
}

/// Το όνομα με το οποίο ψάχνεται ένας εξοπλισμός στο Lansweeper: το ίδιο που
/// στέλνει ήδη η εφαρμογή στα αιτήματα — το «Αναγνωριστικό Lansweeper», ή αν
/// είναι κενό, «PC» + κωδικός. Κωδικός-IP δεν ψάχνεται με όνομα.
String? equipmentLansweeperName({String? storedName, required String code}) {
  final target = lansweeperAssetTargetFor(
    storedAssetName: storedName,
    equipmentCode: code,
  );
  if (target == null || target.kind != LansweeperAssetTargetKind.assetName) {
    return null;
  }
  return target.value;
}

/// Τα αντικείμενα της σύγκρισης από τις γραμμές της βάσης.
List<LansweeperCheckSubject> lansweeperCheckSubjects({
  required List<LansweeperEquipmentRow> equipment,
  required List<LansweeperMapObjectRow> mapObjects,
}) {
  return [
    for (final e in equipment)
      LansweeperCheckSubject(
        kind: LansweeperSubjectKind.equipment,
        id: e.id,
        label: e.code.isEmpty ? '(χωρίς κωδικό)' : e.code,
        lansweeperName: equipmentLansweeperName(
          storedName: e.lansweeperName,
          code: e.code,
        ),
        assetId: e.assetId,
        outsideHospital: e.outsideHospital,
      ),
    for (final o in mapObjects)
      LansweeperCheckSubject(
        kind: LansweeperSubjectKind.mapObject,
        id: o.id,
        label: [
          o.name.isNotEmpty ? o.name : o.kindName,
          if (o.floorLabel.isNotEmpty) o.floorLabel,
        ].where((s) => s.isNotEmpty).join(' · '),
        lansweeperName: o.lansweeperName,
        assetId: o.assetId,
        ip: o.ip,
        model: o.model,
      ),
  ];
}

/// Συγκρίνει κάθε αντικείμενο με την αναφορά και επιστρέφει τα ευρήματα.
///
/// Κανόνες (αποφάσεις Διευθυντή 23/11 και 08/12/2026):
/// 1. **Κενό πεδίο** με μοναδικό ταίρι → «για συμπλήρωση».
/// 2. **Διαφορετική τιμή** → «χρειάζεται απόφαση»· τίποτα δεν αλλάζει σιωπηλά.
/// 3. **Όνομα που δεν υπάρχει** στην αναφορά → «άγνωστο», όχι λάθος — εκτός
///    αν ο εξοπλισμός ανήκει σε εταιρεία ή εξωτερική μονάδα.
///
/// Οι διαφορές όπου ο χρήστης έχει κρατήσει τη δική του τιμή ([kept]) δεν
/// χάνονται: μετακινούνται στη λίστα [LansweeperFindingGroup.kept], όσο
/// καμία από τις δύο τιμές δεν έχει αλλάξει από την απόφαση.
List<LansweeperFinding> crossCheckLansweeperInventory({
  required List<LansweeperCheckSubject> subjects,
  required LansweeperInventoryIndex index,
  List<LansweeperKeptValue> kept = const [],
}) {
  final keptByKey = {
    for (final k in kept) _keptKey(k.kind, k.subjectId, k.field): k,
  };
  final findings = <LansweeperFinding>[];
  for (final subject in subjects) {
    for (final finding in _findingsFor(subject, index)) {
      findings.add(_isKept(finding, keptByKey) ? finding.asKept() : finding);
    }
  }
  return findings;
}

String _keptKey(LansweeperSubjectKind kind, int id, LansweeperField field) =>
    '${kind.name}:$id:${field.name}';

bool _isKept(
  LansweeperFinding finding,
  Map<String, LansweeperKeptValue> keptByKey,
) {
  final signature = lansweeperKeepSignature(finding);
  if (signature == null) return false;
  final subject = finding.subject;
  final kept = keptByKey[_keptKey(subject.kind, subject.id, signature.field)];
  return kept != null &&
      kept.keptValue == signature.mine &&
      kept.lansweeperValue == signature.theirs;
}

/// Τι ακριβώς κρατά ο χρήστης όταν λέει «κράτα τη δική μου» σε μια διαφορά:
/// το πεδίο, τη δική μας τιμή και την πλευρά του Lansweeper. `null` = η
/// διαφορά δεν κρατιέται (δεν είναι διαφορά τιμής, π.χ. διπλό όνομα).
({LansweeperField field, String mine, String theirs})? lansweeperKeepSignature(
  LansweeperFinding finding,
) {
  final subject = finding.subject;
  final asset = finding.reportAsset;
  final proposed = finding.proposal?.value.toString() ?? '';
  switch (finding.kind) {
    case LansweeperFindingKind.assetIdNotInReport:
      return (
        field: LansweeperField.assetId,
        mine: '${subject.assetId}',
        theirs: 'λείπει|$proposed',
      );
    case LansweeperFindingKind.assetIdOtherName:
      return (
        field: LansweeperField.assetId,
        mine: '${subject.assetId}',
        theirs: '${asset?.name.trim().toUpperCase()}|$proposed',
      );
    case LansweeperFindingKind.ipDiffers:
      return (
        field: LansweeperField.ip,
        mine: subject.ip?.trim() ?? '',
        theirs: asset?.ip.trim() ?? '',
      );
    case LansweeperFindingKind.modelDiffers:
      return (
        field: LansweeperField.model,
        mine: subject.model?.trim() ?? '',
        theirs: asset?.model.trim() ?? '',
      );
    case LansweeperFindingKind.ambiguousName:
    case LansweeperFindingKind.assetIdToFill:
    case LansweeperFindingKind.ipToFill:
    case LansweeperFindingKind.modelToFill:
    case LansweeperFindingKind.unknownName:
      return null;
  }
}

/// Η απόφαση «κράτα τη δική μου» για το [finding], έτοιμη για αποθήκευση.
LansweeperKeptValue? lansweeperKeptValueFor(LansweeperFinding finding) {
  final signature = lansweeperKeepSignature(finding);
  if (signature == null) return null;
  return LansweeperKeptValue(
    kind: finding.subject.kind,
    subjectId: finding.subject.id,
    field: signature.field,
    keptValue: signature.mine,
    lansweeperValue: signature.theirs,
  );
}

Iterable<LansweeperFinding> _findingsFor(
  LansweeperCheckSubject subject,
  LansweeperInventoryIndex index,
) sync* {
  final name = subject.lansweeperName?.trim() ?? '';
  final matches = name.isEmpty
      ? const <LansweeperInventoryAsset>[]
      : index.byName(name);
  final unique = matches.length == 1 ? matches.single : null;
  final storedId = subject.assetId;

  LansweeperFieldChange assetIdChange(int value) => LansweeperFieldChange(
    kind: subject.kind,
    subjectId: subject.id,
    field: LansweeperField.assetId,
    expected: storedId,
    value: value,
  );

  // Η συσκευή της αναφοράς με την οποία συγκρίνονται IP και μοντέλο.
  LansweeperInventoryAsset? reference;

  if (storedId != null) {
    final owner = index.byId(storedId);
    if (owner == null) {
      yield LansweeperFinding(
        kind: LansweeperFindingKind.assetIdNotInReport,
        subject: subject,
        reportAsset: unique,
        proposal: unique == null ? null : assetIdChange(unique.assetId),
      );
      reference = unique;
    } else if (name.isNotEmpty &&
        LansweeperInventoryIndex.nameKey(owner.name) !=
            LansweeperInventoryIndex.nameKey(name)) {
      yield LansweeperFinding(
        kind: LansweeperFindingKind.assetIdOtherName,
        subject: subject,
        reportAsset: owner,
        candidates: matches,
        proposal: unique == null ? null : assetIdChange(unique.assetId),
      );
      reference = unique;
    } else {
      reference = owner;
    }
  } else if (unique != null) {
    yield LansweeperFinding(
      kind: LansweeperFindingKind.assetIdToFill,
      subject: subject,
      reportAsset: unique,
      proposal: assetIdChange(unique.assetId),
    );
    reference = unique;
  } else if (matches.length > 1) {
    yield LansweeperFinding(
      kind: LansweeperFindingKind.ambiguousName,
      subject: subject,
      candidates: matches,
    );
  } else if (name.isNotEmpty && !subject.outsideHospital) {
    yield LansweeperFinding(
      kind: LansweeperFindingKind.unknownName,
      subject: subject,
    );
  }

  if (reference == null || !subject.hasNetworkFields) return;
  yield* _textFieldFinding(
    subject: subject,
    reference: reference,
    field: LansweeperField.ip,
    current: subject.ip ?? '',
    reported: reference.ip,
    fillKind: LansweeperFindingKind.ipToFill,
    differsKind: LansweeperFindingKind.ipDiffers,
  );
  yield* _textFieldFinding(
    subject: subject,
    reference: reference,
    field: LansweeperField.model,
    current: subject.model ?? '',
    reported: reference.model,
    fillKind: LansweeperFindingKind.modelToFill,
    differsKind: LansweeperFindingKind.modelDiffers,
  );
}

Iterable<LansweeperFinding> _textFieldFinding({
  required LansweeperCheckSubject subject,
  required LansweeperInventoryAsset reference,
  required LansweeperField field,
  required String current,
  required String reported,
  required LansweeperFindingKind fillKind,
  required LansweeperFindingKind differsKind,
}) sync* {
  final mine = current.trim();
  final theirs = reported.trim();
  if (theirs.isEmpty || mine.toUpperCase() == theirs.toUpperCase()) return;
  yield LansweeperFinding(
    kind: mine.isEmpty ? fillKind : differsKind,
    subject: subject,
    reportAsset: reference,
    proposal: LansweeperFieldChange(
      kind: subject.kind,
      subjectId: subject.id,
      field: field,
      expected: mine.isEmpty ? null : mine,
      value: theirs,
    ),
  );
}
