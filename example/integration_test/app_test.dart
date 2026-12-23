/// The demo in a real window, with real frames and a real clock:
///
///     flutter drive --driver=test_driver/integration_test.dart \
///         --target=integration_test/app_test.dart -d macos
///
/// `flutter test integration_test` cannot run it, because that creates its own
/// binding first.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';
import 'package:vin_hover_engine_example/demo/demo_page.dart';
import 'package:vin_hover_engine_example/demo/self_test.dart';
import 'package:vin_hover_engine_example/morph/morph_surface.dart';

/// The binding of the test and the binding of the engine in one.
class HoverIntegrationBinding extends IntegrationTestWidgetsFlutterBinding
    with HoverBindingMixin {}

void main() {
  HoverIntegrationBinding()
    // Frames and pointer events as in a normal app.
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive
    ..shouldPropagateDevicePointerEvents = true;

  testWidgets('the self-test of the demo passes', (tester) async {
    await tester.pumpWidget(const DemoApp());
    await tester.pumpAndSettle();
    final surface = tester.widget<MorphSurface>(find.byType(MorphSurface));
    final results = <String>[];
    await MorphSelfTest(
      morph: surface.controller,
      linkButtonKey: DemoKeys.linkButton,
      unlinkButtonKey: DemoKeys.unlinkButton,
    ).run((r) => results.add('${r.passed} ${r.name}: ${r.detail}'));
    expect(results, hasLength(5));
    expect(results, everyElement(startsWith('true')));
  });

  testWidgets('a rest, a link, a press outside the parent, and a drop', (
    tester,
  ) async {
    final events = <String>[];
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(100),
            child: SizedBox(
              width: 100,
              height: 100,
              // The target is painted completely outside this box.
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 150,
                    child: HoverTarget(
                      recognizers: const [
                        Dwell(),
                        Link(
                          after: Dwell,
                          time: Duration(milliseconds: 200),
                        ),
                      ],
                      onEvent: (event) => events.add('${event.runtimeType}'),
                      child: GestureDetector(
                        onTap: () => taps++,
                        child: const ColoredBox(
                          color: Colors.teal,
                          child: SizedBox(width: 100, height: 100),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(300, 150));
    await mouse.down(const Offset(300, 150));
    await mouse.up();
    expect(taps, 1);
    expect(events, ['HoverEntered']);

    await mouse.moveTo(const Offset(320, 150));
    await tester.pump(const Duration(milliseconds: 1000));
    expect(events.skip(1), ['DwellStarted', 'DwellEnded', 'LinkStarted']);
    events.clear();
    await mouse.moveTo(const Offset(500, 400));
    await mouse.down(const Offset(500, 400));
    await mouse.up();
    expect(events, ['LinkEnded', 'CaptureEnded', 'HoverExited']);
    expect(taps, 1);
  });

  testWidgets('the macOS plugin is there', (tester) async {
    final reply = await tester.binding.defaultBinaryMessenger.send(
      'vin_hover_engine/pressure',
      ByteData(1),
    );
    expect(reply?.lengthInBytes, 1);
  }, skip: kIsWeb || defaultTargetPlatform != TargetPlatform.macOS);
}
