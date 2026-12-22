import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vin_hover_engine_example/demo/glow_buttons.dart';

void main() {
  testWidgets('each button glows more when the pointer comes nearer', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: SizedBox(width: 400, child: GlowButtons())),
      ),
    );
    List<double> glows() => [
      for (final paint in tester.widgetList<CustomPaint>(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is GlowPainter,
        ),
      ))
        (paint.painter! as GlowPainter).state.value.proximity,
    ];
    expect(glows(), [0, 0, 0]);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final panel = tester.getRect(find.byType(GlowButtons));
    var before = glows();
    for (var x = 5.0; x < 60; x += 10) {
      await mouse.moveTo(panel.centerLeft + Offset(x, 0));
      final now = glows();
      for (var i = 1; i < 3; i++) {
        expect(now[i], greaterThan(before[i]));
      }
      before = now;
    }
    await mouse.moveTo(tester.getCenter(find.text('Near')));
    expect(glows()[0], 1);
    expect(glows()[1], greaterThan(glows()[2]));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'only a repaint');

    await mouse.moveTo(Offset.zero);
    expect(glows(), [0, 0, 0]);
  });
}
