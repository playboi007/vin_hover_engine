import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';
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

  testWidgets('a deep click fills the button', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: SizedBox(width: 400, child: GlowButtons())),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Here')));
    final button = find.ancestor(
      of: find.text('Here'),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is GlowPainter,
      ),
    );
    Color fill(double alpha) =>
        const Color(0xFFFF8A65).withValues(alpha: alpha);
    await tester.pump();
    expect(
      button,
      paints
        ..rrect()
        ..rrect(color: fill(0)),
    );
    HoverEngine.instance.addPressure(1, stage: 2);
    await tester.pump(const Duration(milliseconds: 1));
    expect(
      button,
      paints
        ..rrect()
        ..rrect(color: fill(.8)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  });
}
