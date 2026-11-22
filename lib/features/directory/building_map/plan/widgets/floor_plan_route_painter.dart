import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../floor_plan_item_info.dart';
import '../floor_plan_view_transform.dart';

/// Το χρώμα της οπτικής ίνας στον χάρτη: πορτοκαλί, όπως ο μανδύας της
/// (προσχέδιο Α, απόφαση Διευθυντή 17/11/2026). Ο χαλκός μένει στο κύριο
/// χρώμα του θέματος.
const Color kFloorPlanFiberColor = Color(0xFFD85A30);

/// Ζωγραφίζει τη διαδρομή μιας πρίζας ή καμπίνας πάνω από τον χάρτη, σε pixel
/// οθόνης: μια ευθεία ως κάθε καμπίνα του ορόφου και ως τη σκάλα ή τον αγωγό
/// προς άλλον όροφο. Ευθεία και όχι η πραγματική πορεία, αφού οι αποστάσεις
/// των καλωδίων δεν καταγράφονται. Όπου φτάνει οπτική ίνα, η ευθεία παίρνει
/// το [kFloorPlanFiberColor].
///
/// Κοινό για τη σχεδίαση και την προβολή του χάρτη.
class FloorPlanRoutePainter extends CustomPainter {
  const FloorPlanRoutePainter({
    required this.view,
    required this.route,
    required this.color,
  });

  final FloorPlanViewTransform view;
  final FloorPlanCableRoute route;
  final Color color;

  @override
  void paint(ui.Canvas canvas, Size size) {
    final from = route.from;
    if (from == null) return;
    Paint paint(Color c) => Paint()
      ..color = c
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final copper = paint(color);
    final fiber = paint(kFloorPlanFiberColor);
    final start = view.toScreen(from);
    var anyCopper = false;
    for (final target in [...route.targets, ?route.riser]) {
      final isFiber = route.fiberIds.contains(target.id);
      anyCopper |= !isFiber;
      final line = isFiber ? fiber : copper;
      final end = view.toScreen(target.center);
      canvas.drawLine(start, end, line);
      canvas.drawCircle(end, 4, line);
    }
    canvas.drawCircle(start, 4, anyCopper ? copper : fiber);
  }

  @override
  bool shouldRepaint(FloorPlanRoutePainter old) =>
      old.view != view || old.route != route || old.color != color;
}
