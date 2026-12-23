import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const box = SizedBox(width: 100, height: 100);
const center = Offset(50, 50);
const outside = Offset(500, 500);

/// Captures the pointer as soon as it owns the target. Only `start` starts it.
class First extends HoverRecognizer {
  const First();
  @override
  HoverRecognizerState createState() => _HoldState();
}

class Second extends First {
  const Second();
}

/// Starts at once when [First] owns the target.
class Follower extends HoverRecognizer {
  const Follower() : super(after: First);
  @override
  HoverRecognizerState createState() => _FollowerState();
}

class _FollowerState extends HoverRecognizerState<Follower> {
  @override
  HoverVote vote(HoverContext c) => HoverVote(c.now);
}

class _HoldState extends HoverRecognizerState<First> {
  @override
  void onStart(HoverContext c) => capture();
}

void main() {
  late HoverController hover;
  late EventLog log;

  setUp(() {
    log = EventLog();
    hover = HoverController()..events.listen(log.call);
  });
  tearDown(() => hover.dispose());

  HoverTarget target([List<HoverRecognizer> recognizers = const []]) =>
      HoverTarget(controller: hover, recognizers: recognizers, child: box);

  testWidgets('the next owner can capture the same pointer', (tester) async {
    await tester.pumpWidget(page(target(const [First(), Second()])));
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    hover.start<First>();
    log.take();
    hover.start<Second>();
    expect(hover.state.value.owner, Second);
    expect(hover.state.value.isCaptured, isTrue);
    expect(log.take(), ['CaptureEnded replaced']);
    await gesture.moveTo(outside);
    expect(hover.state.value.owner, Second);

    hover.release();
    expect(hover.state.value.owner, isNull);
    expect(log.take(), ['CaptureEnded released', 'HoverExited']);
  });

  testWidgets('a recognizer can follow the owner of a capture', (tester) async {
    await tester.pumpWidget(page(target(const [First(), Follower()])));
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    expect(hover.start<First>(), isTrue);
    expect(hover.state.value.owner, Follower);
    expect(hover.state.value.isCaptured, isFalse);
  });

  testWidgets('nothing starts while the captured pointer is outside', (
    tester,
  ) async {
    await tester.pumpWidget(page(target(const [First()])));
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    hover.capture();
    await gesture.moveTo(outside);
    expect(hover.start<First>(), isFalse);
    expect(hover.state.value.owner, isNull);
    await gesture.moveTo(center);
    expect(hover.start<First>(), isTrue);
    hover.release();
  });

  testWidgets('the capture of the app stays when an owner ends', (
    tester,
  ) async {
    await tester.pumpWidget(page(target(const [Dwell()])));
    final gesture = await mouse(tester);
    await gesture.moveTo(center);
    await tester.pump(ms(350));
    hover.capture();
    log.take();
    await gesture.moveTo(outside);
    expect(log.take(), ['DwellEnded exited']);
    expect(hover.state.value.isCaptured, isTrue);
    await tester.pump(ms(1000));
    expect(log.take(), isEmpty, reason: 'a captured pointer starts nothing');
    await gesture.moveTo(center);
    await tester.pump(ms(1000));
    expect(log.take(), isEmpty);
    hover.release();
    await tester.pump(ms(1));
    expect(log.take(), ['CaptureEnded released', 'DwellStarted']);
  });

  testWidgets('a capture waits for the first pointer', (tester) async {
    await tester.pumpWidget(page(target()));
    hover.capture();
    expect(log.take(), isEmpty);
    expect(hover.state.value.isHovered, isFalse);
    final gesture = await mouse(tester);
    await gesture.moveTo(outside);
    expect(log.take(), ['HoverEntered']);
    expect(hover.state.value.isCaptured, isTrue);
    hover.release();
    expect(log.take(), ['CaptureEnded released', 'HoverExited']);
  });

  testWidgets('each capture has an end, also without a pointer', (
    tester,
  ) async {
    await tester.pumpWidget(page(target()));
    hover.capture();
    hover.release();
    expect(log.take(), ['CaptureEnded released']);

    await tester.pumpWidget(
      page(
        Column(
          children: [
            target(),
            Builder(
              builder: (_) {
                hover
                  ..capture()
                  ..release();
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    expect(log.take(), ['CaptureEnded released']);
  });

  testWidgets('two fingers with one device number are two pointers', (
    tester,
  ) async {
    await tester.pumpWidget(page(target()));
    final first = await tester.startGesture(const Offset(20, 20), pointer: 10);
    final second = await tester.startGesture(const Offset(30, 30), pointer: 11);
    expect(log.take(), ['HoverEntered']);
    await first.up();
    expect(log.take(), isEmpty);
    await second.up();
    expect(log.take(), ['HoverExited']);
  });

  testWidgets('a captured finger lets the other finger free', (tester) async {
    await tester.pumpWidget(page(target()));
    final first = await tester.startGesture(const Offset(20, 20), pointer: 10);
    hover.capture();
    final second = await tester.startGesture(outside, pointer: 11);
    await second.moveTo(outside + const Offset(50, 0));
    expect(hover.state.value.global, const Offset(20, 20));
    await second.up();
    await first.moveTo(const Offset(300, 300));
    expect(hover.state.value.global, const Offset(300, 300));
    hover.release();
    await first.up();
  });
}
