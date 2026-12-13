import 'dart:async';
// ignore: unnecessary_import
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../init/startup_splash_artwork.dart';
import '../services/shutdown_coordinator.dart';
import 'splash_backdrop.dart';

/// Ο επιλογέας εικόνας του κλεισίματος: δικός του φάκελος, χωρίς μνήμη της
/// προηγούμενης (δες [SplashArtworkPicker.remembersChoice]).
const SplashArtworkPicker kShutdownArtworkPicker = SplashArtworkPicker(
  folder: kShutdownAssetFolder,
  remembersChoice: false,
);

/// Πλήρους οθόνης πρόοδος κλεισίματος — χωρίς κουμπιά.
///
/// Στο ύφος της οθόνης εκκίνησης: μια εικόνα από το [kShutdownAssetFolder]
/// στο φόντο, και τα βήματα πάνω στη σκοτεινή αριστερή πλευρά της.
class ShutdownProgressScreen extends StatefulWidget {
  const ShutdownProgressScreen({
    super.key,
    required this.events,
    this.stepLabels = ShutdownCoordinator.stepLabels,
    this.now,
    this.artworkPicker = kShutdownArtworkPicker,
  });

  final Stream<ShutdownStepEvent> events;
  final List<String> stepLabels;
  final DateTime Function()? now;
  final SplashArtworkPicker artworkPicker;

  @override
  State<ShutdownProgressScreen> createState() => _ShutdownProgressScreenState();
}

class _ShutdownProgressScreenState extends State<ShutdownProgressScreen> {
  late final List<_StepUiState> _steps;
  StreamSubscription<ShutdownStepEvent>? _subscription;
  Timer? _ticker;
  int? _runningIndex;
  DateTime? _runningStartedAt;
  SplashArtwork? _artwork;

  @override
  void initState() {
    super.initState();
    _steps = [
      for (final label in widget.stepLabels) _StepUiState(label: label),
    ];
    _subscription = widget.events.listen(_onEvent);
    _loadArtwork();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_runningIndex != null && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  /// Η οθόνη στήνεται αόρατη από την αρχή του κλεισίματος, οπότε η εικόνα
  /// έχει συνήθως φορτώσει πριν φανεί. Ό,τι κι αν πάει στραβά, ο επιλογέας
  /// επιστρέφει χρωματική εφεδρεία — το κλείσιμο δεν περιμένει ποτέ εικόνα.
  Future<void> _loadArtwork() async {
    final artwork = await widget.artworkPicker.pick();
    if (mounted) setState(() => _artwork = artwork);
  }

  void _onEvent(ShutdownStepEvent event) {
    if (!mounted) return;
    if (event.stepIndex < 0 || event.stepIndex >= _steps.length) return;

    setState(() {
      final step = _steps[event.stepIndex];
      if (event.phase == ShutdownStepPhase.started) {
        step.status = _StepStatus.running;
        _runningIndex = event.stepIndex;
        _runningStartedAt = (widget.now ?? DateTime.now)();
        step.elapsedMs = 0;
      } else if (event.phase == ShutdownStepPhase.completed) {
        step.status = _StepStatus.completed;
        step.elapsedMs = event.durationMs ?? step.elapsedMs;
        if (_runningIndex == event.stepIndex) {
          _runningIndex = null;
          _runningStartedAt = null;
        }
      } else if (event.phase == ShutdownStepPhase.failed) {
        step.status = _StepStatus.failed;
        step.elapsedMs = event.durationMs ?? step.elapsedMs;
        if (_runningIndex == event.stepIndex) {
          _runningIndex = null;
          _runningStartedAt = null;
        }
      } else if (event.phase == ShutdownStepPhase.interrupted) {
        step.status = _StepStatus.interrupted;
        if (_runningIndex == event.stepIndex) {
          _runningIndex = null;
          _runningStartedAt = null;
        }
      }
    });
  }

  int _liveElapsedMs(int index) {
    final step = _steps[index];
    if (step.status != _StepStatus.running ||
        _runningIndex != index ||
        _runningStartedAt == null) {
      return step.elapsedMs ?? 0;
    }
    final now = (widget.now ?? DateTime.now)();
    return now.difference(_runningStartedAt!).inMilliseconds.clamp(0, 1 << 30);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kSplashBaseColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          SplashBackdrop(artwork: _artwork),
          const Align(
            alignment: Alignment(-0.94, -0.62),
            child: _ShutdownHeading(),
          ),
          Align(
            alignment: const Alignment(-0.94, 0.92),
            child: FractionallySizedBox(
              widthFactor: 0.44,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    _ShutdownStepLine(
                      label: _steps[i].label,
                      status: _steps[i].status,
                      elapsedMs: _liveElapsedMs(i),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Σκιά που κρατά τα λευκά γράμματα ευανάγνωστα πάνω σε κάθε εικόνα.
const List<Shadow> _textShadows = [
  Shadow(color: Color(0xD9000000), blurRadius: 6),
  Shadow(color: Color(0x80000000), blurRadius: 22),
];

class _ShutdownHeading extends StatelessWidget {
  const _ShutdownHeading();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Κλείσιμο εφαρμογής',
          style: TextStyle(
            color: Colors.white,
            fontSize: 23,
            fontWeight: FontWeight.w600,
            shadows: _textShadows,
          ),
        ),
        SizedBox(height: 4),
        Text(
          'Ολοκληρώνονται τα βήματα τερματισμού…',
          style: TextStyle(
            color: Color(0xCCFFFFFF),
            fontSize: 13,
            shadows: _textShadows,
          ),
        ),
      ],
    );
  }
}

enum _StepStatus { pending, running, completed, failed, interrupted }

class _StepUiState {
  _StepUiState({required this.label});

  final String label;
  _StepStatus status = _StepStatus.pending;
  int? elapsedMs;
}

/// Μία γραμμή βήματος: εικονίδιο, διατύπωση, και **αμέσως δίπλα** ο χρόνος
/// του — όχι στην άκρη της οθόνης, όπου το μάτι έπρεπε να τον ψάξει.
class _ShutdownStepLine extends StatelessWidget {
  const _ShutdownStepLine({
    required this.label,
    required this.status,
    required this.elapsedMs,
  });

  final String label;
  final _StepStatus status;
  final int elapsedMs;

  @override
  Widget build(BuildContext context) {
    final color = _colorFor(status);
    final icon = switch (status) {
      _StepStatus.pending => Icons.circle_outlined,
      _StepStatus.running => Icons.hourglass_top,
      _StepStatus.completed => Icons.check_circle,
      _StepStatus.failed || _StepStatus.interrupted => Icons.cancel,
    };
    final note = switch (status) {
      _StepStatus.pending => null,
      _StepStatus.running => _formatElapsed(elapsedMs),
      _StepStatus.completed => elapsedMs > 0 ? _formatElapsed(elapsedMs) : null,
      _StepStatus.failed || _StepStatus.interrupted => 'διακόπηκε',
    };
    final running = status == _StepStatus.running;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color, shadows: _textShadows),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 14,
                height: 1.35,
                fontWeight: running ? FontWeight.w600 : FontWeight.w400,
                shadows: _textShadows,
              ),
            ),
          ),
          if (note != null) ...[
            const SizedBox(width: 10),
            Text(
              note,
              style: TextStyle(
                color: status == _StepStatus.completed
                    ? const Color(0x99FFFFFF)
                    : color,
                fontSize: 13,
                height: 1.35,
                fontFeatures: const [FontFeature.tabularFigures()],
                shadows: _textShadows,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Color _colorFor(_StepStatus status) => switch (status) {
    _StepStatus.pending => const Color(0x75FFFFFF),
    _StepStatus.running => Colors.white,
    _StepStatus.completed => const Color(0xD9FFFFFF),
    _StepStatus.failed || _StepStatus.interrupted => const Color(0xFFFFB4AB),
  };

  static String _formatElapsed(int ms) {
    final totalSeconds = ms ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    final frac = ((ms % 1000) / 100).floor();
    if (minutes > 0) {
      return '$minutes:${seconds.toString().padLeft(2, '0')}.${frac}s';
    }
    return '$seconds.${frac}s';
  }
}

/// Προγραμματίζει εμφάνιση οθόνης προόδου μόνο αν το κλείσιμο αργεί.
///
/// Επιστρέφει το [Timer]· ακυρώστε το όταν το κλείσιμο ολοκληρωθεί νωρίτερα.
Timer scheduleShutdownProgressReveal({
  Duration delay = ShutdownCoordinator.progressRevealDelay,
  required void Function() onReveal,
  required bool Function() isShutdownStillRunning,
}) {
  return Timer(delay, () {
    if (isShutdownStillRunning()) {
      onReveal();
    }
  });
}
