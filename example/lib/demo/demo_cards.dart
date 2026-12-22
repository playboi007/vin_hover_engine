import 'package:flutter/material.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

const inkColor = Color(0xFF1B2430);
const pageColor = Color(0xFFE6E9EC);
const tealColor = Color(0xFF14505C);
const amberColor = Color(0xFFF4B942);
const rustColor = Color(0xFFB5482B);

class FrontCard extends StatelessWidget {
  const FrontCard({super.key, required this.onLink, this.linkButtonKey});

  final VoidCallback onLink;
  final Key? linkButtonKey;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: DotGridPainter(),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.pan_tool_alt_outlined,
              color: Colors.white,
              size: 30,
            ),
            const Spacer(),
            const Text(
              'Rest your pointer here',
              style: TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            // A target with no recognizers. It covers the card, so a dwell on
            // this spot does not start the dwell morph.
            HoverTarget(
              debugName: 'link spot',
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                decoration: BoxDecoration(
                  color: const Color(0x26FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Clicking here will start the link animation',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: linkButtonKey,
                      onPressed: onLink,
                      style: FilledButton.styleFrom(
                        backgroundColor: amberColor,
                        foregroundColor: inkColor,
                      ),
                      child: const Text('Link'),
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

class DotGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = tealColor);
    final dot = Paint()..color = const Color(0x33FFFFFF);
    for (var y = 12.0; y < size.height; y += 16) {
      for (var x = 12.0; x < size.width; x += 16) {
        canvas.drawCircle(Offset(x, y), 1.6, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BackCard extends StatelessWidget {
  const BackCard({super.key, required this.onUnlink, this.unlinkButtonKey});

  final VoidCallback onUnlink;
  final Key? unlinkButtonKey;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: amberColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                HoverTarget(
                  debugName: 'unlink icon',
                  child: IconButton(
                    key: unlinkButtonKey,
                    onPressed: onUnlink,
                    tooltip: 'Unlink and go back',
                    color: inkColor,
                    icon: const Icon(Icons.link_off),
                  ),
                ),
                const Text(
                  'Back widget',
                  style: TextStyle(
                    color: inkColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Text(
                'Stay still to grab me',
                style: TextStyle(
                  color: inkColor,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(
                children: [
                  for (final c in const [inkColor, tealColor, rustColor])
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      width: 46,
                      height: 10,
                      decoration: BoxDecoration(
                        color: c,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
