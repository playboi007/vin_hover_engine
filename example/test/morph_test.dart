import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';
import 'package:vin_hover_engine_example/demo/demo_page.dart';
import 'package:vin_hover_engine_example/morph/morph_painters.dart';
import 'package:vin_hover_engine_example/morph/morph_recognizer.dart';
import 'package:vin_hover_engine_example/morph/morph_surface.dart';

/// Fake engine time in seconds. It only goes up, so the singleton engine never
/// sees time run backwards from one test to the next.
double _now = 100;

const _frame = Duration(milliseconds: 16);

/// The demo page with one mouse pointer and the fake clock.
class _Rig {
  _Rig(this.tester, this.mouse);

  final WidgetTester tester;
  final TestGesture mouse;
  Offset position = Offset.zero;

  MorphRecognizer get morph =>
      tester.widget<MorphSurface>(find.byType(MorphSurface)).recognizer;

  Rect get card => tester.getRect(find.byType(MorphSurface));

  /// A spot on the front card that is not on the link spot.
  Offset get frontSpot => card.topLeft + const Offset(190, 50);

  Offset get linkButton => tester.getCenter(find.byKey(DemoKeys.linkButton));

  Offset get unlinkButton =>
      tester.getCenter(find.byKey(DemoKeys.unlinkButton));

  Duration get _stamp => Duration(microseconds: (_now * 1e6).round());

  static Future<_Rig> open(WidgetTester tester) async {
    await tester.pumpWidget(const DemoApp());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final rig = _Rig(tester, mouse);
    await mouse.addPointer(location: Offset.zero, timeStamp: rig._stamp);
    // Two moves away from the card, so the engine drops the old still point.
    await rig.moveTo(const Offset(2, 2));
    await rig.moveTo(const Offset(40, 40));
    return rig;
  }

  /// Moves the clock and the frames together.
  Future<void> advance(double seconds) async {
    final end = _now + seconds;
    while (_now < end - 1e-9) {
      _now += _frame.inMicroseconds / 1e6;
      await tester.pump(_frame);
    }
  }

  Future<void> advanceUntil(MorphPhase phase, {double limit = 3}) async {
    final end = _now + limit;
    while (morph.phase != phase && _now < end) {
      await advance(0.016);
    }
    expect(morph.phase, phase);
  }

  /// One pointer jump. The time before it is long, so the jump has no speed
  /// and does not count as an abrupt stop.
  Future<void> moveTo(Offset target) async {
    await advance(0.5);
    await jumpTo(target);
  }

  /// A pointer jump at the current time.
  Future<void> jumpTo(Offset target) async {
    position = target;
    await mouse.moveTo(target, timeStamp: _stamp);
    await tester.pump();
  }

  Future<void> click() async {
    await mouse.down(position, timeStamp: _stamp);
    await tester.pump();
    await mouse.up(timeStamp: _stamp);
    await tester.pump();
  }

  /// The snapshot images need the real event loop. The fake clock stands still.
  Future<void> capture() async {
    for (var i = 0; i < 200 && morph.phase == MorphPhase.capturing; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(morph.phase, MorphPhase.morphing);
  }

  Future<void> revealByLinkButton() async {
    await moveTo(linkButton);
    await click();
    await capture();
    await advanceUntil(MorphPhase.revealed);
  }

  /// Unmounts the page and lets the engine ticker stop.
  Future<void> close() async {
    await mouse.removePointer(timeStamp: _stamp);
    await tester.pumpWidget(const SizedBox());
    await advance(0.5);
  }
}

void _morphTest(String name, Future<void> Function(_Rig rig) body) {
  testWidgets(name, (tester) async {
    final engine = HoverEngine.instance;
    final realClock = engine.clock;
    engine.clock = () => _now;
    addTearDown(() => engine.clock = realClock);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);

    final rig = await _Rig.open(tester);
    try {
      await body(rig);
    } finally {
      // This must run before the end of the test body, not in a tear down,
      // because the test binding rejects a ticker that is still active.
      await rig.close();
    }
  });
}

/// The front widget is visible.
double _frontOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find
          .ancestor(
            of: find.byKey(DemoKeys.linkButton),
            matching: find.byType(Opacity),
          )
          .first,
    )
    .opacity;

void main() {
  _morphTest('a dwell on the front card starts the morph and shows the back', (
    rig,
  ) async {
    await rig.moveTo(rig.frontSpot);
    await rig.advance(0.2);
    expect(rig.morph.phase, MorphPhase.idle, reason: 'dwell is not done');
    expect(find.byKey(DemoKeys.unlinkButton).hitTestable(), findsNothing);

    await rig.advanceUntil(MorphPhase.capturing, limit: 0.3);
    expect(rig.morph.manual, isFalse);
    await rig.capture();
    await rig.advanceUntil(MorphPhase.revealed);

    expect(_frontOpacity(rig.tester), 0);
    expect(find.byKey(DemoKeys.unlinkButton).hitTestable(), findsOneWidget);
  });

  _morphTest('a click on the Link button starts the morph with no dwell', (
    rig,
  ) async {
    await rig.moveTo(rig.linkButton);
    final arrived = _now;
    await rig.click();

    expect(_now, arrived, reason: 'no time passed for a dwell');
    expect(rig.morph.phase, MorphPhase.capturing);
    expect(rig.morph.manual, isTrue);

    await rig.capture();
    await rig.advanceUntil(MorphPhase.revealed);
    expect(_frontOpacity(rig.tester), 0);
  });

  _morphTest('the unlink icon stops the link and goes back to the front', (
    rig,
  ) async {
    await rig.revealByLinkButton();
    await rig.advance(0.4);
    expect(rig.morph.link, greaterThan(0), reason: 'the ring is filling');

    await rig.jumpTo(rig.unlinkButton);
    await rig.click();
    expect(rig.morph.phase, MorphPhase.unmorphing);
    expect(rig.morph.link, 0);

    await rig.advanceUntil(MorphPhase.idle);
    await rig.advance(1.5);
    expect(rig.morph.history, isNot(contains(MorphPhase.linked)));
    expect(_frontOpacity(rig.tester), 1);
    expect(find.byKey(DemoKeys.unlinkButton).hitTestable(), findsNothing);
  });

  _morphTest('after unlink, a still pointer does not start a new morph', (
    rig,
  ) async {
    await rig.revealByLinkButton();
    await rig.jumpTo(rig.unlinkButton);
    await rig.click();
    await rig.advanceUntil(MorphPhase.idle);

    final phases = rig.morph.history.length;
    await rig.advance(3);
    expect(rig.morph.history.length, phases);
    expect(rig.morph.phase, MorphPhase.idle);

    // A jitter inside the dwell radius is still a still pointer. So only the
    // disarm rule can stop a new dwell here.
    await rig.jumpTo(rig.position + const Offset(2, 0));
    await rig.advance(3);
    expect(rig.morph.history.length, phases);
    expect(rig.morph.phase, MorphPhase.idle);

    // The same area starts a dwell again after the pointer moves.
    await rig.moveTo(rig.frontSpot);
    await rig.advanceUntil(MorphPhase.capturing, limit: 0.5);
    await rig.capture();
  });

  _morphTest('when linked, the card follows the pointer and a click drops it', (
    rig,
  ) async {
    await rig.moveTo(rig.frontSpot);
    await rig.advanceUntil(MorphPhase.capturing, limit: 0.5);
    await rig.capture();
    await rig.advanceUntil(MorphPhase.revealed);
    await rig.advanceUntil(MorphPhase.linked);
    final grab = rig.frontSpot - rig.card.topLeft;
    final floating = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is FloatingCardPainter,
    );

    // Both spots are outside the card, so only pointer capture can follow.
    for (final spot in const [Offset(700, 80), Offset(260, 720)]) {
      expect(rig.card.contains(spot), isFalse);
      await rig.moveTo(spot);
      expect(rig.morph.phase, MorphPhase.linked);
      expect(rig.tester.getTopLeft(floating), spot - grab);
    }

    await rig.click();
    expect(rig.morph.drops.length, 1);
    expect(rig.morph.phase, MorphPhase.idle);
    expect(floating, findsNothing);
    expect(
      rig.tester.getTopLeft(find.byType(RawImage)),
      const Offset(260, 720) - grab,
    );
  });

  _morphTest('Escape ends the link, and the card turns back', (rig) async {
    await rig.moveTo(rig.frontSpot);
    await rig.advanceUntil(MorphPhase.capturing, limit: 0.5);
    await rig.capture();
    await rig.advanceUntil(MorphPhase.revealed);
    await rig.advanceUntil(MorphPhase.linked);
    await rig.moveTo(const Offset(700, 80));

    await rig.tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(HoverEngine.instance.captured, isNull);
    await rig.advanceUntil(MorphPhase.idle);
    expect(rig.morph.drops, isEmpty);
  });
}
