import 'package:flutter/material.dart';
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
}
