import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const box = SizedBox(width: 100, height: 100);
const center = Offset(50, 50);
const outside = Offset(500, 500);

void main() {
  testWidgets('a movement repaints with no rebuild', (tester) async {
    var builds = 0;
    var changes = 0;
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: const [Approach(100)],
          builder: (context, hover, child) {
            builds++;
            return ListenableBuilder(
              listenable: hover.state,
              builder: (_, child) {
                changes++;
                return child!;
              },
              child: child,
            );
          },
          child: box,
        ),
      ),
    );
    final gesture = await mouse(tester);
    for (var x = 200.0; x > 0; x -= 20) {
      await gesture.moveTo(Offset(x, 50));
      await tester.pump();
    }
    expect(builds, 1);
    expect(changes, greaterThan(9));
  });

  testWidgets('the state is new when an event comes', (tester) async {
    final hover = HoverController();
    addTearDown(hover.dispose);
    final seen = <(Type, bool, Type?)>[];
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: const [Dwell()],
          controller: hover,
          onEvent: (event) => seen.add((
            event.runtimeType,
            hover.state.value.isHovered,
            hover.state.value.owner,
          )),
          child: box,
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    await tester.pump(ms(350));
    await gesture.moveTo(outside);
    expect(seen, [
      (HoverEntered, true, null),
      (DwellStarted, true, Dwell),
      (DwellEnded, false, null),
      (HoverExited, false, null),
    ]);
  });

  testWidgets('an event tells where the pointer is', (tester) async {
    final log = EventLog();
    await tester.pumpWidget(
      page(
        Padding(
          padding: const EdgeInsets.all(100),
          child: HoverTarget(onEvent: log.call, child: box),
        ),
      ),
    );
    await (await mouse(tester)).moveTo(const Offset(120, 130));
    final event = log.all.single;
    expect(event.global, const Offset(120, 130));
    expect(event.local, const Offset(20, 30));
    expect(event.kind, PointerDeviceKind.mouse);
  });

  testWidgets('a pointer that rests costs no frame and at most two looks', (
    tester,
  ) async {
    var updates = 0;
    final hover = HoverController()..state.addListener(() => updates++);
    addTearDown(hover.dispose);
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: const [
            Approach(100),
            Dwell(),
            Link(after: Dwell),
          ],
          controller: hover,
          child: box,
        ),
      ),
    );
    final gesture = await mouse(tester);
    for (var x = 0; x < 20; x++) {
      await gesture.moveTo(Offset(x * 2.0, 50), timeStamp: ms(x * 8));
      await tester.pump(ms(8));
    }
    expect(hover.state.value.speed, greaterThan(0));
    updates = 0;
    await tester.pump(ms(100));
    expect(hover.state.value.speed, 0, reason: 'nobody moves it now');
    expect(updates, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(ms(300));
    expect(hover.state.value.owner, Dwell);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  group('progress', () {
    testWidgets('makes frames only while the recognizer waits', (tester) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      final values = <double>[];
      final progress = hover.progress<Dwell>();
      void listener() => values.add(progress.value);
      progress.addListener(listener);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell(Duration(milliseconds: 100))],
            controller: hover,
            child: box,
          ),
        ),
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(ms(25));
      await tester.pump(ms(25));
      expect(values, [closeTo(.25, 1e-3), closeTo(.5, 1e-3)]);

      // A movement starts it again.
      await gesture.moveTo(center + const Offset(20, 0));
      expect(progress.value, 0);
      await tester.pump(ms(60));
      expect(progress.value, closeTo(.6, 1e-3));
      await tester.pump(ms(40));
      expect(progress.value, 1);
      expect(hover.state.value.owner, Dwell);
      await tester.pump(ms(16));
      expect(tester.binding.hasScheduledFrame, isFalse);

      await gesture.moveTo(outside);
      expect(progress.value, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      progress.removeListener(listener);
    });

    testWidgets('makes no frame with no listener', (tester) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            controller: hover,
            child: box,
          ),
        ),
      );
      final progress = hover.progress<Dwell>();
      await (await mouse(tester)).moveTo(center);
      expect(tester.binding.hasScheduledFrame, isFalse);
      void listener() {}
      progress.addListener(listener);
      expect(tester.binding.hasScheduledFrame, isTrue);
      progress.removeListener(listener);
      await tester.pump(ms(16));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a widget can start to watch it during a build', (
      tester,
    ) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      var ring = false;
      late StateSetter set;
      await tester.pumpWidget(
        page(
          Column(
            children: [
              ListenableBuilder(
                listenable: HoverEngine.instance.stats,
                builder: (_, _) => const SizedBox(),
              ),
              HoverTarget(
                recognizers: const [Dwell()],
                controller: hover,
                child: box,
              ),
              StatefulBuilder(
                builder: (_, setState) {
                  set = setState;
                  if (!ring) return const SizedBox();
                  return ListenableBuilder(
                    listenable: hover.progress<Dwell>(),
                    builder: (_, _) => const SizedBox(),
                  );
                },
              ),
            ],
          ),
        ),
      );
      await (await mouse(tester)).moveTo(center);
      // Only this part builds again, so the view of the stats must not change.
      set(() => ring = true);
      await tester.pump(ms(100));
      expect(tester.takeException(), isNull);
      await tester.pump(ms(75));
      expect(hover.progress<Dwell>().value, closeTo(.5, 1e-3));
    });

    testWidgets('goes to 0 when the controller leaves the target', (
      tester,
    ) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      final progress = hover.progress<Dwell>()..addListener(() {});
      Widget build(HoverController? controller) => page(
        HoverTarget(
          recognizers: const [Dwell()],
          controller: controller,
          child: box,
        ),
      );
      await tester.pumpWidget(build(hover));
      await (await mouse(tester)).moveTo(center);
      await tester.pump(ms(175));
      expect(progress.value, closeTo(.5, 1e-3));
      await tester.pumpWidget(build(null));
      expect(progress.value, 0);
    });

    testWidgets('a link after a dwell waits for the dwell', (tester) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: [
              const Dwell(),
              Link(after: Dwell, time: ms(200)),
            ],
            controller: hover,
            child: box,
          ),
        ),
      );
      final ring = hover.progress<Link>();
      ring.addListener(() {});
      await (await mouse(tester)).moveTo(center);
      await tester.pump(ms(300));
      expect(ring.value, 0);
      await tester.pump(ms(50));
      expect(ring.value, 0);
      await tester.pump(ms(100));
      expect(ring.value, closeTo(.5, 1e-3));
      await tester.pump(ms(100));
      expect(ring.value, 1);
      expect(hover.state.value.owner, Link);
    });
  });

  group('control', () {
    testWidgets('start works at once, also after a click', (tester) async {
      final log = EventLog();
      final hover = HoverController();
      addTearDown(hover.dispose);
      expect(hover.start<Dwell>(), isFalse, reason: 'no target');
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [
              Dwell(),
              Link(after: Dwell),
            ],
            controller: hover,
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      expect(hover.start<Dwell>(), isFalse, reason: 'no pointer');
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      expect(hover.start<Approach>(), isFalse, reason: 'not in the list');
      await gesture.down(center);
      await gesture.up();
      log.take();
      expect(hover.start<Dwell>(), isTrue);
      expect(log.take(), ['DwellStarted']);
      await tester.pump(ms(900));
      expect(log.take(), ['DwellEnded replaced', 'LinkStarted']);
    });

    testWidgets('stop ends the owner, and it waits for a movement', (
      tester,
    ) async {
      final log = EventLog();
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            controller: hover,
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      hover.stop();
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pump(ms(350));
      log.take();
      hover.stop();
      expect(log.take(), ['DwellEnded released']);
      await tester.pump(ms(1000));
      expect(log.take(), isEmpty);
      await gesture.moveTo(center + const Offset(10, 0));
      await tester.pump(ms(350));
      expect(log.take(), ['DwellStarted']);
    });

    testWidgets('stop also ends a wait', (tester) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            controller: hover,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pump(ms(300));
      hover.stop();
      await tester.pump(ms(1000));
      expect(hover.state.value.owner, isNull);
      await gesture.moveTo(center + const Offset(10, 0));
      await tester.pump(ms(350));
      expect(hover.state.value.owner, Dwell);
    });

    testWidgets('a listener can stop what just started', (tester) async {
      final log = EventLog();
      final hover = HoverController();
      addTearDown(hover.dispose);
      hover.events.listen((event) {
        if (event is DwellStarted) hover.stop();
      });
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            controller: hover,
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      await (await mouse(tester)).moveTo(center);
      await tester.pump(ms(350));
      expect(log.take(), [
        'HoverEntered',
        'DwellStarted',
        'DwellEnded released',
      ]);
      expect(hover.state.value.owner, isNull);
    });

    testWidgets('a call during a build waits for the end of the frame', (
      tester,
    ) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      final phases = <SchedulerPhase>[];
      void listen(HoverEvent event) {
        if (event is DwellStarted || event is DwellEnded) {
          phases.add(SchedulerBinding.instance.schedulerPhase);
        }
      }

      Widget build(VoidCallback? action) => page(
        Column(
          children: [
            HoverTarget(
              recognizers: const [Dwell()],
              controller: hover,
              onEvent: listen,
              child: box,
            ),
            Builder(
              builder: (_) {
                action?.call();
                return const SizedBox();
              },
            ),
          ],
        ),
      );
      await tester.pumpWidget(build(null));
      await (await mouse(tester)).moveTo(center);
      await tester.pumpWidget(build(() => hover.start<Dwell>()));
      expect(hover.state.value.owner, Dwell);
      await tester.pumpWidget(build(hover.stop));
      expect(hover.state.value.owner, isNull);
      expect(phases, everyElement(SchedulerPhase.postFrameCallbacks));
      expect(phases, hasLength(2));
    });
  });

  group('rebuild', () {
    testWidgets('a new list with the same type keeps the owner', (
      tester,
    ) async {
      final log = EventLog();
      final hover = HoverController();
      addTearDown(hover.dispose);
      Widget build(List<HoverRecognizer> recognizers) => page(
        HoverTarget(
          recognizers: recognizers,
          controller: hover,
          onEvent: log.call,
          child: box,
        ),
      );
      await tester.pumpWidget(build([Dwell(ms(100))]));
      await (await mouse(tester)).moveTo(center);
      await tester.pump(ms(100));
      expect(log.take(), ['HoverEntered', 'DwellStarted']);
      await tester.pumpWidget(build([const Link(), Dwell(ms(200))]));
      expect(log.take(), isEmpty);
      await tester.pumpWidget(build([const Link()]));
      expect(log.take(), ['DwellEnded released']);
      expect(hover.state.value.owner, isNull);
    });

    testWidgets('a shorter time counts at once', (tester) async {
      final log = EventLog();
      Widget build(Duration time) => page(
        HoverTarget(recognizers: [Dwell(time)], onEvent: log.call, child: box),
      );
      await tester.pumpWidget(build(ms(5000)));
      await (await mouse(tester)).moveTo(center);
      await tester.pump(ms(300));
      await tester.pumpWidget(build(ms(400)));
      expect(log.take(), ['HoverEntered']);
      await tester.pump(ms(100));
      expect(log.take(), ['DwellStarted']);
    });

    testWidgets('a controller and a listener can come later', (tester) async {
      final log = EventLog();
      final first = HoverController();
      final second = HoverController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget build(HoverController? hover, {bool listen = true}) => page(
        HoverTarget(
          recognizers: const [Dwell()],
          controller: hover,
          onEvent: listen ? log.call : null,
          child: box,
        ),
      );
      await tester.pumpWidget(build(null, listen: false));
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pumpWidget(build(first));
      expect(first.state.value.isHovered, isTrue);
      await tester.pump(ms(350));
      expect(log.take(), ['DwellStarted']);
      await tester.pumpWidget(build(second));
      expect(second.state.value.owner, Dwell);
      expect(first.state.value.isHovered, isFalse);
      await gesture.moveTo(outside);
      expect(log.take(), ['DwellEnded exited', 'HoverExited']);
      expect(second.state.value.owner, isNull);
    });

    testWidgets('a controller can move to another target', (tester) async {
      final log = EventLog();
      final hover = HoverController()..events.listen(log.call);
      addTearDown(hover.dispose);
      Widget build({double left = 0}) => page(
        Padding(
          key: UniqueKey(),
          padding: EdgeInsets.only(left: left),
          child: HoverTarget(controller: hover, child: box),
        ),
      );
      await tester.pumpWidget(build());
      await (await mouse(tester)).moveTo(center);
      expect(log.take(), ['HoverEntered']);
      await tester.pumpWidget(build());
      expect(hover.state.value.isHovered, isTrue);
      expect(log.take(), ['HoverExited', 'HoverEntered']);
      await tester.pumpWidget(build(left: 200));
      expect(hover.state.value.isHovered, isFalse);
      expect(log.take(), ['HoverExited']);
    });
  });

  testWidgets('a pointer that replaces another one in a frame is no exit', (
    tester,
  ) async {
    final log = EventLog();
    Widget build({required double left}) => page(
      Padding(
        padding: EdgeInsets.only(left: left),
        child: HoverTarget(onEvent: log.call, child: box),
      ),
    );
    await tester.pumpWidget(build(left: 0));
    final first = await tester.startGesture(const Offset(50, 50), pointer: 1);
    final second = await tester.startGesture(const Offset(250, 50), pointer: 2);
    expect(log.take(), ['HoverEntered']);
    await tester.pumpWidget(build(left: 200));
    expect(log.take(), isEmpty);
    await first.up();
    await second.up();
    expect(log.take(), ['HoverExited']);
  });

  testWidgets('the exit of a removed target comes after the frame', (
    tester,
  ) async {
    final log = EventLog();
    final phases = <SchedulerPhase>[];
    final hover = HoverController();
    addTearDown(hover.dispose);
    hover.events.listen((event) {
      log(event);
      phases.add(SchedulerBinding.instance.schedulerPhase);
    });
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: const [Dwell()],
          controller: hover,
          child: box,
        ),
      ),
    );
    await (await mouse(tester)).moveTo(center);
    await tester.pump(ms(350));
    log.take();
    phases.clear();
    await tester.pumpWidget(page(const SizedBox()));
    expect(log.take(), ['DwellEnded targetRemoved', 'HoverExited']);
    expect(phases, everyElement(SchedulerPhase.postFrameCallbacks));
  });

  testWidgets('stats have values only while somebody listens', (tester) async {
    final stats = HoverEngine.instance.stats;
    await tester.pumpWidget(
      page(const HoverTarget(debugName: 'card', child: box)),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    expect(stats.value.targets, isEmpty);
    void listener() {}
    stats.addListener(listener);
    await gesture.moveTo(center + const Offset(1, 0));
    expect(stats.value.targets, ['card']);
    expect(stats.value.rate, 1);
    for (var i = 0; i < 80; i++) {
      await tester.pump(ms(16));
    }
    expect(stats.value.rate, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    stats.removeListener(listener);
  });
}
