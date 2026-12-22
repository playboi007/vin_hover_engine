// The engine together with normal widgets: routes, lists, transforms and
// animations.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const box = SizedBox(width: 100, height: 100);
const center = Offset(50, 50);

class Counter extends HoverRecognizer {
  const Counter(this.calls);
  final List<String> calls;
  @override
  bool get passive => true;
  @override
  double get reach => 100;
  @override
  HoverRecognizerState createState() => CounterState();
}

class CounterState extends HoverRecognizerState<Counter> {
  @override
  void onUpdate(HoverContext c) => recognizer.calls.add('update');
  @override
  void dispose() => recognizer.calls.add('dispose');
}

void main() {
  testWidgets('an unrelated animation calls nobody', (tester) async {
    final calls = <String>[];
    final hover = HoverController();
    addTearDown(hover.dispose);
    var states = 0;
    hover.state.addListener(() => states++);
    await tester.pumpWidget(
      page(
        Column(
          children: [
            HoverTarget(
              controller: hover,
              recognizers: [Counter(calls), const Dwell()],
              child: box,
            ),
            const SizedBox(
              width: 50,
              height: 50,
              child: CircularProgressIndicator(),
            ),
          ],
        ),
      ),
    );
    await (await mouse(tester)).moveTo(center);
    await tester.pump(ms(400));
    expect(calls, isNotEmpty);
    calls.clear();
    states = 0;
    for (var i = 0; i < 100; i++) {
      await tester.pump(ms(16));
    }
    expect(calls, isEmpty);
    expect(states, 0);
  });

  testWidgets('a target that shrinks away from the pointer makes no loop', (
    tester,
  ) async {
    final log = EventLog();
    late StateSetter set;
    var size = 100.0;
    await tester.pumpWidget(
      page(
        StatefulBuilder(
          builder: (_, setState) {
            set = setState;
            return HoverTarget(
              onEvent: (event) {
                log(event);
                set(() => size = event is HoverEntered ? 20 : 100);
              },
              child: SizedBox(width: size, height: size),
            );
          },
        ),
      ),
    );
    await (await mouse(tester)).moveTo(center);
    for (var i = 0; i < 5; i++) {
      await tester.pump(ms(16));
    }
    // One change in each frame, as with a `MouseRegion`.
    expect(log.events, hasLength(6));
  });

  testWidgets('a target directly in a target', (tester) async {
    final outer = EventLog();
    final inner = EventLog();
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: const [Dwell()],
          onEvent: outer.call,
          child: HoverTarget(
            recognizers: const [Dwell()],
            onEvent: inner.call,
            child: box,
          ),
        ),
      ),
    );
    await (await mouse(tester)).moveTo(center);
    await tester.pump(ms(400));
    expect(inner.take(), ['HoverEntered', 'DwellStarted']);
    expect(outer.take(), ['HoverEntered']);
  });

  testWidgets('a pushed route ends the hover below, a pop brings it back', (
    tester,
  ) async {
    final log = EventLog();
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return Center(
              child: HoverTarget(
                recognizers: const [Dwell(), Approach(50)],
                onEvent: log.call,
                child: box,
              ),
            );
          },
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(tester.getCenter(find.byType(HoverTarget)));
    await tester.pump(ms(400));
    expect(log.take(), ['ApproachStarted', 'HoverEntered', 'DwellStarted']);
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(log.take(), ['DwellEnded exited', 'HoverExited', 'ApproachEnded']);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await tester.pump(ms(350));
    expect(log.take(), ['ApproachStarted', 'HoverEntered', 'DwellStarted']);
  });

  testWidgets('scale and rotation: distance in the units of the target', (
    tester,
  ) async {
    final hover = HoverController();
    addTearDown(hover.dispose);
    await tester.pumpWidget(
      page(
        Padding(
          padding: const EdgeInsets.all(200),
          child: Transform.scale(
            scale: 2,
            child: HoverTarget(
              controller: hover,
              recognizers: const [Approach(100)],
              child: box,
            ),
          ),
        ),
      ),
    );
    // The target fills (150,150) to (350,350) on the screen.
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(250, 50));
    expect(hover.state.value.distance, 50);
    expect(hover.state.value.proximity, .5);
  });

  testWidgets('a region in a scrolled list and in a dialog', (tester) async {
    final hover = HoverController();
    addTearDown(hover.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      page(
        ListView(
          controller: scroll,
          children: [
            HoverRegion(
              child: SizedBox(
                height: 200,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: HoverTarget(
                    controller: hover,
                    recognizers: const [Approach.inRegion()],
                    child: box,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    await (await mouse(tester)).moveTo(const Offset(50, 150));
    final before = hover.state.value.proximity;
    expect(before, greaterThan(0));
    scroll.jumpTo(30);
    await tester.pump();
    expect(hover.state.value.proximity, lessThan(before));
    scroll.jumpTo(100);
    await tester.pump();
    expect(hover.state.value.proximity, 0);
  });

  testWidgets('200 mounts leave no state behind', (tester) async {
    final calls = <String>[];
    // The pointer is there before the first target.
    await (await mouse(tester)).moveTo(center);
    for (var i = 0; i < 200; i++) {
      await tester.pumpWidget(
        page(
          HoverTarget(
            key: ValueKey(i),
            recognizers: [Counter(calls)],
            builder: (_, _, child) => child!,
            child: box,
          ),
        ),
      );
    }
    await tester.pumpWidget(page(const SizedBox()));
    expect(calls.where((c) => c == 'update'), hasLength(200));
    expect(calls.where((c) => c == 'dispose'), hasLength(200));
  });

  testWidgets('a listener that throws does not stop the others', (
    tester,
  ) async {
    final hover = HoverController();
    addTearDown(hover.dispose);
    final log = EventLog();
    var isBroken = true;
    hover.state.addListener(() {
      if (isBroken) throw StateError('bug');
    });
    await tester.pumpWidget(
      page(HoverTarget(controller: hover, onEvent: log.call, child: box)),
    );
    await (await mouse(tester)).moveTo(center);
    isBroken = false;
    expect(tester.takeException(), isStateError);
    expect(log.take(), ['HoverEntered']);
  });

  testWidgets('the controller can be disposed before the widget', (
    tester,
  ) async {
    final hover = HoverController();
    Widget build(bool show) => page(
      Column(
        children: [
          if (show)
            HoverTarget(
              controller: hover,
              recognizers: const [Dwell()],
              onEvent: (_) {},
              child: box,
            ),
        ],
      ),
    );
    await tester.pumpWidget(build(true));
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    await tester.pump(ms(400));
    hover.dispose();
    await gesture.moveTo(const Offset(20, 20));
    await tester.pumpWidget(build(false));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a list row that scrolls out and comes back starts again', (
    tester,
  ) async {
    final log = EventLog();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      page(
        ListView.builder(
          controller: scroll,
          itemCount: 100,
          itemBuilder: (_, i) => HoverTarget(
            recognizers: const [Dwell()],
            onEvent: i == 0 ? log.call : null,
            child: const SizedBox(height: 100),
          ),
        ),
      ),
    );
    await (await mouse(tester)).moveTo(center);
    await tester.pump(ms(350));
    expect(log.take(), ['HoverEntered', 'DwellStarted']);
    scroll.jumpTo(5000);
    await tester.pump();
    expect(find.byType(HoverTarget).evaluate(), isNotEmpty);
    // The row is gone, so its `onEvent` gets nothing more.
    expect(log.take(), isEmpty);
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump(ms(350));
    expect(log.take(), ['HoverEntered', 'DwellStarted']);
  });

  testWidgets('an AnimatedSwitcher moves the hover to the new child', (
    tester,
  ) async {
    final logs = [EventLog(), EventLog()];
    Widget build(int i) => page(
      AnimatedSwitcher(
        duration: ms(200),
        child: HoverTarget(
          key: ValueKey(i),
          recognizers: const [Dwell()],
          onEvent: logs[i].call,
          child: box,
        ),
      ),
    );
    await tester.pumpWidget(build(0));
    await (await mouse(tester)).moveTo(center);
    await tester.pump(ms(350));
    expect(logs[0].take(), ['HoverEntered', 'DwellStarted']);
    await tester.pumpWidget(build(1));
    await tester.pump(ms(100));
    // Both are there. The new one is on top, and the old one keeps its owner
    // while the pointer is on it.
    expect(logs[0].take(), isEmpty);
    expect(logs[1].take(), ['HoverEntered']);
    await tester.pumpAndSettle();
    await tester.pump(ms(350));
    expect(logs[1].take(), ['DwellStarted']);
  });

  testWidgets('an overlay above a target takes the pointer', (tester) async {
    final below = EventLog();
    final above = EventLog();
    final overlay = OverlayPortalController();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: HoverTarget(
            recognizers: const [Dwell()],
            onEvent: below.call,
            child: OverlayPortal(
              controller: overlay,
              overlayChildBuilder: (_) => Positioned(
                left: 60,
                top: 0,
                child: HoverTarget(
                  recognizers: const [Dwell()],
                  onEvent: above.call,
                  child: const ColoredBox(color: Colors.red, child: box),
                ),
              ),
              child: box,
            ),
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(80, 50));
    await tester.pump(ms(350));
    expect(below.take(), ['HoverEntered', 'DwellStarted']);
    overlay.show();
    await tester.pump();
    await tester.pump(ms(350));
    expect(above.take(), ['HoverEntered', 'DwellStarted']);
    overlay.hide();
    await tester.pump();
    await gesture.moveTo(const Offset(20, 50));
    await tester.pump(ms(350));
    expect(below.take().last, 'DwellStarted');
  });

  testWidgets('a Draggable in a target works, and the target follows', (
    tester,
  ) async {
    final source = EventLog();
    final drop = EventLog();
    var accepted = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HoverTarget(
              onEvent: source.call,
              child: const Draggable<int>(
                data: 1,
                feedback: ColoredBox(color: Colors.red, child: box),
                child: ColoredBox(color: Colors.blue, child: box),
              ),
            ),
            HoverTarget(
              onEvent: drop.call,
              child: DragTarget<int>(
                onAcceptWithDetails: (_) => accepted++,
                builder: (_, _, _) =>
                    const ColoredBox(color: Colors.green, child: box),
              ),
            ),
          ],
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    await gesture.down(center);
    await gesture.moveTo(const Offset(80, 50));
    await tester.pump();
    await gesture.moveTo(const Offset(150, 50));
    await tester.pump();
    expect(source.take(), ['HoverEntered', 'HoverExited']);
    expect(drop.take(), ['HoverEntered']);
    await gesture.up();
    await tester.pump();
    expect(accepted, 1);
  });

  testWidgets('a rotated target knows its own coordinates', (tester) async {
    final hover = HoverController();
    addTearDown(hover.dispose);
    await tester.pumpWidget(
      page(
        RotatedBox(
          quarterTurns: 1,
          child: HoverTarget(
            controller: hover,
            recognizers: const [Approach(100)],
            child: const SizedBox(width: 200, height: 50),
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(40, 150));
    expect(hover.state.value.local.dx, closeTo(150, 1e-9));
    expect(hover.state.value.local.dy, closeTo(10, 1e-9));
    await gesture.moveTo(const Offset(100, 100));
    expect(hover.state.value.proximity, closeTo(.5, 1e-9));
  });

  testWidgets('a hidden target ends, and a shown one starts', (tester) async {
    final log = EventLog();
    Widget build({required bool offstage, required bool visible}) => page(
      Offstage(
        offstage: offstage,
        child: Visibility(
          visible: visible,
          maintainState: true,
          child: HoverTarget(
            recognizers: const [Approach(50), Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      ),
    );
    const all = ['ApproachStarted', 'HoverEntered', 'DwellStarted'];
    const end = ['DwellEnded exited', 'HoverExited', 'ApproachEnded'];
    await tester.pumpWidget(build(offstage: false, visible: true));
    await (await mouse(tester)).moveTo(center);
    await tester.pump(ms(350));
    expect(log.take(), all);
    for (final (offstage, visible) in [(true, true), (false, false)]) {
      await tester.pumpWidget(build(offstage: offstage, visible: visible));
      await tester.pump(ms(350));
      expect(log.take(), end);
      await tester.pumpWidget(build(offstage: false, visible: true));
      await tester.pump(ms(350));
      expect(log.take(), all);
    }
  });

  testWidgets('a text field and a button in a target still work', (
    tester,
  ) async {
    final log = EventLog();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: Column(
              children: [
                const TextField(),
                TextButton(onPressed: () => taps++, child: const Text('Go')),
              ],
            ),
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    final field = tester.getCenter(find.byType(TextField));
    await gesture.moveTo(field);
    await tester.pump(ms(350));
    expect(log.take(), ['HoverEntered', 'DwellStarted']);
    await gesture.down(field);
    await gesture.up();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    final button = tester.getCenter(find.byType(TextButton));
    await gesture.moveTo(button);
    await gesture.down(button);
    await gesture.up();
    await tester.pump();
    expect(taps, 1);
    expect(log.take(), isEmpty);
  });

  testWidgets('a pinned app bar covers the rows below it', (tester) async {
    final bar = EventLog();
    final rows = [for (var i = 0; i < 30; i++) EventLog()];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverAppBar(
                pinned: true,
                toolbarHeight: 100,
                title: HoverTarget(
                  onEvent: bar.call,
                  child: const SizedBox(width: 400, height: 90),
                ),
              ),
              SliverList.list(
                children: [
                  for (final row in rows)
                    HoverTarget(
                      onEvent: row.call,
                      child: const SizedBox(height: 100),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(tester.getCenter(find.byType(HoverTarget).first));
    expect(bar.take(), ['HoverEntered']);
    scroll.jumpTo(250);
    await tester.pump();
    expect(bar.take(), isEmpty);
    expect([for (final row in rows) ...row.take()], isEmpty);
  });

  testWidgets('a region that moves takes its target with it', (tester) async {
    final hover = HoverController();
    addTearDown(hover.dispose);
    Widget build(double x) => page(
      Padding(
        padding: EdgeInsets.only(left: x),
        child: HoverRegion(
          child: SizedBox(
            width: 300,
            height: 100,
            child: Align(
              alignment: Alignment.topLeft,
              child: HoverTarget(
                controller: hover,
                recognizers: const [Approach.inRegion()],
                child: box,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(build(0));
    await (await mouse(tester)).moveTo(const Offset(200, 50));
    expect(hover.state.value.proximity, .5);
    await tester.pumpWidget(build(50));
    expect(hover.state.value.proximity, .75);
    await tester.pumpWidget(build(250));
    expect(hover.state.value.proximity, 0);
  });

  testWidgets('a target disposes only its own controller', (tester) async {
    late HoverController own;
    final hover = HoverController();
    addTearDown(hover.dispose);
    await tester.pumpWidget(
      page(
        Column(
          children: [
            HoverTarget(controller: hover, child: box),
            HoverTarget(
              builder: (_, controller, _) {
                own = controller;
                return box;
              },
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(page(const SizedBox()));
    hover.state.addListener(() {});
    expect(() => own.state.addListener(() {}), throwsFlutterError);
  });

  group('the next test', () {
    testWidgets('leaves a mouse on a target', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(page(HoverTarget(onEvent: log.call, child: box)));
      // Nobody removes this mouse.
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.moveTo(center);
      expect(log.take(), ['HoverEntered']);
    });

    testWidgets('does not see the mouse of the last one', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(page(HoverTarget(onEvent: log.call, child: box)));
      await tester.pump();
      expect(log.take(), isEmpty);
    });
  });
}
