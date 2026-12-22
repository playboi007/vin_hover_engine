import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const box = SizedBox(width: 100, height: 100);
const center = Offset(50, 50);
const outside = Offset(500, 500);

/// Wants the target after some milliseconds of rest.
class Want extends HoverRecognizer {
  const Want(this.after_, {this.rank = 0, this.hold, super.after});
  final int after_;
  @override
  final int rank;
  final int? hold;
  @override
  HoverRecognizerState createState() => _WantState();
}

class WantA extends Want {
  const WantA(super.after_, {super.rank, super.hold, super.after});
}

class WantB extends Want {
  const WantB(super.after_, {super.rank, super.hold, super.after});
}

class WantC extends Want {
  const WantC(super.after_, {super.rank, super.hold, super.after});
}

/// Throws in the method with the name [where].
class Broken extends HoverRecognizer {
  const Broken(this.where, {this.passive = false});
  final String where;
  @override
  final bool passive;
  @override
  int get rank => 9;
  @override
  HoverRecognizerState createState() {
    if (where == 'createState') throw StateError(where);
    return _BrokenState();
  }
}

class _BrokenState extends HoverRecognizerState<Broken> {
  void _run(String method) {
    if (recognizer.where == method) throw StateError(method);
  }

  @override
  HoverVote vote(HoverContext c) {
    _run('vote');
    return HoverVote.none;
  }

  @override
  void onStart(HoverContext c) => _run('onStart');
  @override
  void onUpdate(HoverContext c) => _run('onUpdate');
  @override
  void onEnd(HoverEnd reason, HoverContext c) => _run('onEnd');
  @override
  void dispose() => _run('dispose');
}

/// Writes the calls that it gets.
class Calls extends HoverRecognizer {
  const Calls(this.list, {this.passive = false});
  final List<String> list;
  @override
  final bool passive;
  @override
  HoverRecognizerState createState() => _CallsState();
}

class _CallsState extends HoverRecognizerState<Calls> {
  @override
  HoverVote vote(HoverContext c) => HoverVote(c.restSince + .2);
  @override
  void onStart(HoverContext c) => recognizer.list.add('start');
  @override
  void onUpdate(HoverContext c) => recognizer.list.add('update');
  @override
  void onEnd(HoverEnd reason, HoverContext c) => recognizer.list.add('end');
  @override
  void dispose() => recognizer.list.add('dispose');
}

class _WantState extends HoverRecognizerState<Want> {
  @override
  HoverVote vote(HoverContext c) => HoverVote(
    c.restSince + recognizer.after_ / 1000,
    hold: recognizer.hold == null
        ? null
        : c.restSince + recognizer.hold! / 1000,
  );
}

void main() {
  // These use the normal binding and the clock of the test, like the tests of
  // an app.
  group('dwell', () {
    testWidgets('starts after the time and ends when the pointer leaves', (
      tester,
    ) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      expect(log.take(), ['HoverEntered']);
      await tester.pump(ms(349));
      expect(log.take(), isEmpty);
      await tester.pump(ms(1));
      expect(log.take(), ['DwellStarted']);
      await tester.pump(ms(5000));
      await gesture.moveTo(const Offset(80, 80));
      expect(log.take(), isEmpty, reason: 'it continues on the target');
      await gesture.moveTo(outside);
      expect(log.take(), ['DwellEnded exited', 'HoverExited']);
    });

    testWidgets('a movement starts the time again, a small drift does not', (
      tester,
    ) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pump(ms(300));
      await gesture.moveTo(center + const Offset(20, 0));
      await tester.pump(ms(300));
      await gesture.moveTo(center + const Offset(23, 0));
      await tester.pump(ms(49));
      expect(log.take(), ['HoverEntered']);
      await tester.pump(ms(1));
      expect(log.take(), ['DwellStarted']);
    });

    testWidgets('a rest on a button does not start the dwell of its card', (
      tester,
    ) async {
      final card = EventLog();
      final button = EventLog();
      await tester.pumpWidget(
        cardWithButton(
          card: HoverTarget(recognizers: const [Dwell()], onEvent: card.call),
          button: HoverTarget(
            recognizers: const [Dwell()],
            onEvent: button.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(const Offset(150, 150));
      await tester.pump(ms(1000));
      expect(card.take(), ['HoverEntered']);
      expect(button.take(), ['HoverEntered', 'DwellStarted']);

      await gesture.moveTo(const Offset(60, 60));
      expect(button.take(), ['DwellEnded exited', 'HoverExited']);
      await tester.pump(ms(350));
      expect(card.take(), ['DwellStarted']);

      // The card keeps its dwell, and the button gets its own one.
      await gesture.moveTo(const Offset(150, 150));
      await tester.pump(ms(350));
      expect(card.take(), isEmpty);
      expect(button.take(), ['HoverEntered', 'DwellStarted']);
    });

    testWidgets('content that scrolls under the pointer starts a new time', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final logs = [for (var i = 0; i < 20; i++) EventLog()];
      await tester.pumpWidget(
        page(
          ListView(
            controller: controller,
            children: [
              for (final log in logs)
                HoverTarget(
                  recognizers: const [Dwell()],
                  onEvent: log.call,
                  child: const SizedBox(height: 100),
                ),
            ],
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pump(ms(300));
      controller.jumpTo(100);
      await tester.pump();
      await tester.pump(ms(300));
      expect(logs[0].take(), ['HoverEntered', 'HoverExited']);
      expect(logs[1].take(), ['HoverEntered']);
      await tester.pump(ms(50));
      expect(logs[1].take(), ['DwellStarted']);
    });

    testWidgets('who scrolls does not rest', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pump(ms(300));
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: center, scrollDelta: Offset(0, 10)),
      );
      await tester.pump(ms(349));
      expect(log.take(), ['HoverEntered']);
      await tester.pump(ms(1));
      expect(log.take(), ['DwellStarted']);
    });

    testWidgets('a click closes the target until the pointer moves', (
      tester,
    ) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await gesture.down(center);
      await gesture.up();
      await tester.pump(ms(2000));
      expect(log.take(), ['HoverEntered']);
      await gesture.moveTo(center + const Offset(3, 0));
      await tester.pump(ms(2000));
      expect(log.take(), isEmpty, reason: 'only a small drift');
      await gesture.moveTo(center + const Offset(10, 0));
      await tester.pump(ms(350));
      expect(log.take(), ['DwellStarted']);
    });

    testWidgets('no dwell starts while a button is down', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await gesture.down(center);
      await gesture.moveTo(center + const Offset(20, 0));
      await tester.pump(ms(1000));
      expect(log.take(), ['HoverEntered']);
      await gesture.up();
      await tester.pump();
      expect(log.take(), ['DwellStarted'], reason: 'it rested long enough');
    });

    testWidgets('a finger that rests is a dwell', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final finger = await tester.startGesture(center);
      await tester.pump(ms(350));
      expect(log.take(), ['HoverEntered', 'DwellStarted']);
      await finger.up();
      expect(log.take(), ['DwellEnded exited', 'HoverExited']);
    });

    testWidgets('a scroll wheel does not disturb a finger', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final finger = await tester.startGesture(center);
      await tester.pump(ms(300));
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: outside, scrollDelta: Offset(0, 9)),
      );
      await tester.pump(ms(50));
      expect(log.take(), ['HoverEntered', 'DwellStarted']);
      await finger.up();
    });

    testWidgets('a press that ends outside is over', (tester) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Approach(200), Dwell()],
            controller: hover,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await gesture.down(center);
      expect(hover.state.value.isPressed, isTrue);
      await gesture.moveTo(const Offset(200, 50));
      expect(hover.state.value.isPressed, isFalse);
      await gesture.up();
      await gesture.moveTo(center);
      expect(hover.state.value.isPressed, isFalse);
      await tester.pump(ms(350));
      expect(hover.state.value.owner, Dwell);
    });

    testWidgets('a cancelled finger ends it', (tester) async {
      final log = EventLog();
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: const [Dwell()],
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final finger = await tester.startGesture(center);
      await tester.pump(ms(350));
      await finger.cancel();
      expect(log.take(), [
        'HoverEntered',
        'DwellStarted',
        'DwellEnded canceled',
        'HoverExited',
      ]);
    });

    testWidgets('a second dwell can follow the first one', (tester) async {
      final log = EventLog();
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: [const Dwell(), Dwell.after(Dwell, ms(1000))],
            controller: hover,
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      await tester.pump(ms(350));
      expect(log.take(), ['HoverEntered', 'DwellStarted']);
      await tester.pump(ms(999));
      expect(log.take(), isEmpty);
      await tester.pump(ms(1));
      expect(log.take(), ['DwellEnded replaced', 'DwellStarted']);
    });
  });

  group('link', () {
    Future<(TestGesture, EventLog, HoverController)> open(
      WidgetTester tester, {
      List<HoverRecognizer> recognizers = const [Dwell(), Link(after: Dwell)],
    }) async {
      final log = EventLog();
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(
            recognizers: recognizers,
            controller: hover,
            onEvent: log.call,
            child: box,
          ),
        ),
      );
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      return (gesture, log, hover);
    }

    testWidgets('follows a dwell, and a click drops it', (tester) async {
      final (gesture, log, hover) = await open(tester);
      await tester.pump(ms(350));
      expect(log.take(), ['HoverEntered', 'DwellStarted']);
      await tester.pump(ms(899));
      expect(log.take(), isEmpty);
      await tester.pump(ms(1));
      expect(log.take(), ['DwellEnded replaced', 'LinkStarted']);
      expect(hover.state.value.owner, Link);
      expect(hover.state.value.isCaptured, isTrue);

      await gesture.moveTo(outside);
      expect(log.take(), isEmpty);
      expect(hover.state.value.local, outside);
      await tester.pump(ms(3000));

      await gesture.down(outside);
      expect(log.take(), isEmpty);
      await gesture.up();
      expect(log.all.whereType<LinkEnded>().single.isDrop, isTrue);
      expect(log.take(), [
        'LinkEnded finished',
        'CaptureEnded finished',
        'HoverExited',
      ]);
      expect(hover.state.value.isCaptured, isFalse);
    });

    testWidgets('a drop on the target does not start again at once', (
      tester,
    ) async {
      final (gesture, log, _) = await open(tester);
      await tester.pump(ms(350));
      await tester.pump(ms(900));
      log.take();
      await gesture.down(center);
      await gesture.up();
      expect(log.take(), ['LinkEnded finished', 'CaptureEnded finished']);
      await tester.pump(ms(3000));
      expect(log.take(), isEmpty);
      await gesture.moveTo(center + const Offset(0, 10));
      await tester.pump(ms(350));
      expect(log.take(), ['DwellStarted']);
    });

    testWidgets('Escape ends it, and that is no drop', (tester) async {
      final (_, log, hover) = await open(tester);
      await tester.pump(ms(350));
      await tester.pump(ms(900));
      log.take();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(log.all.whereType<LinkEnded>().single.isDrop, isFalse);
      expect(log.take(), ['LinkEnded escape', 'CaptureEnded escape']);
      expect(hover.state.value.owner, isNull);
    });

    testWidgets('without after, it starts alone and can have a delay', (
      tester,
    ) async {
      final (_, log, _) = await open(
        tester,
        recognizers: [Link(time: ms(500), delay: ms(200))],
      );
      await tester.pump(ms(699));
      expect(log.take(), ['HoverEntered']);
      await tester.pump(ms(1));
      expect(log.take(), ['LinkStarted']);
    });

    testWidgets('the app can stop it', (tester) async {
      final (_, log, hover) = await open(tester);
      await tester.pump(ms(350));
      await tester.pump(ms(900));
      log.take();
      hover.stop();
      expect(log.take(), ['LinkEnded released', 'CaptureEnded released']);
      await tester.pump(ms(3000));
      expect(log.take(), isEmpty, reason: 'not again without a movement');
    });

    testWidgets('a removed target ends it', (tester) async {
      final (_, _, hover) = await open(tester);
      final log = EventLog();
      hover.events.listen(log.call);
      await tester.pump(ms(350));
      await tester.pump(ms(900));
      log.take();
      await tester.pumpWidget(page(const SizedBox()));
      expect(log.take(), [
        'LinkEnded targetRemoved',
        'CaptureEnded targetRemoved',
        'HoverExited',
      ]);
    });
  });

  group('who wins', () {
    Future<HoverController> rest(
      WidgetTester tester,
      List<HoverRecognizer> recognizers,
    ) async {
      final hover = HoverController();
      addTearDown(hover.dispose);
      await tester.pumpWidget(
        page(
          HoverTarget(recognizers: recognizers, controller: hover, child: box),
        ),
      );
      await (await mouse(tester)).moveTo(center);
      return hover;
    }

    testWidgets('the first one gets the target, and the other one waits', (
      tester,
    ) async {
      final hover = await rest(tester, const [WantA(300), WantB(200)]);
      await tester.pump(ms(200));
      expect(hover.state.value.owner, WantB);
      await tester.pump(ms(1000));
      expect(hover.state.value.owner, WantB);
    });

    testWidgets('at the same time, the higher rank wins', (tester) async {
      final hover = await rest(tester, const [WantA(200), WantB(200, rank: 1)]);
      await tester.pump(ms(200));
      expect(hover.state.value.owner, WantB);
    });

    testWidgets('at the same time and rank, the first in the list wins', (
      tester,
    ) async {
      final hover = await rest(tester, const [WantB(200), WantA(200)]);
      await tester.pump(ms(200));
      expect(hover.state.value.owner, WantB);
    });

    testWidgets('a hold makes a lower rank wait', (tester) async {
      final hover = await rest(tester, const [
        WantA(200),
        WantB(500, rank: 1, hold: 400),
      ]);
      await tester.pump(ms(399));
      expect(hover.state.value.owner, isNull);
      await tester.pump(ms(1));
      expect(hover.state.value.owner, WantA);
    });

    testWidgets('a hold does not stop an equal rank', (tester) async {
      final hover = await rest(tester, const [
        WantA(200, rank: 1),
        WantB(500, rank: 1, hold: 400),
      ]);
      await tester.pump(ms(200));
      expect(hover.state.value.owner, WantA);
    });

    testWidgets('a late look keeps the order in time', (tester) async {
      final hover = await rest(tester, const [WantA(300, rank: 5), WantB(200)]);
      // The app was busy for a second. So both times are over when it looks.
      final engine = HoverEngine.instance;
      final clock = engine.clock;
      engine.clock = () => clock() + 1;
      addTearDown(() => engine.clock = clock);
      await (await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        pointer: 1,
      )).moveTo(center + const Offset(1, 0));
      expect(hover.state.value.owner, WantB);
    });

    testWidgets('three recognizers can follow each other', (tester) async {
      final hover = await rest(tester, const [
        WantC(300, after: WantB),
        WantB(200, after: WantA),
        WantA(100),
      ]);
      final owners = <Type?>[];
      hover.state.addListener(() => owners.add(hover.state.value.owner));
      for (var i = 0; i < 4; i++) {
        await tester.pump(ms(100));
      }
      expect(owners, [WantA, WantB, WantC]);
    });

    testWidgets('a recognizer with after needs that owner', (tester) async {
      final hover = await rest(tester, const [WantA(200, after: WantB)]);
      await tester.pump(ms(2000));
      expect(hover.state.value.owner, isNull);
    });
  });

  group('a recognizer', () {
    Widget build(List<HoverRecognizer> recognizers, {EventLog? log}) => page(
      HoverTarget(recognizers: recognizers, onEvent: log?.call, child: box),
    );

    testWidgets('gets each call at the correct time', (tester) async {
      final calls = <String>[];
      List<String> take() {
        final result = List.of(calls);
        calls.clear();
        return result;
      }

      await tester.pumpWidget(build([Calls(calls)]));
      final gesture = await mouse(tester);
      await gesture.moveTo(center);
      expect(take(), isEmpty);
      await tester.pump(ms(200));
      expect(take(), ['start', 'update'], reason: 'an update comes directly');
      await tester.pump(ms(200));
      await tester.pumpWidget(build([Calls(calls)]));
      expect(take(), ['update'], reason: 'the configuration is new');
      await gesture.moveTo(center + const Offset(1, 0));
      expect(take(), ['update']);
      await gesture.moveTo(outside);
      expect(take(), ['end', 'dispose']);
    });

    for (final passive in [false, true]) {
      for (final method in [
        'createState',
        if (!passive) 'vote',
        if (passive) ...['onStart', 'onUpdate', 'onEnd'],
        'dispose',
      ]) {
        final kind = passive ? 'passive' : 'waiting';
        testWidgets('an error in $method ($kind) stays there', (tester) async {
          final errors = <Object>[];
          final old = FlutterError.onError;
          FlutterError.onError = (details) => errors.add(details.exception);
          final log = EventLog();
          final all = [
            Broken(method, passive: passive),
            const Dwell(),
            const Approach(100),
          ];
          await tester.pumpWidget(build(all, log: log));
          final gesture = await mouse(tester);
          await gesture.moveTo(center);
          await tester.pump(ms(350));
          await gesture.moveTo(outside);
          FlutterError.onError = old;
          expect(errors, isNotEmpty);
          expect(errors, everyElement(isStateError));
          expect(log.take(), [
            'ApproachStarted',
            'HoverEntered',
            'DwellStarted',
            'DwellEnded exited',
            'HoverExited',
            'ApproachEnded',
          ]);
        });
      }
    }
  });
}
