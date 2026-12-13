import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_reachability.dart';
import '../database/database_reconnect.dart';
import '../services/app_restart.dart';

/// Η λωρίδα της νεκρής σύνδεσης: η βάση απαντά, η σύνδεση της εφαρμογής όχι.
///
/// Δική της λωρίδα, και όχι η κόκκινη του χαμένου φακέλου: εκεί η αναμονή
/// έχει νόημα, εδώ ΟΧΙ. Η σύνδεση που κράτησε η εφαρμογή δεν ζωντανεύει ποτέ
/// — μετρήθηκε πάνω από είκοσι λεπτά — οπότε ένα «περίμενε να επανέλθει το
/// δίκτυο» θα ήταν υπόσχεση που δεν πρόκειται να τηρηθεί. Δύο διέξοδοι, και
/// η λέξη της καθεμιάς είναι και το κουμπί της: η επανασύνδεση, που κρατά
/// ό,τι είναι ανοιχτό στην οθόνη, και η επανεκκίνηση, αν εκείνη δεν πετύχει.
class StaleConnectionBanner extends ConsumerStatefulWidget {
  const StaleConnectionBanner({super.key, this.onRestart, this.onReconnect});

  /// Τι κάνει ο σύνδεσμος «Επανεκκινήστε». Αντικαθίσταται στα τεστ· στην
  /// εφαρμογή είναι η κανονική επανεκκίνηση, που κλείνει όπως με το «Χ».
  final Future<void> Function()? onRestart;

  /// Τι κάνει ο σύνδεσμος «Επανασύνδεση»· επιστρέφει αν πέτυχε.
  /// Αντικαθίσταται στα τεστ· στην εφαρμογή είναι η [reconnectDatabase].
  final Future<bool> Function()? onReconnect;

  @override
  ConsumerState<StaleConnectionBanner> createState() =>
      _StaleConnectionBannerState();
}

class _StaleConnectionBannerState extends ConsumerState<StaleConnectionBanner> {
  late final TapGestureRecognizer _restartTap = TapGestureRecognizer()
    ..onTap = _restart;
  late final TapGestureRecognizer _reconnectTap = TapGestureRecognizer()
    ..onTap = _reconnect;

  /// Όσο τρέχει η επανασύνδεση ο σύνδεσμος γράφει «Επανασύνδεση…» και δεν
  /// πατιέται: ένα δεύτερο κλικ δεν ξεκινά δεύτερη πάνω στη μισή πρώτη.
  bool _reconnecting = false;

  @override
  void dispose() {
    _restartTap.dispose();
    _reconnectTap.dispose();
    super.dispose();
  }

  Future<void> _reconnect() async {
    if (_reconnecting) return;
    // Πιάνεται πριν από την αναμονή: σε επιτυχία η λωρίδα σβήνει, και το
    // μήνυμα πρέπει να φτάσει μετά τον θάνατό της.
    final messenger = ScaffoldMessenger.of(context);
    final reconnect =
        widget.onReconnect ??
        () =>
            reconnectDatabase(ref.read(databaseReachabilityProvider.notifier));
    setState(() => _reconnecting = true);
    var ok = false;
    try {
      ok = await reconnect();
    } catch (_) {
      ok = false;
    }
    if (mounted) setState(() => _reconnecting = false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Η σύνδεση με τη βάση αποκαταστάθηκε.'
              : 'Η επανασύνδεση δεν πέτυχε — επανεκκινήστε την εφαρμογή.',
        ),
      ),
    );
  }

  Future<void> _restart() async {
    try {
      await (widget.onRestart ?? restartApplication)();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Η αυτόματη επανεκκίνηση δεν ήταν δυνατή. Κλείστε και ανοίξτε ξανά την εφαρμογή.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: Colors.black87, fontWeight: FontWeight.w600);
    final linkStyle = style?.copyWith(
      fontWeight: FontWeight.w800,
      decoration: TextDecoration.underline,
    );
    return Material(
      color: Colors.deepOrange.shade300,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const Icon(
              Icons.link_off_outlined,
              size: 20,
              color: Colors.black87,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                key: const ValueKey('database_stale_connection_banner'),
                TextSpan(
                  style: style,
                  children: [
                    const TextSpan(
                      text:
                          'Η σύνδεση με τη βάση χάθηκε μετά από διακοπή του '
                          'δικτύου και ΔΕΝ επανέρχεται μόνη της. Ο φάκελος '
                          'απαντά κανονικά — φταίει η σύνδεση αυτής της '
                          'εφαρμογής. ',
                    ),
                    if (_reconnecting)
                      TextSpan(text: 'Επανασύνδεση…', style: linkStyle)
                    else
                      TextSpan(
                        text: 'Επανασύνδεση',
                        style: linkStyle,
                        mouseCursor: SystemMouseCursors.click,
                        recognizer: _reconnectTap,
                      ),
                    const TextSpan(text: ' ή '),
                    TextSpan(
                      text: 'Επανεκκινήστε',
                      style: linkStyle,
                      mouseCursor: SystemMouseCursors.click,
                      recognizer: _restartTap,
                    ),
                    const TextSpan(
                      text:
                          ' την εφαρμογή · Εν τω μεταξύ ό,τι γράψατε μπορεί '
                          'να μην αποθηκεύτηκε.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
