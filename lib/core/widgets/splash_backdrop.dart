import 'package:flutter/material.dart';

import '../init/startup_splash_artwork.dart';

/// Το σκοτεινό χρώμα πίσω από την εικόνα, όσο εκείνη φορτώνει.
const Color kSplashBaseColor = Color(0xFF15101F);

/// Το φόντο των οθονών εκκίνησης και κλεισίματος: η εικόνα (ή η χρωματική
/// εφεδρεία) και από πάνω η σκίαση που κρατά τα γράμματα ευανάγνωστα.
///
/// Κοινό για τις δύο οθόνες ώστε να μοιάζουν πάντα μεταξύ τους: μια αλλαγή
/// στη σκίαση ή στην εφεδρεία φτάνει και στις δύο.
class SplashBackdrop extends StatelessWidget {
  const SplashBackdrop({super.key, required this.artwork});

  /// `null` όσο η επιλογή δεν έχει τελειώσει — φαίνεται μόνο η σκίαση.
  final SplashArtwork? artwork;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _SplashBackground(artwork: artwork),
        const _ReadabilityVeil(),
      ],
    );
  }
}

/// Η εικόνα, ή η χρωματική εναλλαγή όταν εικόνα δεν υπάρχει.
class _SplashBackground extends StatelessWidget {
  const _SplashBackground({required this.artwork});

  final SplashArtwork? artwork;

  @override
  Widget build(BuildContext context) {
    final current = artwork;
    if (current == null) return const SizedBox.shrink();

    if (current.isImage) {
      return Image.asset(
        current.assetPath!,
        fit: BoxFit.cover,
        // Μια εικόνα που δεν αποκωδικοποιείται δεν ρίχνει την οθόνη: η
        // εφεδρεία μπαίνει στη θέση της.
        errorBuilder: (_, _, _) =>
            const _GradientBackground(colors: kSplashFallbackGradients),
      );
    }
    return _GradientBackground(colors: [current.gradientColors!]);
  }
}

class _GradientBackground extends StatelessWidget {
  const _GradientBackground({required this.colors});

  /// Μία ή περισσότερες παλέτες· χρησιμοποιείται πάντα η πρώτη.
  final List<List<Color>> colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.first,
        ),
      ),
    );
  }
}

/// Σκοτεινιάζει την κάτω αριστερή γωνία ώστε τα γράμματα να διαβάζονται πάνω
/// σε οποιαδήποτε εικόνα, όσο φωτεινή κι αν είναι.
class _ReadabilityVeil extends StatelessWidget {
  const _ReadabilityVeil();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.96, 1),
          radius: 1.25,
          colors: [Color(0xD90A0612), Color(0xB80A0612), Color(0x000A0612)],
          stops: [0, 0.34, 0.68],
        ),
      ),
    );
  }
}
