import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const box = SizedBox(width: 100, height: 100);

/// A target at (200, 200) with the size 100 x 100.
Widget at200(Widget child) =>
    page(Padding(padding: const EdgeInsets.all(200), child: child));

void main() {
  late HoverController hover;
  late EventLog log;
  double proximity() => hover.state.value.proximity;

  setUp(() {
    hover = HoverController();
    log = EventLog();
  });
  tearDown(() => hover.dispose());

  HoverTarget target({
    List<HoverRecognizer> recognizers = const [Approach(100)],
    Widget child = box,
  }) => HoverTarget(
    recognizers: recognizers,
    controller: hover,
    onEvent: log.call,
    child: child,
  );

  testWidgets('the proximity grows with each step to the target', (
    tester,
  ) async {
    await tester.pumpWidget(at200(target()));
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(99, 250));
    expect(proximity(), 0);
    expect(log.take(), isEmpty);
    for (final (x, value) in [(110, .1), (150, .5), (190, .9), (199, .99)]) {
      await gesture.moveTo(Offset(x.toDouble(), 250));
      expect(proximity(), closeTo(value, 1e-9));
    }
    expect(log.take(), ['ApproachStarted']);
    expect(hover.state.value.isHovered, isFalse);
    expect(hover.state.value.distance, 1);

    await gesture.moveTo(const Offset(250, 250));
    expect(proximity(), 1);
    expect(log.take(), ['HoverEntered']);

    // Over a corner: 3-4-5.
    await gesture.moveTo(const Offset(330, 340));
    expect(proximity(), closeTo(.5, 1e-9));
    expect(log.take(), ['HoverExited']);
    await gesture.moveTo(const Offset(600, 600));
    expect(proximity(), 0);
    expect(log.take(), ['ApproachEnded']);
    expect(hover.state.value.distance, double.infinity);
    expect(
      hover.state.value.local,
      const Offset(130, 140),
      reason: 'the last place near the target, so a glow can fade out there',
    );
  });

  testWidgets('it does not blink when the pointer is exactly on a border', (
    tester,
  ) async {
    // The right and the bottom border do not belong to a box. Here they belong
    // to the neighbours.
    const neighbour = ColoredBox(color: Colors.red, child: box);
    await tester.pumpWidget(
      page(
        Padding(
          padding: const EdgeInsets.all(100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              neighbour,
              Row(children: [neighbour, target(), neighbour]),
              neighbour,
            ],
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(250, 250));
    for (final position in const [
      Offset(300, 250),
      Offset(250, 300),
      Offset(300, 300),
      Offset(200, 200),
    ]) {
      await gesture.moveTo(position);
      expect(proximity(), 1, reason: '$position');
    }
    expect(log.take().where((e) => e.startsWith('Approach')), [
      'ApproachStarted',
    ]);
  });

  testWidgets('it continues while another recognizer owns the target', (
    tester,
  ) async {
    await tester.pumpWidget(
      at200(target(recognizers: const [Approach(100), Dwell()])),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(250, 250));
    await tester.pump(ms(350));
    expect(hover.state.value.owner, Dwell);
    expect(proximity(), 1);
    await gesture.moveTo(const Offset(150, 250));
    expect(hover.state.value.owner, isNull);
    expect(proximity(), .5);
  });

  testWidgets('a pointer in the clip-free space around a card counts', (
    tester,
  ) async {
    await tester.pumpWidget(at200(ClipRect(child: target())));
    await (await mouse(tester)).moveTo(const Offset(150, 250));
    expect(proximity(), .5);
  });

  testWidgets('the distance goes to the visible part of the target', (
    tester,
  ) async {
    final controller = ScrollController(initialScrollOffset: 50);
    addTearDown(controller.dispose);
    // A viewport from (200, 200) to (300, 300). The target is 50 px too high.
    await tester.pumpWidget(
      at200(
        SizedBox(
          width: 100,
          height: 100,
          child: ListView(
            controller: controller,
            children: [target(), const SizedBox(height: 1000)],
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(250, 180));
    expect(proximity(), closeTo(.8, 1e-9), reason: 'not on the hidden part');
    await gesture.moveTo(const Offset(250, 275));
    expect(proximity(), closeTo(.75, 1e-9));
    controller.jumpTo(100);
    await tester.pump();
    expect(proximity(), 0, reason: 'scrolled out of the viewport');
  });

  testWidgets('a neighbour under the pointer does not hide the target', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        Stack(
          children: [
            Positioned(left: 200, top: 200, child: target()),
            // It fills the page, but only its button takes the pointer.
            Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 100, top: 200),
                child: GestureDetector(
                  onTap: () {},
                  child: const ColoredBox(color: Colors.red, child: box),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await (await mouse(tester)).moveTo(const Offset(150, 250));
    expect(proximity(), .5);
  });

  testWidgets('a dialog hides the target', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return Stack(
              children: [Positioned(left: 200, top: 200, child: target())],
            );
          },
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(150, 250));
    expect(proximity(), .5);
    showDialog<void>(
      context: context,
      builder: (_) => const Dialog(child: box),
    );
    await tester.pumpAndSettle();
    expect(proximity(), 0);
    expect(log.take(), ['ApproachStarted', 'ApproachEnded']);
    await gesture.moveTo(const Offset(170, 250));
    expect(proximity(), 0);
  });

  testWidgets('a rebuild can change the reach', (tester) async {
    await tester.pumpWidget(at200(target(recognizers: const [Approach(10)])));
    await (await mouse(tester)).moveTo(const Offset(150, 250));
    expect(proximity(), 0);
    await tester.pumpWidget(at200(target(recognizers: const [Approach(200)])));
    expect(proximity(), .75);
    await tester.pumpWidget(at200(target(recognizers: const [Approach(20)])));
    expect(proximity(), 0);
    expect(log.take(), ['ApproachStarted', 'ApproachEnded']);
    await tester.pumpWidget(at200(target(recognizers: const [Approach(100)])));
    expect(proximity(), .5);
    await tester.pumpWidget(at200(target(recognizers: const [])));
    expect(proximity(), 0);
  });

  testWidgets('a rebuild without it sets the proximity to 0', (tester) async {
    await tester.pumpWidget(at200(target()));
    await (await mouse(tester)).moveTo(const Offset(250, 250));
    expect(proximity(), 1);
    await tester.pumpWidget(at200(target(recognizers: const [])));
    expect(proximity(), 0);
    expect(hover.state.value.isHovered, isTrue);
    expect(log.take(), ['ApproachStarted', 'HoverEntered', 'ApproachEnded']);
  });

  testWidgets('a target with only a press reach senses nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        Row(
          children: [
            const HoverTarget(child: box),
            HoverTarget(controller: hover, pressReach: 20, child: box),
          ],
        ),
      ),
    );
    await (await mouse(tester)).moveTo(const Offset(90, 50));
    expect(hover.state.value.distance, double.infinity);
  });

  testWidgets('with two fingers, the nearest one counts', (tester) async {
    await tester.pumpWidget(at200(target()));
    final near = await tester.startGesture(const Offset(190, 250), pointer: 1);
    final far = await tester.createGesture(pointer: 2);
    await tester.sendEventToBinding(
      const PointerDownEvent(position: Offset(120, 250), device: 2, pointer: 2),
    );
    expect(proximity(), closeTo(.9, 1e-9));
    await near.up();
    expect(proximity(), closeTo(.2, 1e-9));
    await tester.sendEventToBinding(
      const PointerUpEvent(position: Offset(120, 250), device: 2, pointer: 2),
    );
    expect(proximity(), 0);
    expect(far, isNotNull);
  });

  testWidgets('a captured pointer belongs to nobody else', (tester) async {
    final other = HoverController();
    addTearDown(other.dispose);
    await tester.pumpWidget(
      page(
        Row(
          children: [
            HoverTarget(controller: other, child: box),
            target(),
          ],
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(50, 50));
    expect(proximity(), .5);
    other.capture();
    expect(proximity(), 0);
    await gesture.moveTo(const Offset(90, 50));
    expect(proximity(), 0);
    other.release();
    expect(proximity(), closeTo(.9, 1e-9));
  });

  group('in a region', () {
    testWidgets('it goes from the farthest corner to the target', (
      tester,
    ) async {
      // The region is 500 x 300, and the target is at its left border.
      await tester.pumpWidget(
        page(
          HoverRegion(
            child: SizedBox(
              width: 500,
              height: 100,
              child: Align(
                alignment: Alignment.topLeft,
                child: target(recognizers: const [Approach.inRegion()]),
              ),
            ),
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(const Offset(499, 50));
      expect(proximity(), closeTo(.0025, 1e-9));
      expect(log.take(), ['ApproachStarted']);
      await gesture.moveTo(const Offset(300, 50));
      expect(proximity(), .5);
      await gesture.moveTo(const Offset(50, 50));
      expect(proximity(), 1);
      await gesture.moveTo(const Offset(50, 150));
      expect(proximity(), 0, reason: 'outside the region');
    });

    testWidgets('the farthest corner can be the first one', (tester) async {
      await tester.pumpWidget(
        page(
          HoverRegion(
            child: SizedBox(
              width: 500,
              height: 100,
              child: Align(
                alignment: Alignment.topRight,
                child: target(recognizers: const [Approach.inRegion()]),
              ),
            ),
          ),
        ),
      );
      await (await mouse(tester)).moveTo(const Offset(200, 50));
      expect(proximity(), .5);
    });

    testWidgets('a disabled target senses nothing', (tester) async {
      Widget build({required bool enabled}) => page(
        HoverRegion(
          child: HoverEnabled(
            enabled: enabled,
            child: Row(
              children: [
                target(recognizers: const [Approach.inRegion()]),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(enabled: true));
      await (await mouse(tester)).moveTo(const Offset(450, 50));
      expect(proximity(), .5);
      await tester.pumpWidget(build(enabled: false));
      expect(proximity(), 0);
    });

    testWidgets('other widgets in the region do not hide it', (tester) async {
      await tester.pumpWidget(
        page(
          HoverRegion(
            child: Row(
              children: [
                target(recognizers: const [Approach.inRegion()]),
                const ColoredBox(color: Colors.red, child: box),
              ],
            ),
          ),
        ),
      );
      await (await mouse(tester)).moveTo(const Offset(750, 50));
      expect(proximity(), greaterThan(0));
    });

    testWidgets('something on top of the region hides it', (tester) async {
      Widget build({required bool covered}) => page(
        Stack(
          children: [
            HoverRegion(
              child: Row(
                children: [
                  target(recognizers: const [Approach.inRegion()]),
                ],
              ),
            ),
            if (covered)
              const Positioned.fill(child: ColoredBox(color: Colors.red)),
          ],
        ),
      );
      await tester.pumpWidget(build(covered: false));
      await (await mouse(tester)).moveTo(const Offset(450, 50));
      expect(proximity(), .5);
      await tester.pumpWidget(build(covered: true));
      expect(proximity(), 0);
    });

    testWidgets('a target can move to another region', (tester) async {
      final key = GlobalKey();
      Widget build({required bool left}) {
        final child = HoverTarget(
          key: key,
          recognizers: const [Approach.inRegion()],
          controller: hover,
          child: box,
        );
        return page(
          Column(
            children: [
              HoverRegion(child: Row(children: [if (left) child, box])),
              HoverRegion(child: Row(children: [if (!left) child, box])),
            ],
          ),
        );
      }

      await tester.pumpWidget(build(left: true));
      final gesture = await mouse(tester);
      await gesture.moveTo(const Offset(400, 50));
      expect(proximity(), greaterThan(0));
      await tester.pumpWidget(build(left: false));
      expect(proximity(), 0);
      await gesture.moveTo(const Offset(400, 150));
      expect(proximity(), greaterThan(0));
    });
  });
}
