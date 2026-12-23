import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);
const box = SizedBox(width: 100, height: 100);

/// A mouse with an event every [step] milliseconds. It moves the clock too.
class Hand {
  Hand(this.tester, this.gesture, {this.step = 8});

  static Future<Hand> at(
    WidgetTester tester,
    Offset position, {
    int step = 8,
  }) async {
    final hand = Hand(tester, await mouse(tester), step: step);
    await hand._go(position);
    await tester.pump(ms(500));
    return hand;
  }

  final WidgetTester tester;
  final TestGesture gesture;
  final int step;
  late Offset position;

  Future<void> _go(Offset to) async {
    position = to;
    await gesture.moveTo(
      to,
      timeStamp: Duration(
        microseconds: (HoverEngine.instance.now * 1e6).round(),
      ),
    );
  }

  /// With one speed from the start to the end, in pixels for each second.
  Future<void> fly(Offset to, double speed) async {
    final from = position;
    final way = to - from;
    final steps = (way.distance / speed / step * 1000).ceil();
    for (var i = 1; i <= steps; i++) {
      await tester.pump(ms(step));
      await _go(from + way * (i / steps));
    }
  }

  /// As a person moves to something: first faster, then slower (minimum jerk).
  Future<void> reach(Offset to, int time) async {
    final from = position;
    for (var t = step; t <= time; t += step) {
      await tester.pump(ms(step));
      final x = t / time;
      final part = x * x * x * (10 - 15 * x + 6 * x * x);
      await _go(from + (to - from) * part);
    }
  }
}

/// A target at (400, 200) with the size 100 x 100.
Widget at400(Widget child) => page(
  Padding(padding: const EdgeInsets.only(left: 400, top: 200), child: child),
);
const center = Offset(450, 250);

void main() {
  late HoverController hover;
  late EventLog log;
  setUp(() {
    log = EventLog();
    hover = HoverController();
  });
  tearDown(() => hover.dispose());

  Widget target(List<HoverRecognizer> recognizers, {Widget child = box}) =>
      HoverTarget(
        recognizers: recognizers,
        controller: hover,
        onEvent: log.call,
        child: child,
      );

  group('to', () {
    testWidgets('a sudden stop on the target', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo(), Dwell()])));
      final hand = await Hand.at(tester, const Offset(50, 240));
      await hand.fly(center, 2000);
      await tester.pump(ms(59));
      expect(log.take(), ['HoverEntered']);
      await tester.pump(ms(1));
      final flick = log.all.single as FlickedTo;
      expect(flick.direction, AxisDirection.right);
      expect(flick.velocity.dx, closeTo(2000, 100));
      expect(flick.velocity.dy, closeTo(50, 10));
      expect(flick.global, center);
      expect(log.take(), ['FlickedTo']);
      expect(hover.state.value.owner, FlickTo);
      await tester.pump(ms(2000));
      expect(log.take(), isEmpty, reason: 'it won against the dwell');

      await hand.fly(const Offset(450, 500), 300);
      expect(log.take(), ['HoverExited']);
      expect(hover.state.value.owner, isNull);
    });

    testWidgets('each direction', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo()])));
      for (final (from, direction) in [
        (const Offset(100, 250), AxisDirection.right),
        (const Offset(780, 250), AxisDirection.left),
        (const Offset(450, 590), AxisDirection.up),
        (const Offset(450, 0), AxisDirection.down),
      ]) {
        final hand = await Hand.at(tester, from);
        await hand.fly(center, 1500);
        await tester.pump(ms(60));
        expect(log.all.whereType<FlickedTo>().map((e) => e.direction), [
          direction,
        ]);
        await hand.gesture.moveTo(Offset.zero);
        await hand.gesture.removePointer();
        log.take();
      }
    });

    testWidgets('a normal movement to the target is a dwell', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo(), Dwell()])));
      for (final time in [200, 300, 500, 800]) {
        for (final from in const [Offset(0, 250), Offset(300, 250)]) {
          final hand = await Hand.at(tester, from);
          await hand.reach(center, time);
          await tester.pump(ms(500));
          expect(log.take(), ['HoverEntered', 'DwellStarted'], reason: '$time');
          await hand.gesture.moveTo(Offset.zero);
          await hand.gesture.removePointer();
          log.take();
        }
      }
    });

    testWidgets('too slow, or with a higher limit', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 900);
      await tester.pump(ms(100));
      expect(log.take(), ['HoverEntered']);
      await tester.pumpWidget(at400(target(const [FlickTo(speed: 3000)])));
      await hand.fly(const Offset(50, 250), 5000);
      await hand.fly(center, 2500);
      await tester.pump(ms(100));
      expect(log.take(), ['HoverExited', 'HoverEntered']);
      await hand.fly(const Offset(50, 250), 5000);
      await hand.fly(center, 3500);
      await tester.pump(ms(100));
      expect(log.take(), ['HoverExited', 'HoverEntered', 'FlickedTo']);
    });

    testWidgets('a short and fast flick from a rest', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo()])));
      final hand = await Hand.at(tester, const Offset(370, 250));
      await hand.fly(center, 2000);
      await tester.pump(ms(60));
      expect(log.take(), ['HoverEntered', 'FlickedTo']);
    });

    testWidgets('a small drift after the stop does not matter', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 2000);
      await hand.fly(center + const Offset(3, 0), 100);
      await tester.pump(ms(60));
      expect(
        log.all.whereType<FlickedTo>().single.velocity.dx,
        greaterThan(1500),
      );
    });

    testWidgets('it wins against a dwell with no time', (tester) async {
      await tester.pumpWidget(
        at400(target(const [Dwell(Duration.zero), FlickTo()])),
      );
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 2000);
      await tester.pump(ms(60));
      expect(log.take(), ['HoverEntered', 'FlickedTo']);
      await hand.fly(Offset.zero, 500);
      await hand.fly(center, 500);
      expect(log.take(), ['HoverExited', 'HoverEntered', 'DwellStarted']);
    });

    testWidgets('a link can follow it', (tester) async {
      await tester.pumpWidget(
        at400(target([const FlickTo(), Link(after: FlickTo, time: ms(200))])),
      );
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 2000);
      await tester.pump(ms(60));
      await tester.pump(ms(200));
      expect(log.take(), ['HoverEntered', 'FlickedTo', 'LinkStarted']);
      await hand.gesture.down(center);
      await hand.gesture.up();
    });

    testWidgets('only the top target gets it', (tester) async {
      final card = EventLog();
      await tester.pumpWidget(
        cardWithButton(
          card: HoverTarget(recognizers: const [FlickTo()], onEvent: card.call),
          button: target(const [FlickTo()]) as HoverTarget,
        ),
      );
      final hand = await Hand.at(tester, const Offset(600, 150));
      await hand.fly(const Offset(150, 150), 2000);
      await tester.pump(ms(60));
      expect(card.take(), ['HoverEntered']);
      expect(log.take(), ['HoverEntered', 'FlickedTo']);
    });

    testWidgets('not with a button down, but with a finger', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.gesture.down(const Offset(50, 250));
      await hand.fly(center, 2000);
      await tester.pump(ms(60));
      expect(log.take(), ['HoverEntered']);
      await hand.gesture.up();
      await tester.pump(ms(60));
      expect(log.take(), isEmpty);
      await hand.gesture.moveTo(Offset.zero);
      log.take();

      final finger = Hand(
        tester,
        await tester.startGesture(const Offset(50, 250)),
      )..position = const Offset(50, 250);
      await finger.fly(center, 2000);
      await tester.pump(ms(60));
      expect(log.take(), ['HoverEntered', 'FlickedTo']);
      await finger.gesture.up();
    });

    testWidgets('a target that comes to the pointer is no flick', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        page(
          ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 600),
              target(const [FlickTo()]),
              const SizedBox(height: 600),
            ],
          ),
        ),
      );
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(const Offset(300, 250), 2000);
      await tester.pump(ms(10));
      scroll.jumpTo(400);
      await tester.pump();
      await tester.pump(ms(60));
      expect(log.take(), ['HoverEntered']);
    });

    testWidgets('who scrolls directly after it makes no flick', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickTo()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 2000);
      await tester.pump(ms(20));
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: center, scrollDelta: Offset(0, 9)),
      );
      await tester.pump(ms(8));
      await hand.gesture.moveTo(center + const Offset(1, 0));
      await tester.pump(ms(500));
      expect(log.take(), ['HoverEntered']);
    });
  });

  group('across', () {
    testWidgets('through the target and out on the other side', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickAcross(), Dwell()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(const Offset(750, 250), 2000);
      final flick = log.all.whereType<FlickedAcross>().single;
      expect(flick.direction, AxisDirection.right);
      expect(flick.velocity.dx, closeTo(2000, 100));
      expect(log.take(), ['HoverEntered', 'HoverExited', 'FlickedAcross']);
      expect(hover.state.value.owner, isNull);
      await hand.fly(const Offset(50, 250), 2000);
      expect(
        log.all.whereType<FlickedAcross>().single.direction,
        AxisDirection.left,
      );
    });

    testWidgets('a stop on the target is not across', (tester) async {
      await tester.pumpWidget(
        at400(target(const [FlickAcross(), FlickTo(), Dwell()])),
      );
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 2000);
      await tester.pump(ms(60));
      await hand.fly(const Offset(750, 250), 2000);
      expect(log.take(), ['HoverEntered', 'FlickedTo', 'HoverExited']);
    });

    testWidgets('a slow part on the target is not across', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickAcross()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(const Offset(420, 250), 2000);
      await hand.fly(const Offset(480, 250), 300);
      await hand.fly(const Offset(750, 250), 2000);
      expect(log.take(), ['HoverEntered', 'HoverExited']);
      await hand.fly(const Offset(50, 250), 900);
      expect(log.take(), ['HoverEntered', 'HoverExited']);
    });

    testWidgets('only a corner, or back on the same side', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickAcross()])));
      final hand = await Hand.at(tester, const Offset(300, 50));
      await hand.fly(const Offset(300, 350), 2000);
      expect(log.take(), isEmpty, reason: 'beside the target');
      await tester.pump(ms(200));
      // In at the left side at (400, 250), and out at the top at (450, 200).
      await hand.fly(const Offset(600, 50), 2000);
      expect(log.take(), ['HoverEntered', 'HoverExited']);
      // In and out on the left side.
      await hand.fly(const Offset(300, 250), 6000);
      await tester.pump(ms(200));
      log.take();
      await hand.fly(const Offset(480, 250), 2000);
      await hand.fly(const Offset(300, 250), 2000);
      expect(log.take(), ['HoverEntered', 'HoverExited']);
    });

    testWidgets('a small target, with no event on it', (tester) async {
      await tester.pumpWidget(
        at400(
          target(const [
            FlickAcross(),
          ], child: const SizedBox(width: 20, height: 20)),
        ),
      );
      // 80 px between two events.
      final hand = await Hand.at(tester, const Offset(40, 210), step: 16);
      await hand.fly(const Offset(760, 210), 5000);
      expect(log.take(), ['FlickedAcross']);
      await hand.fly(const Offset(410, 10), 5000);
      await tester.pump(ms(200));
      expect(log.take(), isEmpty);
      await hand.fly(const Offset(410, 580), 5000);
      expect(log.all.single, isA<FlickedAcross>());
      expect((log.all.single as Flicked).direction, AxisDirection.down);
    });

    testWidgets('one step can go from the target to a far place', (
      tester,
    ) async {
      await tester.pumpWidget(
        at400(
          target(const [
            FlickAcross(),
          ], child: const SizedBox(width: 20, height: 20)),
        ),
      );
      final hand = await Hand.at(tester, const Offset(0, 210), step: 16);
      await hand.fly(const Offset(300, 210), 9000);
      await tester.pump(ms(16));
      await hand._go(const Offset(410, 210));
      await tester.pump(ms(16));
      await hand._go(const Offset(700, 210));
      expect(log.take(), ['HoverEntered', 'HoverExited', 'FlickedAcross']);
    });

    testWidgets('all rows on the way get it', (tester) async {
      final logs = [for (var i = 0; i < 10; i++) EventLog()];
      await tester.pumpWidget(
        page(
          Column(
            children: [
              const SizedBox(height: 100),
              for (final log in logs)
                HoverTarget(
                  recognizers: const [FlickAcross()],
                  onEvent: log.call,
                  child: const SizedBox(width: 300, height: 40),
                ),
            ],
          ),
        ),
      );
      final hand = await Hand.at(tester, const Offset(150, 5));
      await hand.fly(const Offset(150, 595), 6000);
      final counts = [
        for (final l in logs) l.all.whereType<FlickedAcross>().length,
      ];
      expect(counts, everyElement(1));
    });

    testWidgets('not with a button down', (tester) async {
      await tester.pumpWidget(at400(target(const [FlickAcross()])));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.gesture.down(const Offset(50, 250));
      await hand.fly(const Offset(750, 250), 2000);
      await hand.gesture.up();
      expect(log.take(), ['HoverEntered', 'HoverExited']);
    });

    testWidgets('content that moves is no flick', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        page(
          ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 600),
              target(const [FlickAcross()]),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      );
      final hand = await Hand.at(tester, const Offset(50, 300));
      await hand.fly(const Offset(100, 300), 2000);
      for (var i = 0; i <= 60; i++) {
        scroll.jumpTo(i * 15);
        await tester.pump(ms(1));
      }
      expect(log.take(), ['HoverEntered', 'HoverExited']);
    });

    testWidgets('a target that jumps over the pointer is no flick', (
      tester,
    ) async {
      final scroll = ScrollController(initialScrollOffset: 250);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        page(
          ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 600),
              target(const [FlickAcross()]),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      );
      // It is 100 px below the pointer, and then 50 px above it.
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(const Offset(400, 250), 2000);
      scroll.jumpTo(500);
      await tester.pump(ms(1));
      await hand.fly(const Offset(750, 250), 2000);
      expect(log.take(), isEmpty);
    });

    testWidgets('a removed or covered target gets nothing', (tester) async {
      Widget build({required bool covered}) => Stack(
        textDirection: TextDirection.ltr,
        children: [
          at400(target(const [FlickAcross()])),
          if (covered)
            const Positioned.fill(child: ColoredBox(color: Color(0xFFFFFFFF))),
        ],
      );
      await tester.pumpWidget(build(covered: false));
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(center, 2000);
      await tester.pumpWidget(build(covered: true));
      await hand.fly(const Offset(750, 250), 2000);
      expect(log.take(), ['HoverEntered', 'HoverExited']);
      await hand.fly(const Offset(50, 250), 2000);
      expect(log.take(), isEmpty);
    });

    testWidgets('a rotated target', (tester) async {
      await tester.pumpWidget(
        at400(
          Transform.rotate(
            angle: math.pi / 2,
            child: target(const [FlickAcross()]),
          ),
        ),
      );
      final hand = await Hand.at(tester, const Offset(50, 250));
      await hand.fly(const Offset(750, 250), 2000);
      expect(
        log.all.whereType<FlickedAcross>().single.direction,
        AxisDirection.right,
      );
    });

    // Random straight lines. A line that goes through most of the box is a
    // flick, for each event rate and each size, and never two times.
    testWidgets('random lines: the same as a calculation', (tester) async {
      final random = math.Random(3);
      for (var seed = 0; seed < seeds; seed++) {
        final rect = Rect.fromLTWH(
          200 + random.nextInt(200).toDouble(),
          150 + random.nextInt(200).toDouble(),
          20 + random.nextInt(150).toDouble(),
          20 + random.nextInt(100).toDouble(),
        );
        await tester.pumpWidget(
          page(
            Padding(
              padding: EdgeInsets.only(left: rect.left, top: rect.top),
              child: target(const [
                FlickAcross(),
              ], child: SizedBox(width: rect.width, height: rect.height)),
            ),
          ),
        );
        // Both ends are far away from the box.
        Offset end() =>
            Offset(random.nextInt(800).toDouble(), random.nextBool() ? 5 : 595);
        final from = end();
        final to = end();
        if ((to - from).distance < 300) continue;
        final hand = await Hand.at(tester, from, step: random.nextInt(14) + 3);
        log.take();
        await hand.fly(to, 1500.0 + random.nextInt(6000));
        var inside = Rect.zero;
        for (var i = 0; i <= 20000; i++) {
          final p = Offset.lerp(from, to, i / 20000)!;
          if (!rect.contains(p)) continue;
          inside = inside == Rect.zero
              ? Rect.fromPoints(p, p)
              : inside.expandToInclude(Rect.fromPoints(p, p));
        }
        final part = math.max(
          inside.width / rect.width,
          inside.height / rect.height,
        );
        final flicks = log.all.whereType<FlickedAcross>().length;
        if ((part - .75).abs() > .01) {
          expect(flicks, part > .75 ? 1 : 0, reason: 'seed $seed, part $part');
        }
        await hand.gesture.removePointer();
        log.take();
      }
    });
  });
}
