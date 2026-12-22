import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/binding.dart';
import '../support/harness.dart';

Widget page(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  HoverTestBinding();

  engineTest('A press reaches a target outside its parent bounds', (
    tester,
  ) async {
    var taps = 0;
    final probe = Recorder();
    await tester.pumpWidget(
      page(
        Center(
          child: SizedBox(
            width: 100,
            height: 100,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 140,
                  top: 0,
                  child: HoverTarget(
                    recognizers: [probe],
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                      child: const SizedBox(width: 50, height: 50),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const at = Offset(515, 275);
    hover(at);
    expect(probe.enterExit, [
      'enter',
    ], reason: 'engine hover works outside the parent');
    await tester.tapAt(at);
    expect(taps, 1, reason: 'the target is outside the parent');
  });

  engineTest('a capture gives the pointer to its owner only', (tester) async {
    final target = Recorder();
    var hovers = 0;
    var taps = 0;
    await tester.pumpWidget(
      page(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HoverTarget(
              recognizers: [target],
              child: const SizedBox(width: 100, height: 100),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onHover: (_) => hovers++,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
          ],
        ),
      ),
    );
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 20));
    expect(target.enterExit, ['enter']);
    HoverEngine.instance.capture(
      target.entry!,
      cursor: SystemMouseCursors.grabbing,
    );
    await mouse.moveTo(const Offset(150, 20));
    expect(cursor(), SystemMouseCursors.grabbing);
    await mouse.down(const Offset(150, 20));
    await mouse.up();
    expect((hovers, taps), (0, 0));
    expect(target.buttons, hasLength(2));
    expect(target.samples.last.local, const Offset(150, 20));

    HoverEngine.instance.release(target.entry!);
    await mouse.moveTo(const Offset(151, 20));
    expect(target.enterExit, ['enter', 'exit']);
    expect(target.ends, [HoverCaptureEnd.released]);
    expect(cursor(), SystemMouseCursors.click);
    expect(hovers, 1);
    await mouse.removePointer();
  });
}
