import 'package:flutter/material.dart';

import '../../../core/init/startup_splash_artwork.dart';

/// Ο φάκελος με τις εικόνες «δεν μένει δουλειά» των Εκκρεμοτήτων.
const String kTasksIdleAssetFolder = 'assets/tasks_idle/';

/// Ο επιλογέας των εικόνων: τυχαία, χωρίς μνήμη της προηγούμενης.
const SplashArtworkPicker kTasksIdleArtworkPicker = SplashArtworkPicker(
  folder: kTasksIdleAssetFolder,
  remembersChoice: false,
);

/// Ένας ικανοποιημένος τεχνικός, με τις άκρες να σβήνουν στο φόντο.
///
/// Η εικόνα διαλέγεται **μία φορά**, όταν εμφανίζεται η άδεια λίστα — όχι σε
/// κάθε σχεδίαση, αλλιώς θα άλλαζε κάτω από τα μάτια του χρήστη. Αν δεν
/// βρεθεί εικόνα, μπαίνει το απλό εικονίδιο που υπήρχε πριν.
class TasksIdleArtwork extends StatefulWidget {
  const TasksIdleArtwork({
    super.key,
    required this.width,
    this.picker = kTasksIdleArtworkPicker,
  });

  /// Το πλάτος της εικόνας· το ύψος ακολουθεί την αναλογία 3:2.
  final double width;

  final SplashArtworkPicker picker;

  @override
  State<TasksIdleArtwork> createState() => _TasksIdleArtworkState();
}

class _TasksIdleArtworkState extends State<TasksIdleArtwork> {
  SplashArtwork? _artwork;

  @override
  void initState() {
    super.initState();
    _pick();
  }

  Future<void> _pick() async {
    final artwork = await widget.picker.pick();
    if (mounted) setState(() => _artwork = artwork);
  }

  @override
  Widget build(BuildContext context) {
    final size = Size(widget.width, widget.width * 2 / 3);
    final artwork = _artwork;
    // Όσο διαλέγεται, ο χώρος μένει κρατημένος: το κείμενο από κάτω δεν
    // πηδά όταν φτάσει η εικόνα.
    if (artwork == null) return SizedBox.fromSize(size: size);
    if (!artwork.isImage) return _fallbackIcon(context, size);

    return SizedBox.fromSize(
      size: size,
      child: _FadedEdges(
        child: Image.asset(
          artwork.assetPath!,
          fit: BoxFit.cover,
          errorBuilder: (context, _, _) => _fallbackIcon(context, size),
        ),
      ),
    );
  }

  static Widget _fallbackIcon(BuildContext context, Size size) {
    return SizedBox.fromSize(
      size: size,
      child: Icon(
        Icons.task_alt_outlined,
        size: 64,
        color: Theme.of(context).colorScheme.outline,
      ),
    );
  }
}

/// Σβήνει απαλά τις τέσσερις άκρες, ώστε η εικόνα να «βυθίζεται» στο φόντο
/// της οθόνης αντί να κάθεται σαν κορνίζα.
class _FadedEdges extends StatelessWidget {
  const _FadedEdges({required this.child});

  final Widget child;

  static const _fade = [
    Color(0x00000000),
    Color(0xFF000000),
    Color(0xFF000000),
    Color(0x00000000),
  ];

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => const LinearGradient(
        colors: _fade,
        stops: [0, 0.2, 0.8, 1],
      ).createShader(rect),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _fade,
          stops: [0, 0.18, 0.78, 1],
        ).createShader(rect),
        child: child,
      ),
    );
  }
}
