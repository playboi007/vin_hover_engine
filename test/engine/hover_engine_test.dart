import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

class Recorder extends HoverRecognizer {
  final events = <String>[];
  final samples = <HoverContext>[];
  final buttons = <PointerEvent>[];
  bool ticking = false;
  int ticks = 0;

  @override
  bool get wantsTicks => ticking;
  @override
  void onEnter(HoverContext c) => events.add('enter');
  @override
  void onExit(HoverContext c) => events.add('exit');
  @override
  void onSample(HoverContext c) {
    events.add('sample');
    samples.add(c);
  }

  @override
  void onButton(PointerEvent event, HoverContext c) => buttons.add(event);
  @override
  void onTick(HoverContext c) => ticks++;
}

void main() {
  final engine = HoverEngine.instance;
  late double time;
  late double Function() oldClock;
  late double oldRadius;
  late int? oldDevice;
  late bool oldBinding;

  setUp(() {
    oldClock = engine.clock;
    oldRadius = engine.dwellRadius;
    oldDevice = engine.exclusiveDevice;
    oldBinding = engine.bindingTapActive;
    time = 1000;
    engine.clock = () => time;
    engine.dwellRadius = 6;
    engine.exclusiveDevice = null;
    engine.bindingTapActive = false;
    engine.ingest(const PointerHoverEvent(position: Offset(10000, 10000)));
    engine.ingest(const PointerRemovedEvent());
    addTearDown(() {
      engine.clock = oldClock;
      engine.dwellRadius = oldRadius;
      engine.exclusiveDevice = oldDevice;
      engine.bindingTapActive = oldBinding;
    });
  });

  Future<void> mount(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: child),
    );
  }

  void engineTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        engine.exclusiveDevice = null;
        engine.ingest(const PointerRemovedEvent());
        time += 2;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  }

  Widget target(Recorder r, {Widget? child}) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.only(left: 100, top: 100),
      child: HoverTarget(
        recognizers: [r],
        child: child ?? const SizedBox(width: 100, height: 100),
      ),
    ),
  );

  void hover(Offset position, {int device = 1}) => engine.ingest(
    PointerHoverEvent(
      position: position,
      device: device,
      timeStamp: Duration(microseconds: (time * 1000000).round()),
    ),
  );

  engineTest('enter sample and exit use target local coordinates', (
    tester,
  ) async {
    final r = Recorder();
    await mount(tester, target(r));
    hover(const Offset(120, 130));
    hover(const Offset(250, 250));
    expect(r.events, ['enter', 'sample', 'exit']);
    expect(r.samples.single.local, const Offset(20, 30));
    expect(r.samples.single.global, const Offset(120, 130));
  });

  engineTest('nested target covers parent until pointer leaves child', (
    tester,
  ) async {
    final parent = Recorder();
    final child = Recorder();
    await mount(
      tester,
      target(
        parent,
        child: SizedBox(
          width: 100,
          height: 100,
          child: Align(
            alignment: Alignment.topLeft,
            child: HoverTarget(
              recognizers: [child],
              child: const SizedBox(width: 40, height: 40),
            ),
          ),
        ),
      ),
    );
    hover(const Offset(110, 110));
    expect(parent.samples.last.covered, isTrue);
    expect(child.samples.last.covered, isFalse);
    hover(const Offset(180, 180));
    expect(parent.samples.last.covered, isFalse);
    expect(child.events.last, 'exit');
  });

  engineTest('capture delivers outside and release stops delivery', (
    tester,
  ) async {
    final r = Recorder();
    await mount(tester, target(r));
    hover(const Offset(120, 120));
    engine.capture(r.entry!);
    hover(const Offset(250, 250));
    expect(r.samples.last.captured, isTrue);
    expect(r.samples.last.inside, isFalse);
    final count = r.samples.length;
    engine.release(r.entry!);
    hover(const Offset(260, 260));
    expect(r.samples.length, count);
  });

  engineTest('button reaches recognizer under pointer', (tester) async {
    final r = Recorder();
    await mount(tester, target(r));
    engine.ingest(
      const PointerDownEvent(position: Offset(120, 120), device: 1),
    );
    engine.ingest(const PointerUpEvent(position: Offset(120, 120), device: 1));
    expect(r.buttons.map((e) => e.runtimeType), [
      PointerDownEvent,
      PointerUpEvent,
    ]);
  });

  engineTest('dwell survives small drift and restarts on larger drift', (
    tester,
  ) async {
    final r = Recorder();
    await mount(tester, target(r));
    hover(const Offset(120, 120));
    time += 2;
    hover(const Offset(123, 120));
    expect(r.samples.last.stillFor, closeTo(2, 0.00001));
    time += 1;
    hover(const Offset(127, 120));
    expect(r.samples.last.stillFor, 0);
    time += 0.5;
    hover(const Offset(128, 120));
    expect(r.samples.last.stillFor, closeTo(0.5, 0.00001));
  });

  engineTest('equal timestamps do not reset the speed', (tester) async {
    final r = Recorder();
    await mount(
      tester,
      HoverTarget(recognizers: [r], child: const SizedBox.expand()),
    );
    final start = time;
    for (var i = 0; i < 240; i++) {
      // Three events for each timestamp, like a browser that rounds.
      time = start + (i ~/ 3) * 0.004;
      hover(Offset(i * 3.0, 0));
    }
    // After 200 ms the filter follows the motion.
    final speeds = [for (final c in r.samples.skip(150)) c.speed];
    expect(speeds, everyElement(closeTo(2250, 150)));
  });

  engineTest('events that waited for a slow frame keep their speed and rest', (
    tester,
  ) async {
    final r = Recorder();
    await mount(
      tester,
      HoverTarget(recognizers: [r], child: const SizedBox.expand()),
    );
    final start = time;
    void send(int i) => engine.ingest(
      PointerHoverEvent(
        position: Offset(i * 8.0, 0),
        device: 1,
        timeStamp: Duration(milliseconds: i * 8),
      ),
    );
    for (var i = 0; i < 30; i++) {
      time = start + i * 0.008;
      send(i);
    }
    time = start + 0.6;
    for (var i = 30; i < 60; i++) {
      send(i);
    }
    final speeds = [for (final c in r.samples.skip(20)) c.speed];
    expect(speeds, everyElement(closeTo(1000, 50)));
    // The pointer stopped at 59 * 8 ms, not when the events arrived.
    expect(r.samples.last.stillFor, closeTo(0.6 - 0.472, 0.001));
  });

  engineTest('each device has its own motion', (tester) async {
    final r = Recorder();
    await mount(
      tester,
      HoverTarget(recognizers: [r], child: const SizedBox.expand()),
    );
    for (var i = 0; i < 40; i++) {
      time += 0.008;
      hover(Offset(i * 8.0, 0));
    }
    expect(r.samples.last.speed, greaterThan(900));
    hover(const Offset(400, 400), device: 2);
    expect(r.samples.last.speed, 0, reason: 'device 2 did not move yet');
    time += 0.008;
    hover(const Offset(320, 0));
    expect(r.samples.last.speed, closeTo(1000, 100), reason: 'device 1 again');
  });

  engineTest('a pointer that comes back starts with no speed', (tester) async {
    final r = Recorder();
    await mount(
      tester,
      HoverTarget(recognizers: [r], child: const SizedBox.expand()),
    );
    for (var i = 0; i < 40; i++) {
      time += 0.008;
      hover(Offset(i * 8.0, 0));
    }
    engine.ingest(const PointerRemovedEvent(device: 1));
    time += 0.008;
    hover(const Offset(700, 500));
    expect(r.samples.last.speed, 0);
  });

  engineTest('removing another device keeps the hover', (tester) async {
    final r = Recorder();
    await mount(tester, target(r));
    hover(const Offset(120, 120));
    engine.ingest(const PointerRemovedEvent(device: 2));
    expect(r.events, ['enter', 'sample']);
    engine.ingest(const PointerRemovedEvent(device: 1));
    expect(r.events, ['enter', 'sample', 'exit']);
  });

  engineTest('disabled subtree does not cover parent', (tester) async {
    final parent = Recorder();
    final child = Recorder();
    await mount(
      tester,
      target(
        parent,
        child: SizedBox(
          width: 100,
          height: 100,
          child: Align(
            alignment: Alignment.topLeft,
            child: HoverEnabled(
              enabled: false,
              child: HoverTarget(
                recognizers: [child],
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
          ),
        ),
      ),
    );
    hover(const Offset(110, 110));
    expect(child.events, isEmpty);
    expect(parent.samples.single.covered, isFalse);
  });

  engineTest('pointer removal exits target', (tester) async {
    final r = Recorder();
    await mount(tester, target(r));
    hover(const Offset(120, 120));
    engine.ingest(const PointerRemovedEvent(device: 1));
    expect(r.events, ['enter', 'sample', 'exit']);
  });

  engineTest('global route delivers events without binding tap', (
    tester,
  ) async {
    final r = Recorder();
    await mount(tester, target(r));
    tester.binding.pointerRouter.route(
      const PointerHoverEvent(position: Offset(120, 120), device: 1),
    );
    expect(r.events, ['enter', 'sample']);
  });

  engineTest('ticker runs while requested and stops after activity', (
    tester,
  ) async {
    final r = Recorder()..ticking = true;
    await mount(tester, target(r));
    hover(const Offset(120, 120));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(r.ticks, greaterThan(0));
    expect(tester.binding.hasScheduledFrame, isTrue);
    r.ticking = false;
    time += 1;
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  engineTest('exclusive device ignores other devices', (tester) async {
    final r = Recorder();
    await mount(tester, target(r));
    engine.exclusiveDevice = 7;
    hover(const Offset(120, 120), device: 8);
    expect(r.events, isEmpty);
    hover(const Offset(120, 120), device: 7);
    expect(r.events, ['enter', 'sample']);
    hover(const Offset(250, 250), device: 8);
    expect(r.events, ['enter', 'sample']);
  });
}
