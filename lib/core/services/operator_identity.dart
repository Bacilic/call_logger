import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

import '../../features/operators/avatars/operator_avatar_assignment.dart';
import '../database/database_unique_id.dart';
import '../database/operator_presence_repository.dart';
import '../database/operator_repository.dart';
import '../models/operator.dart';
import 'current_operator.dart';
import 'operator_presence_heartbeat.dart';
import 'profile_availability.dart';
import 'workstation_operators.dart';

/// Ποιος κάθεται μπροστά στην οθόνη — αναγνώριση χωρίς κωδικούς.
///
/// Η εφαρμογή ρωτά πρώτα τη μνήμη του σταθμού (ποιοι έχουν διαλέξει ταυτότητα
/// εδώ) και μετά τον λογαριασμό Windows. Όταν δεν καταλήγει σε ένα πρόσωπο
/// **δεν μαντεύει**: επιστρέφει άδεια και ρωτά, γιατί σε κοινόχρηστο σταθμό
/// μια λάθος εικασία χρεώνει τις ενέργειες σε άλλον άνθρωπο.
class OperatorIdentity {
  const OperatorIdentity._();

  /// Ο λογαριασμός Windows της τρέχουσας συνεδρίας, όπως τον δίνει το σύστημα.
  static String? get currentWindowsAccount =>
      Platform.environment['USERNAME'] ?? Platform.environment['USER'];

  /// Βρίσκει ποιος κάθεται εδώ και τον ορίζει ως ενεργό.
  ///
  /// Δύο ερωτήματα, με αυτή τη σειρά:
  ///
  /// 1. **Ποιοι έχουν δουλέψει σε αυτόν τον σταθμό;** Ένας ⇒ αυτός είναι, χωρίς
  ///    ερώτηση — **εκτός αν τον διαψεύδει ο λογαριασμός Windows**. Δύο ή
  ///    περισσότεροι ⇒ `null`, δηλαδή ρωτά ο άνθρωπος: όπου εναλλάσσονται
  ///    πρόσωπα, καμία εικασία δεν είναι αρκετά καλή.
  /// 2. **Ποιον λέει ο λογαριασμός Windows;** Μόνο όταν ο σταθμός δεν θυμάται
  ///    κανέναν — πρώτη εκκίνηση, ή μετά από αλλαγή βάσης που δεν ξέρει αυτά
  ///    τα ονόματα.
  ///
  /// **Η διάψευση του βήματος 1** καλύπτει τον συνάδελφο που γυρίζει από άδεια
  /// και βρίσκει τον υπολογιστή του να θυμάται κάποιον άλλον. Ο λογαριασμός
  /// Windows είναι δεμένος στο δικό του προφίλ — η εφαρμογή το ήξερε πάντα,
  /// απλώς δεν το ρωτούσε. Δες `workstationMemoryIsContradicted`.
  ///
  /// Επιστρέφει `null` όταν δεν καταλήγει σε ένα πρόσωπο — τότε αποφασίζει ο
  /// άνθρωπος, από την οθόνη επιλογής.
  ///
  /// Η ταυτότητα **μηδενίζεται πρώτα**: μετά από αλλαγή βάσης τα προφίλ είναι
  /// άλλα, και μια αποτυχία δεν επιτρέπεται να αφήσει ενεργό τον χρήστη της
  /// προηγούμενης βάσης.
  ///
  /// **Δεν μπαίνει σιωπηλά σε προφίλ που κρατά άλλος υπολογιστής.** Είναι η
  /// μόνη πόρτα χωρίς ανθρώπινο μάτι, και ένας κανόνας που ισχύει παντού εκτός
  /// από εκεί δεν είναι κανόνας.
  ///
  /// Τα [windowsAccount], [workstationNames] και [now] δίνονται μόνο από
  /// ελέγχους.
  static Future<Operator?> resolveAndActivate(
    DatabaseExecutor db, {
    String? windowsAccount,
    List<String>? workstationNames,
    DateTime? now,
  }) async {
    CurrentOperator.reset();
    // Η μνήμη του σταθμού είναι ανά βάση: πρώτα ποια βάση άνοιξε, μετά ποιους
    // θυμάται ο σταθμός γι' αυτήν.
    await WorkstationOperators.useDatabase(await ensureDatabaseIdentity(db));

    final repository = OperatorRepository(db);
    final rawAccount = windowsAccount ?? currentWindowsAccount;
    final remembered = workstationNames ?? await WorkstationOperators.names();
    if (remembered.isNotEmpty) {
      final all = await repository.getAll();
      final known = rememberedWorkstationProfiles(remembered, all);
      if (known.length > 1) return null;
      if (known.length == 1) {
        // Ο σταθμός θυμάται έναν — αλλά ο λογαριασμός Windows μπορεί να λέει
        // ότι μπροστά στην οθόνη κάθεται άλλος. Τότε δεν μαντεύουμε: ρωτάμε,
        // με τον άνθρωπο του λογαριασμού πρώτο στη λίστα.
        if (workstationMemoryIsContradicted(
          remembered: known.single,
          profiles: all,
          windowsAccount: rawAccount,
        )) {
          return null;
        }
        if (await _isOpenElsewhere(db, known.single, now: now)) return null;
        CurrentOperator.activate(known.single);
        return known.single;
      }
    }

    final account = normalizeWindowsAccount(rawAccount);
    if (account == null) return null;

    final existing = await repository.findByWindowsAccount(account);
    // Το απενεργοποιημένο προφίλ δεν ενεργοποιείται ποτέ — από καμία διαδρομή.
    // Η λίστα επιλογής και η μνήμη του σταθμού το κρύβουν ήδη· χωρίς τον ίδιο
    // έλεγχο εδώ, ο υπολογιστής του συναδέλφου που έφυγε θα συνέχιζε να δίνει
    // την ταυτότητά του και οι κλήσεις θα γράφονταν στο όνομά του.
    if (existing == null || !existing.isActive) return null;
    if (await _isOpenElsewhere(db, existing, now: now)) return null;

    CurrentOperator.activate(existing);
    return existing;
  }

  /// Το κρατά ήδη άλλο ανοιχτό αντίγραφο; Τότε **δεν μπαίνουμε σιωπηλά**.
  ///
  /// Η αυτόματη αναγνώριση είναι η μόνη πόρτα που δεν περνά από τα μάτια του
  /// ανθρώπου: χωρίς αυτόν τον έλεγχο, ο ίδιος λογαριασμός Windows σε δύο
  /// υπολογιστές θα παρέκαμπτε τον κανόνα χωρίς να το πάρει κανείς είδηση.
  ///
  /// Ένα `true` **δεν** σημαίνει άρνηση εισόδου: σημαίνει ότι εμφανίζεται η
  /// οθόνη επιλογής, όπου ο άνθρωπος βλέπει την κλειδωμένη κάρτα και τον λόγο.
  /// Και το προφίλ διαχειριστή σταματά εδώ, γιατί η εξαίρεσή του είναι ρητή
  /// πράξη ανθρώπου — δεν δίνεται από μια αυτόματη είσοδο.
  ///
  /// **Ποτέ μοιραίο:** αν τα ίχνη δεν διαβάζονται, η άγνοια πέφτει στην πλευρά
  /// που δεν εμποδίζει. Μια βάση που δεν απαντά έχει δικά της μηνύματα.
  static Future<bool> _isOpenElsewhere(
    DatabaseExecutor db,
    Operator candidate, {
    DateTime? now,
  }) async {
    final id = candidate.id;
    if (id == null) return false;
    try {
      final marks = await OperatorPresenceRepository(db).forOperator(id);
      final state = profileAvailability(
        profiles: [candidate],
        marks: marks,
        now: now ?? DateTime.now(),
        myInstance: OperatorPresenceHeartbeat.instanceId,
      );
      return (state[id] ?? ProfileAvailability.free).kind !=
          ProfileLockKind.free;
    } catch (_) {
      return false;
    }
  }

  /// Τα προφίλ που προσφέρονται προς επιλογή — μόνο τα ενεργά, **και ποτέ
  /// αυτός που είναι ήδη συνδεδεμένος**.
  ///
  /// «Αλλαγή χρήστη» σε αυτόν που είναι ήδη ο χρήστης δεν σημαίνει τίποτα. Στην
  /// οθόνη εκκίνησης δεν υπάρχει ακόμη συνδεδεμένος, οπότε εκεί η αφαίρεση δεν
  /// αγγίζει τίποτα — ένα σημείο, δύο σωστές συμπεριφορές.
  static Future<List<Operator>> selectableProfiles(DatabaseExecutor db) async =>
      selectableFrom(await OperatorRepository(db).getAll());

  /// Ο ίδιος κανόνας πάνω σε λίστα που έχει ήδη διαβαστεί — ώστε ο επιλογέας,
  /// που χρειάζεται και τα υπόλοιπα προφίλ, να μη ρωτά τη βάση δεύτερη φορά.
  static List<Operator> selectableFrom(List<Operator> all) {
    final activeId = CurrentOperator.active?.id;
    return [
      for (final operator in all)
        if (operator.isActive && (activeId == null || operator.id != activeId))
          operator,
    ];
  }

  /// Ενεργοποιεί υπάρχον προφίλ **χωρίς να το σημειώσει στον σταθμό**.
  ///
  /// Για εσωτερική χρήση και ελέγχους. Η ρητή ανθρώπινη επιλογή περνά από το
  /// [chooseForSession], ώστε ο σταθμός να θυμάται ποιος διάλεξε εδώ.
  static void activateForSession(Operator operator) {
    CurrentOperator.activate(operator);
  }

  /// Ο άνθρωπος διάλεξε ρητά ποιος είναι — από την οθόνη «Ποιος είστε;» ή τον
  /// διάλογο «Αλλαγή χρήστη».
  ///
  /// Ενεργοποιεί την ταυτότητα **και** τη σημειώνει στη μνήμη του σταθμού,
  /// ώστε η επόμενη εκκίνηση να μην ξεχάσει την επιλογή. Δεν δένει τον
  /// λογαριασμό Windows: αυτό είναι μόνιμη αντιστοίχιση προσώπου με λογαριασμό
  /// και γίνεται ρητά, από την οθόνη «Χρήστες».
  static Future<void> chooseForSession(Operator operator) async {
    CurrentOperator.activate(operator);
    await WorkstationOperators.remember(operator.displayName);
  }

  /// Δημιουργεί προφίλ από την οθόνη επιλογής και το ενεργοποιεί.
  ///
  /// Με [bindCurrentAccount] το προφίλ δένεται στον λογαριασμό Windows, οπότε
  /// η επόμενη εκκίνηση δεν ξαναρωτά. Σε κοινόχρηστο υπολογιστή μένει `false`,
  /// αλλιώς όλοι θα έμπαιναν ως το ίδιο πρόσωπο.
  static Future<Operator> createAndActivate(
    DatabaseExecutor db, {
    required String displayName,
    required bool bindCurrentAccount,
    String? windowsAccount,
    DateTime? now,
  }) async {
    final repository = OperatorRepository(db);
    final account = bindCurrentAccount
        ? normalizeWindowsAccount(windowsAccount ?? currentWindowsAccount)
        : null;

    final existing = await repository.getAll();

    final previous = CurrentOperator.active;
    final Operator created;
    try {
      created = await repository.insertRecorded(
        Operator(
          displayName: displayName.trim(),
          windowsAccount: account,
          // Το εικονίδιο δίνεται και εδώ, όχι μόνο από την οθόνη «Χρήστες»: αυτή
          // είναι η πύλη από την οποία περνά ο πρώτος κάθε βάσης και όποιος
          // συστήνεται σε ξένο υπολογιστή. Αν έλειπε, τα μισά προφίλ θα
          // γεννιούνταν χωρίς πρόσωπο.
          avatarKey: pickAvatarKey(takenAvatarKeys(existing)),
          // Ο πρώτος που στήνει τη βάση είναι ο διαχειριστής της. Όσο κανένα
          // δικαίωμα δεν επιβάλλεται η σήμανση δεν αλλάζει τίποτα στη χρήση —
          // διορθώνεται από την οθόνη «Χρήστες».
          //
          // Κριτήριο είναι τα **χρησιμοποιήσιμα** προφίλ, όχι όλα όσα υπάρχουν:
          // βάση όπου έχουν απενεργοποιηθεί τα πάντα δεν έχει κανέναν να ρωτηθεί
          // «ποιος είναι ο διαχειριστής;», οπότε αυτός που συστήνεται τώρα είναι
          // η μόνη διέξοδος. Όταν υπάρχουν ενεργά προφίλ, η σήμανση ΔΕΝ δίνεται
          // σιωπηλά: την αναλαμβάνει η ρητή ερώτηση στο άνοιγμα της βάσης.
          isAdmin: existing.where((profile) => profile.isActive).isEmpty,
          createdAt: now ?? DateTime.now(),
        ),
        // Πρώτα η ταυτότητα, μετά η καταγραφή: αλλιώς η πρώτη εγγραφή της
        // βάσης θα έγραφε «—» στο «ποιος το έκανε» — τη μόνη εγγραφή για την
        // οποία ξέρουμε με βεβαιότητα ποιος ήταν.
        beforeAudit: CurrentOperator.activate,
      );
    } catch (_) {
      // Το προφίλ δεν γράφτηκε: ο σταθμός δεν μένει «συνδεδεμένος» ως κάποιος
      // που δεν υπάρχει στη βάση.
      CurrentOperator.activate(previous);
      rethrow;
    }
    // Η δημιουργία είναι κι αυτή ρητή επιλογή: ο σταθμός πρέπει να τη θυμάται
    // όπως θυμάται κάθε άλλη.
    await WorkstationOperators.remember(created.displayName);
    return created;
  }

  /// Πρόταση ονόματος για νέο προφίλ: ο λογαριασμός Windows, όπως τον γράφει
  /// το σύστημα. Είναι αφετηρία που ο άνθρωπος διορθώνει, όχι τελική τιμή.
  static String suggestedDisplayName({String? windowsAccount}) {
    final raw = (windowsAccount ?? currentWindowsAccount)?.trim() ?? '';
    if (raw.isEmpty) return '';
    final separator = raw.lastIndexOf('\\');
    return (separator >= 0 ? raw.substring(separator + 1) : raw).trim();
  }
}
