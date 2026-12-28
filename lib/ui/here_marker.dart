import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/looks.dart';

/// The blue dot every map app uses for "you are here", with a beam the way the
/// phone points.
class HereMarker extends StatelessWidget {
  const new({required this.pointing, required this.heading, super.key});

  static const size = 128.0;

  /// The way the phone points; null without a compass.
  final ValueListenable<double?> pointing;

  /// The way the device moves; null while standing.
  final double? heading;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Stack(
        alignment: Alignment.center,
        children: [
          ValueListenableBuilder(
            valueListenable: pointing,
            builder: (context, pointing, beam) => switch (pointing ?? heading) {
              null => const SizedBox.shrink(),
              final degrees => Transform.rotate(
                angle: degrees * math.pi / 180,
                child: beam,
              ),
            },
            child: const HereBeam(),
          ),
          Semantics(
            label: S.of(context).myLocation,
            child: const AppPin(color: hereColor, child: SizedBox.shrink()),
          ),
        ],
      ),
    ),
  );
}

/// Light that goes up from the middle and fades.
class HereBeam extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: HereMarker.size,
    child: CustomPaint(painter: _BeamPainter()),
  );
}

class _BeamPainter extends CustomPainter {
  const new();

  static const double _width = math.pi / 3;

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Offset.zero & size;
    canvas.drawArc(
      circle,
      -math.pi / 2 - _width / 2,
      _width,
      true,
      Paint()
        ..shader = RadialGradient(
          colors: [
            hereColor.withValues(alpha: 0.8),
            hereColor.withValues(alpha: 0.5),
            hereColor.withValues(alpha: 0),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(circle),
    );
  }

  @override
  bool shouldRepaint(_BeamPainter oldDelegate) => false;
}
