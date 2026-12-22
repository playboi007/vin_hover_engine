import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import 'demo_cards.dart';

/// Buttons that glow when the pointer comes nearer, anywhere in this panel.
class GlowButtons extends StatelessWidget {
  const GlowButtons({super.key});

  @override
  Widget build(BuildContext context) => HoverRegion(
    child: Container(
      height: 110,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: inkColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GlowButton('Near', color: amberColor),
          GlowButton('Nearer', color: Color(0xFF6FD3E3)),
          GlowButton('Here', color: Color(0xFFFF8A65)),
        ],
      ),
    ),
  );
}

class GlowButton extends StatelessWidget {
  const GlowButton(this.label, {super.key, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => HoverTarget(
    debugName: label,
    recognizers: const [Approach.inRegion()],
    // This runs one time. The painter listens to the engine.
    builder: (context, hover, child) =>
        CustomPaint(painter: GlowPainter(hover.state, color), child: child),
    child: TextButton(
      onPressed: () {},
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      child: Text(label),
    ),
  );
}

/// A light on the border that follows the pointer.
class GlowPainter extends CustomPainter {
  GlowPainter(this.state, this.color) : super(repaint: state);

  final ValueListenable<HoverState> state;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final hover = state.value;
    final light = hover.proximity * hover.proximity;
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(20),
    );
    canvas.drawRRect(shape, Paint()..color = const Color(0x14FFFFFF));
    if (light == 0) return;
    // A trackpad with Force Touch fills the button: a click to one third, a
    // deep click completely.
    final force = math.min((hover.stage + hover.pressure) / 3, 1.0);
    canvas.drawRRect(
      shape,
      Paint()..color = color.withValues(alpha: .8 * force),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..color = color.withValues(alpha: .5 * light)
        ..maskFilter = MaskFilter.blur(BlurStyle.outer, 18 * light),
    );
    canvas.drawRRect(
      shape.deflate(.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = ui.Gradient.radial(hover.local, 90 + 60 * light, [
          color.withValues(alpha: light),
          color.withValues(alpha: .15 * light),
        ]),
    );
  }

  @override
  bool shouldRepaint(GlowPainter old) =>
      old.state != state || old.color != color;
}
