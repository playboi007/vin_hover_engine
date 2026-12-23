/// The examples of the README. Change both together.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

class Preview extends StatefulWidget {
  const Preview({super.key});
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => HoverTarget(
    recognizers: const [Dwell()], // 350 ms
    onEvent: (event) => setState(() {
      if (event is DwellStarted) _open = true;
      if (event is DwellEnded) _open = false;
    }),
    child: Card(
      child: Column(
        children: [
          Text(_open ? 'open' : 'closed'),
          HoverTarget(
            child: FilledButton(onPressed: () {}, child: const Text('Save')),
          ),
        ],
      ),
    ),
  );
}

class GlowPainter extends CustomPainter {
  GlowPainter(this.state, this.painted) : super(repaint: state);
  final ValueListenable<HoverState> state;
  final List<double> painted;

  @override
  void paint(Canvas canvas, Size size) => painted.add(state.value.proximity);

  @override
  bool shouldRepaint(GlowPainter old) => old.state != state;
}

class RestInCorner extends HoverRecognizer {
  const RestInCorner();
  @override
  int get rank => 2; // wins against a Dwell at the same time
  @override
  HoverRecognizerState createState() => _RestInCornerState();
}

class _RestInCornerState extends HoverRecognizerState<RestInCorner> {
  @override
  HoverVote vote(HoverContext c) => c.local.dx < 24 && c.local.dy < 24
      ? HoverVote(c.restSince + 0.2)
      : HoverVote.none;

  @override
  void onStart(HoverContext c) => emit(CornerOpened(c));
}

class CornerOpened extends HoverEvent {
  CornerOpened(super.c);
}

Widget app(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 300, height: 200, child: child)),
  ),
);

void main() {
  testWidgets('rest and preview', (tester) async {
    await tester.pumpWidget(app(const Preview()));
    final gesture = await mouse(tester);
    await gesture.moveTo(tester.getCenter(find.text('Save')));
    await tester.pump(ms(350));
    await tester.pump();
    expect(find.text('closed'), findsOneWidget);
    await gesture.moveTo(tester.getCenter(find.text('closed')));
    await tester.pump(ms(350)); // DwellStarted
    await tester.pump();
    expect(find.text('open'), findsOneWidget);
    await gesture.moveTo(Offset.zero);
    await tester.pump();
    expect(find.text('closed'), findsOneWidget);
  });

  testWidgets('a glow that grows when the pointer comes nearer', (
    tester,
  ) async {
    final painted = <double>[];
    await tester.pumpWidget(
      app(
        HoverRegion(
          child: Card(
            child: Center(
              child: HoverTarget(
                recognizers: const [Approach.inRegion()],
                builder: (context, hover, child) => CustomPaint(
                  painter: GlowPainter(hover.state, painted),
                  child: child,
                ),
                child: TextButton(onPressed: () {}, child: const Text('Open')),
              ),
            ),
          ),
        ),
      ),
    );
    painted.clear();
    final gesture = await mouse(tester);
    final center = tester.getCenter(find.text('Open'));
    for (final dx in [-140.0, -100.0, -60.0, 0.0]) {
      await gesture.moveTo(center + Offset(dx, 0));
      await tester.pump();
    }
    expect(painted, hasLength(4));
    expect(painted, orderedEquals([...painted]..sort()));
    expect(painted.last, 1);
  });

  testWidgets('follow the pointer', (tester) async {
    final done = <String>[];
    late HoverController controller;
    await tester.pumpWidget(
      app(
        HoverTarget(
          recognizers: const [
            Dwell(),
            Link(after: Dwell),
          ],
          onEvent: (event) {
            if (event is LinkStarted) done.add('lift');
            if (event is LinkEnded) {
              event.isDrop
                  ? done.add('drop ${event.global}')
                  : done.add('back');
            }
          },
          builder: (context, hover, child) {
            controller = hover;
            return Stack(
              children: [
                child!,
                ValueListenableBuilder(
                  valueListenable: hover.progress<Link>(),
                  builder: (_, value, _) =>
                      CircularProgressIndicator(value: value),
                ),
              ],
            );
          },
          child: const Card(child: SizedBox.expand()),
        ),
      ),
    );
    double ring() => tester
        .widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        )
        .value!;
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(400, 300));
    await tester.pump(ms(350));
    await tester.pump(ms(450));
    await tester.pump();
    expect(ring(), closeTo(.5, .01));
    await tester.pump(ms(450));
    expect(done, ['lift']);
    await gesture.moveTo(const Offset(10, 20));
    await gesture.down(const Offset(10, 20));
    await gesture.up();
    expect(done, ['lift', 'drop ${const Offset(10, 20)}']);

    done.clear();
    await gesture.moveTo(const Offset(400, 300));
    await tester.pump(ms(350));
    await tester.pump(ms(900));
    controller.stop();
    expect(done, ['lift', 'back']);
  });

  testWidgets('your own recognizer', (tester) async {
    final log = EventLog();
    await tester.pumpWidget(
      app(
        HoverTarget(
          recognizers: const [Dwell(), RestInCorner()],
          onEvent: log.call,
          child: const SizedBox.expand(),
        ),
      ),
    );
    final gesture = await mouse(tester);
    final corner = tester.getTopLeft(find.byType(HoverTarget));
    await gesture.moveTo(corner + const Offset(10, 10));
    await tester.pump(ms(200));
    expect(log.take(), ['HoverEntered', 'CornerOpened']);
    await tester.pump(ms(1000));
    expect(log.take(), isEmpty);
    await gesture.moveTo(Offset.zero);
    await gesture.moveTo(corner + const Offset(50, 50));
    await tester.pump(ms(350));
    expect(log.take(), ['HoverExited', 'HoverEntered', 'DwellStarted']);
  });

  testWidgets('capture when a drag starts', (tester) async {
    final hover = HoverController();
    final log = EventLog();
    addTearDown(hover.dispose);
    await tester.pumpWidget(
      app(
        HoverTarget(
          controller: hover,
          onEvent: log.call,
          child: GestureDetector(
            onPanStart: (_) =>
                hover.capture(cursor: SystemMouseCursors.grabbing),
            child: const ColoredBox(color: Colors.red),
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    await gesture.moveTo(const Offset(400, 300));
    await gesture.down(const Offset(400, 300));
    await gesture.moveTo(const Offset(450, 300));
    await gesture.moveTo(const Offset(10, 10));
    expect(hover.state.value.isCaptured, isTrue);
    expect(hover.state.value.global, const Offset(10, 10));
    await gesture.up();
    hover.release();
    expect(log.take(), [
      'HoverEntered',
      'CaptureEnded released',
      'HoverExited',
    ]);
  });

  testWidgets('a card gets smaller while the user presses harder', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        HoverTarget(
          builder: (context, hover, child) => ListenableBuilder(
            listenable: hover.state,
            builder: (context, child) => Transform.scale(
              scale: 1 - 0.1 * hover.state.value.pressure,
              child: child,
            ),
            child: child,
          ),
          child: const SizedBox(width: 100, height: 100),
        ),
      ),
    );
    final box = find.descendant(
      of: find.byType(HoverTarget),
      matching: find.byType(SizedBox),
    );
    final width = tester.getRect(box).width;
    await (await mouse(tester)).moveTo(tester.getCenter(box));
    HoverEngine.instance.addPressure(0.5, stage: 1);
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.getRect(box).width, closeTo(.95 * width, 1e-6));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(tester.getRect(box).width, width);
  });

  testWidgets('two flicks', (tester) async {
    final done = <String>[];
    await tester.pumpWidget(
      page(
        Padding(
          padding: const EdgeInsets.only(left: 200),
          child: HoverTarget(
            recognizers: const [FlickTo(), FlickAcross()],
            onEvent: (event) {
              if (event is FlickedTo) done.add('open');
              if (event is FlickedAcross) done.add(event.direction.name);
            },
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    final gesture = await mouse(tester);
    var time = 0;
    Future<void> fly(double from, double to) async {
      for (var x = from; (x - to).abs() > 1; x += (to - from) / 20) {
        await gesture.moveTo(Offset(x, 50), timeStamp: ms(time += 8));
        await tester.pump(ms(8));
      }
    }

    await fly(10, 610);
    expect(done, ['right']);
    await fly(610, 250);
    await tester.pump(ms(60));
    expect(done, ['right', 'open']);
  });
}
