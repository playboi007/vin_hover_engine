import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import 'demo_cards.dart';

/// Fly across a card and it turns over in that direction. Stop on it suddenly
/// and it catches the pointer.
class FlickCards extends StatelessWidget {
  const FlickCards({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    spacing: 12,
    children: [
      Expanded(child: FlickCard(color: tealColor)),
      Expanded(child: FlickCard(color: amberColor)),
      Expanded(child: FlickCard(color: Color(0xFFFF8A65))),
    ],
  );
}

class FlickCard extends StatefulWidget {
  const FlickCard({super.key, required this.color});

  final Color color;

  @override
  State<FlickCard> createState() => _FlickCardState();
}

class _FlickCardState extends State<FlickCard> with TickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  AxisDirection _direction = AxisDirection.right;
  String _label = 'Flick';

  @override
  void dispose() {
    _turn.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _onEvent(HoverEvent event) {
    switch (event) {
      case FlickedAcross():
        setState(() {
          _direction = event.direction;
          _label = 'Across';
        });
        _turn.forward(from: 0);
      case FlickedTo():
        setState(() => _label = 'Caught');
        _pulse.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => HoverTarget(
    debugName: 'Flick card',
    recognizers: const [FlickTo(), FlickAcross()],
    onEvent: _onEvent,
    child: AnimatedBuilder(
      animation: Listenable.merge([_turn, _pulse]),
      builder: (context, child) {
        final turn = Curves.easeOutCubic.transform(_turn.value) * 2 * math.pi;
        final transform = Matrix4.identity()..setEntry(3, 2, 0.002);
        switch (_direction) {
          case AxisDirection.right:
            transform.rotateY(turn);
          case AxisDirection.left:
            transform.rotateY(-turn);
          case AxisDirection.up:
            transform.rotateX(turn);
          case AxisDirection.down:
            transform.rotateX(-turn);
        }
        return Transform(
          alignment: Alignment.center,
          transform: transform,
          child: Transform.scale(
            scale: 1 + .08 * math.sin(_pulse.value * math.pi),
            child: child,
          ),
        );
      },
      child: Container(
        height: 80,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          _label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
