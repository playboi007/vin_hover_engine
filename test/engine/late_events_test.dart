import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/harness.dart';
import '../support/scene.dart';

/// While the app is busy, the events wait. Then they arrive together. Here, the
/// clock of the engine moves only by hand.
void main() {
  late double start;

  /// A mouse movement that arrives now, but happened at [at] seconds.
  void moved(double x, double at, {int device = 1}) =>
      HoverEngine.instance.ingest(
        PointerHoverEvent(
          position: Offset(x, 150),
          device: device,
          kind: PointerDeviceKind.mouse,
          timeStamp: Duration(microseconds: ((start + at) * 1e6).round()),
        ),
      );

  /// A target from x = 100 to x = 200, and one from x = 300 to x = 400. The
  /// frame takes some seconds.
  Future<void> show(
    WidgetTester tester,
    EventLog log, {
    HoverController? controller,
    EventLog? second,
    double seconds = 0,
  }) async {
    Widget target(EventLog? log, Dwell dwell, [HoverController? controller]) =>
        SizedBox(
          width: 100,
          child: HoverTarget(
            recognizers: [dwell, const FlickTo()],
            onEvent: log?.call,
            controller: controller,
            child: Builder(
              builder: (context) {
                time += seconds / 2;
                return const SizedBox.expand();
              },
            ),
          ),
        );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            const SizedBox(width: 100),
            target(log, const Dwell(Duration(milliseconds: 250)), controller),
            const SizedBox(width: 100),
            target(second, const Dwell(Duration(milliseconds: 300))),
          ],
        ),
      ),
    );
    start = time - seconds;
  }

  engineTest('a pointer that crossed a target did not rest there', (
    tester,
  ) async {
    final log = EventLog();
    await show(tester, log);
    moved(0, 0);
    time = start + .5;
    for (var i = 1; i <= 50; i++) {
      moved(i * 8, i * .008);
    }
    await tester.pump(ms(10));
    expect(log.events, ['HoverEntered', 'HoverExited']);
  });

  engineTest('a look after a slow frame does not know if the pointer rests', (
    tester,
  ) async {
    final log = EventLog();
    await show(tester, log);
    moved(110, 0);
    await show(tester, log, seconds: .5);
    moved(150, .02);
    moved(210, .04);
    await tester.pump(ms(10));
    expect(log.events, ['HoverEntered', 'HoverExited']);
  });

  engineTest('no event after a slow frame is a rest', (tester) async {
    final log = EventLog();
    await show(tester, log);
    moved(110, 0);
    await show(tester, log, seconds: .5);
    expect(log.events, ['HoverEntered']);
    // The timer has the clock of the tester.
    await tester.pump(ms(250));
    expect(log.events, ['HoverEntered', 'DwellStarted']);
  });

  engineTest('a rest between late events counts, if it goes on', (
    tester,
  ) async {
    final log = EventLog();
    await show(tester, log);
    moved(0, 0);
    time = start + 2;
    moved(150, 1.5);
    expect(log.take(), ['HoverEntered']);
    // Only a small drift.
    moved(152, 1.8);
    expect(log.take(), ['DwellStarted']);
  });

  engineTest('a late timer starts only what it knows', (tester) async {
    final first = EventLog();
    final second = EventLog();
    await show(tester, first, second: second);
    moved(150, 0);
    moved(350, 0, device: 2);
    // The timer of the first target comes 150 ms too late.
    time = start + .4;
    await tester.pump(ms(250));
    expect(first.take(), ['HoverEntered', 'DwellStarted']);
    moved(500, .28, device: 2);
    await tester.pump(ms(10));
    expect(second.events, ['HoverEntered', 'HoverExited']);
  });

  engineTest('late events do not fill the progress', (tester) async {
    final controller = HoverController();
    addTearDown(controller.dispose);
    final progress = controller.progress<Dwell>();
    final values = <double>[];
    progress.addListener(() => values.add(progress.value));
    await show(tester, EventLog(), controller: controller);
    moved(0, 0);
    time = start + .5;
    for (var i = 1; i <= 50; i++) {
      moved(i * 8, i * .008);
    }
    expect(values, everyElement(lessThan(.1)));
  });
}
