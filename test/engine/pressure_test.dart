import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const box = SizedBox(width: 100, height: 100);
const center = Offset(50, 50);

/// Writes the pressure of each update.
class Pressures extends HoverRecognizer {
  const Pressures(this.list);
  final List<(double, double)> list;
  @override
  bool get passive => true;
  @override
  HoverRecognizerState createState() => _PressuresState();
}

class _PressuresState extends HoverRecognizerState<Pressures> {
  @override
  void onUpdate(HoverContext c) =>
      recognizer.list.add((c.local.dx, c.pressure));
}

void main() {
  final engine = HoverEngine.instance;
  late HoverController hover;
  setUp(() => hover = HoverController());
  tearDown(() => hover.dispose());

  Widget target({
    List<HoverRecognizer> recognizers = const [],
    ValueChanged<HoverEvent>? onEvent,
  }) => page(
    HoverTarget(
      controller: hover,
      recognizers: recognizers,
      onEvent: onEvent,
      child: box,
    ),
  );
  (double, int) value() =>
      (hover.state.value.pressure, hover.state.value.stage);

  // This must be the first test: the engine connects itself only one time.
  testWidgets('the macOS plugin sends the pressure', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    const name = 'vin_hover_engine/pressure';
    final messenger = tester.binding.defaultBinaryMessenger;
    var starts = 0;
    messenger.setMockMessageHandler(name, (_) async {
      starts++;
      return null;
    });
    await tester.pumpWidget(target());
    expect(starts, 1);
    await tester.pumpWidget(
      page(Row(children: const [HoverTarget(child: box)])),
    );
    await tester.pumpWidget(target());
    expect(starts, 1);

    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    Future<void> send(List<double> values) => messenger.handlePlatformMessage(
      name,
      Float64List.fromList(values).buffer.asByteData(),
      (_) {},
    );
    await send([1234.5, .25, 1]);
    await tester.pump(ms(1));
    expect(value(), (.25, 1));
    await send([1234.6, .5]);
    await tester.pump(ms(1));
    expect(value(), (.25, 1), reason: 'not a message of the plugin');
    messenger.setMockMessageHandler(name, null);
    debugDefaultTargetPlatformOverride = null;
  }, skip: kIsWeb);

  testWidgets('it stays while a button is down, and ends after it', (
    tester,
  ) async {
    await tester.pumpWidget(target());
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    await gesture.down(center);
    expect(value(), (0, 0), reason: 'a click with no sensor');
    engine.addPressure(.5, stage: 1);
    await tester.pump(ms(1));
    expect(value(), (.5, 1));
    final clock = engine.clock;
    addTearDown(() => engine.clock = clock);
    var asked = 0;
    engine.clock = () {
      asked++;
      return clock();
    };
    await tester.pump(ms(5000));
    expect(asked, lessThan(10), reason: 'nothing happens, so nobody works');
    await gesture.moveTo(center + const Offset(1, 0));
    expect(value(), (.5, 1), reason: 'the finger presses in the same way');
    engine.addPressure(.5, stage: 2);
    await tester.pump(ms(1));
    expect(value(), (.5, 2));
    engine.addPressure(.1, stage: 2);
    await tester.pump(ms(1));
    expect(value(), (.1, 2));
    await gesture.up();
    expect(value(), (.1, 2), reason: 'the next value can still come');
    await tester.pump(ms(99));
    expect(value(), (0, 0));
    await gesture.down(center);
    expect(value(), (0, 0), reason: 'the old value does not come back');
    await gesture.up();
  });

  testWidgets('without a button, a value lasts 100 ms', (tester) async {
    await tester.pumpWidget(target());
    await (await mouse(tester)).moveTo(center);
    for (final pressure in [.2, .4]) {
      engine.addPressure(pressure, stage: 0);
      await tester.pump(ms(60));
      expect(value(), (pressure, 0));
    }
    await tester.pump(ms(39));
    expect(value(), (.4, 0));
    await tester.pump(ms(1));
    expect(value(), (0, 0));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('it does not search, move or start a new rest', (tester) async {
    final log = EventLog();
    var tests = 0;
    await tester.pumpWidget(
      Stack(
        textDirection: TextDirection.ltr,
        children: [
          target(recognizers: const [Dwell()], onEvent: log.call),
          _CountHitTests(() => tests++),
        ],
      ),
    );
    await (await mouse(tester)).moveTo(center);
    tests = 0;
    for (var i = 1; i <= 34; i++) {
      engine.addPressure(i / 40, stage: 0);
      await tester.pump(ms(10));
    }
    expect(tests, 0);
    expect(hover.state.value.speed, 0);
    expect(log.take(), ['HoverEntered']);
    await tester.pump(ms(10));
    expect(log.take(), ['DwellStarted']);
  });

  testWidgets('after a slow frame, each movement has its own pressure', (
    tester,
  ) async {
    final list = <(double, double)>[];
    await tester.pumpWidget(target(recognizers: [Pressures(list)]));
    final gesture = await mouse(tester);
    var time = 5000;
    Future<void> move(double x, {int after = 0}) async =>
        gesture.moveTo(Offset(x, 50), timeStamp: ms(time + after));
    // The engine learns both clocks. They have different zero points.
    await move(10);
    engine.addPressure(.1, stage: 0, time: 77.0);
    await tester.pump(ms(1));
    expect(list, [(10, 0), (10, .1)]);

    // The app is busy for 60 ms. Then all pressures come first.
    list.clear();
    await tester.pump(ms(59));
    engine
      ..addPressure(.2, stage: 0, time: 77.02)
      ..addPressure(.3, stage: 0, time: 77.04)
      ..addPressure(.4, stage: 0, time: 77.06);
    await move(20, after: 21);
    await move(30, after: 41);
    await move(40, after: 60);
    expect(list, [(20, .2), (30, .3), (40, .4)]);
    list.clear();
    await tester.pump(ms(1));
    expect(list.where((v) => v.$2 != .4), isEmpty);
    time++;
  });

  testWidgets('a recognizer gets each new pressure and each new stage', (
    tester,
  ) async {
    final list = <(double, double)>[];
    await tester.pumpWidget(target(recognizers: [Pressures(list)]));
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    await gesture.down(center);
    await tester.pump(ms(1));
    list.clear();
    for (final (pressure, stage) in [(.5, 1), (.5, 1), (.5, 2), (.6, 2)]) {
      engine.addPressure(pressure, stage: stage);
      await tester.pump(ms(1));
    }
    expect(list, [(50, .5), (50, .5), (50, .6)]);
    await gesture.up();
  });

  testWidgets('only the mouse gets it, and only while it is on the target', (
    tester,
  ) async {
    await tester.pumpWidget(target(recognizers: const [Approach(200)]));
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(150, 50));
    await gesture.down(const Offset(150, 50));
    engine.addPressure(.5, stage: 1);
    await tester.pump(ms(1));
    expect(hover.state.value.distance, 50);
    expect(value(), (0, 0));
    await gesture.moveTo(center);
    expect(value(), (.5, 1));
    await gesture.moveTo(const Offset(150, 50));
    expect(value(), (0, 0));
    await gesture.up();
    await gesture.removePointer();

    // A finger was the last pointer, but the mouse gets the pressure.
    final other = await mouse(tester);
    await other.moveTo(center);
    final finger = await tester.startGesture(const Offset(500, 500));
    engine.addPressure(7, stage: 1);
    await tester.pump(ms(1));
    expect(value(), (1, 1));
    await finger.up();
    await other.removePointer();

    await finger.down(center);
    engine.addPressure(.7, stage: 1);
    await tester.pump(ms(1));
    expect(value(), (0, 0));
    await finger.up();
    await tester.pump(ms(200));
  });

  testWidgets('a pressure before the first movement is not lost', (
    tester,
  ) async {
    await tester.pumpWidget(target());
    engine.addPressure(.5, stage: 0);
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    expect(value(), (.5, 0));
    await tester.pump(ms(100));
    expect(value(), (0, 0));
  });

  testWidgets('a clock that goes back is no problem', (tester) async {
    await tester.pumpWidget(target());
    await (await mouse(tester)).moveTo(center);
    engine.addPressure(.5, stage: 0);
    await tester.pump(ms(1));
    final clock = engine.clock;
    addTearDown(() => engine.clock = clock);
    engine.clock = () => clock() - 1000;
    engine.addPressure(.7, stage: 0);
    await tester.pump(ms(1));
    expect(value(), (.7, 0));
    await tester.pump(ms(100));
    expect(value(), (0, 0));
  });

  testWidgets('a finger or a pen brings its own pressure', (tester) async {
    await tester.pumpWidget(target());
    Future<void> send(PointerEvent event) => tester.sendEventToBinding(event);
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.stylus]) {
      await send(
        PointerDownEvent(
          pointer: 70,
          kind: kind,
          position: center,
          pressure: 2,
          pressureMin: 1,
          pressureMax: 5,
        ),
      );
      expect(value(), (.25, 1));
      await send(
        PointerMoveEvent(
          pointer: 70,
          kind: kind,
          position: center,
          pressure: 5,
          pressureMin: 1,
          pressureMax: 5,
        ),
      );
      expect(value(), (1, 1));
      await send(PointerUpEvent(pointer: 70, kind: kind, position: center));
      expect(value(), (0, 0));
      if (kind == PointerDeviceKind.stylus) {
        await send(PointerRemovedEvent(kind: kind));
      }
    }
    // A pen above the screen.
    await send(
      const PointerHoverEvent(
        kind: PointerDeviceKind.stylus,
        position: center,
        pressureMin: 0,
        pressureMax: 5,
      ),
    );
    expect(hover.state.value.isHovered, isTrue);
    expect(value(), (0, 0));
    await send(const PointerRemovedEvent(kind: PointerDeviceKind.stylus));

    // A screen with no sensor, and a browser that tells 0.5 for a mouse.
    final finger = await tester.startGesture(center);
    expect(value(), (0, 0));
    await finger.up();
    await send(
      const PointerDownEvent(
        pointer: 71,
        kind: PointerDeviceKind.mouse,
        position: center,
        pressure: .5,
        pressureMin: 0,
      ),
    );
    expect(hover.state.value.isPressed, isTrue);
    expect(value(), (0, 0));
    await send(
      const PointerUpEvent(
        pointer: 71,
        kind: PointerDeviceKind.mouse,
        position: center,
      ),
    );
    await send(const PointerRemovedEvent(kind: PointerDeviceKind.mouse));
  });
}

/// Counts how often Flutter looks for something at a position.
class _CountHitTests extends LeafRenderObjectWidget {
  const _CountHitTests(this.onHitTest);
  final VoidCallback onHitTest;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCount(onHitTest);
}

class _RenderCount extends RenderBox {
  _RenderCount(this.onHitTest);
  final VoidCallback onHitTest;
  @override
  bool get sizedByParent => true;
  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    onHitTest();
    return false;
  }
}
