// Test recognizers remember what happened.
// ignore_for_file: must_be_immutable

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/binding.dart';
import '../support/harness.dart';

final engine = HoverEngine.instance;
const inside = Offset(120, 120);
const outside = Offset(300, 300);

Widget scene(
  Recorder r, {
  bool enabled = true,
  bool show = true,
  Recorder? other,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Stack(
        children: [
          if (other != null)
            Positioned(
              left: 400,
              top: 100,
              child: HoverTarget(
                recognizers: [other],
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
          if (show)
            Positioned(
              left: 100,
              top: 100,
              child: HoverEnabled(
                enabled: enabled,
                child: HoverTarget(
                  recognizers: [r],
                  child: const SizedBox(width: 100, height: 100),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class PhaseRecorder extends Recorder {
  final phases = <SchedulerPhase>[];
  @override
  void onEnter(HoverContext c) {
    phases.add(SchedulerBinding.instance.schedulerPhase);
    super.onEnter(c);
  }

  @override
  void onExit(HoverContext c) {
    phases.add(SchedulerBinding.instance.schedulerPhase);
    super.onExit(c);
  }

  @override
  void onCaptureEnd(HoverEnd reason, HoverContext c) {
    phases.add(SchedulerBinding.instance.schedulerPhase);
    super.onCaptureEnd(reason, c);
  }
}

class OtherPhaseRecorder extends PhaseRecorder {}

/// Releases its capture when its widget goes away.
class ReleaseOnDispose extends StatefulWidget {
  const ReleaseOnDispose(this.recorder, {super.key});
  final Recorder recorder;
  @override
  State<ReleaseOnDispose> createState() => _ReleaseOnDisposeState();
}

class _ReleaseOnDisposeState extends State<ReleaseOnDispose> {
  @override
  void dispose() {
    engine.release(widget.recorder.entry!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

class ActionRecorder extends Recorder {
  ActionRecorder(this.callback, this.action);
  final String callback;
  final void Function(ActionRecorder) action;
  bool fired = false;
  void run(String name) {
    if (!fired && callback == name) {
      fired = true;
      action(this);
    }
  }

  @override
  void onEnter(HoverContext c) {
    super.onEnter(c);
    run('enter');
  }

  @override
  void onExit(HoverContext c) {
    super.onExit(c);
    run('exit');
  }

  @override
  void onSample(HoverContext c) {
    super.onSample(c);
    run('sample');
  }

  @override
  void onButton(PointerEvent e, HoverContext c) {
    super.onButton(e, c);
    run('button');
  }

  @override
  void onCaptureEnd(HoverEnd reason, HoverContext c) {
    super.onCaptureEnd(reason, c);
    run('end');
  }
}

class LoopRecorder extends Recorder {
  bool looping = true;
  @override
  void onCaptureEnd(HoverEnd reason, HoverContext c) {
    super.onCaptureEnd(reason, c);
    if (looping) {
      engine.capture(entry!);
      engine.release(entry!);
    }
  }
}

void main() {
  HoverTestBinding();

  // The other two values are ends of a recognizer.
  for (final reason in HoverEnd.values.toSet().difference({
    HoverEnd.exited,
    HoverEnd.finished,
  })) {
    engineTest('capture ends with ${reason.name}', (tester) async {
      final r = Recorder();
      final other = Recorder();
      await tester.pumpWidget(scene(r, other: other));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: inside);
      await mouse.moveTo(inside);
      engine.capture(r.entry!, hold: reason != HoverEnd.pointerLeft);
      await mouse.moveTo(outside);
      switch (reason) {
        case HoverEnd.released:
          engine.release(r.entry!);
        case HoverEnd.canceled:
          await mouse.down(outside);
          await mouse.cancel();
        case HoverEnd.pointerLeft:
          await mouse.removePointer();
        case HoverEnd.targetRemoved:
          await tester.pumpWidget(scene(r, show: false, other: other));
        case HoverEnd.targetDisabled:
          await tester.pumpWidget(scene(r, enabled: false, other: other));
        case HoverEnd.focusLost:
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        case HoverEnd.escape:
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case HoverEnd.replaced:
          engine.capture(other.entry!);
          engine.release(other.entry!);
        case HoverEnd.exited || HoverEnd.finished:
          break;
      }
      await tester.pump();
      expect(r.ends, [reason]);
      expect(engine.captured, isNull);
      expect(r.enterExit, ['enter', 'exit']);
    });
  }

  engineTest('held capture survives a mouse leaving and returning', (
    tester,
  ) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final first = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await first.addPointer(location: inside);
    await first.moveTo(inside);
    engine.capture(r.entry!);
    await first.removePointer();
    final second = TestGesture(
      dispatcher: (event) async => tester.binding.handlePointerEvent(event),
      kind: PointerDeviceKind.mouse,
      device: 2,
    );
    await second.addPointer(location: outside);
    await second.moveTo(outside);
    expect(engine.captured, same(r.entry));
    expect(r.enterExit, ['enter']);
    expect(r.ends, isEmpty);
    expect(r.samples.last.device, 2);
    engine.release(r.entry!);
  });

  engineTest('unheld capture ends on a hover outside the window', (
    tester,
  ) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    await mouse.moveTo(inside);
    engine.capture(r.entry!, hold: false);
    await mouse.moveTo(const Offset(900, 700));
    expect(r.ends, [HoverEnd.pointerLeft]);
    expect(engine.captured, isNull);
    expect(r.enterExit, ['enter', 'exit']);
  });

  engineTest('escape ends capture before it closes a dialog', (tester) async {
    final r = Recorder();
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: HoverTarget(
          recognizers: [r],
          child: const SizedBox(width: 100, height: 100),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final point = tester.getCenter(find.byType(HoverTarget));
    await mouse.addPointer(location: point);
    await mouse.moveTo(point);
    engine.capture(r.entry!);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Dialog), findsOneWidget);
    expect(r.ends, [HoverEnd.escape]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Dialog), findsNothing);
  });

  engineTest('capture stops a finger from scrolling a list', (tester) async {
    final r = Recorder();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: controller,
            children: [
              HoverTarget(recognizers: [r], child: const SizedBox(height: 200)),
              const SizedBox(height: 2000),
            ],
          ),
        ),
      ),
    );
    final finger = await tester.startGesture(
      const Offset(100, 100),
      pointer: 1,
    );
    engine.capture(r.entry!);
    await tester.pump();
    await finger.moveTo(const Offset(100, 30));
    await tester.pump();
    await finger.up();
    await tester.pump();
    expect(controller.offset, 0);
    expect(r.samples.last.global, const Offset(100, 30));
    expect(r.buttons.whereType<PointerUpEvent>(), hasLength(1));
  });

  engineTest('capture waits for the next touch', (tester) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    engine.capture(r.entry!);
    final finger = await tester.startGesture(outside, pointer: 1);
    await finger.moveTo(const Offset(350, 350));
    expect(r.samples.last.global, const Offset(350, 350));
    expect(r.samples.last.isCaptured, isTrue);
    await finger.up();
    expect(r.buttons.whereType<PointerUpEvent>(), hasLength(1));
    engine.release(r.entry!);
  });

  engineTest('mouse and finger share one enter and one exit', (tester) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    await mouse.moveTo(inside);
    final finger = await tester.startGesture(inside, pointer: 2);
    await mouse.moveTo(outside);
    expect(r.enterExit, ['enter']);
    await finger.up();
    expect(r.enterExit, ['enter', 'exit']);
  });

  engineTest('two fingers share one enter and one exit', (tester) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final a = await tester.startGesture(inside, pointer: 1);
    final b = TestGesture(
      dispatcher: (event) async => tester.binding.handlePointerEvent(event),
      pointer: 2,
      device: 2,
    );
    await b.down(inside);
    await a.up();
    expect(r.enterExit, ['enter']);
    await b.up();
    expect(r.enterExit, ['enter', 'exit']);
  });

  engineTest('two fingers can capture two targets', (tester) async {
    final a = Recorder();
    final b = Recorder();
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned(
              left: 100,
              top: 100,
              child: HoverTarget(
                recognizers: [a],
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
            Positioned(
              left: 400,
              top: 100,
              child: HoverTarget(
                recognizers: [b],
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
          ],
        ),
      ),
    );
    final first = await tester.startGesture(inside, pointer: 1);
    engine.capture(a.entry!);
    final second = TestGesture(
      dispatcher: (event) async => tester.binding.handlePointerEvent(event),
      pointer: 2,
      device: 2,
    );
    await second.down(const Offset(420, 120));
    engine.capture(b.entry!);
    await first.moveTo(const Offset(300, 300));
    await second.moveTo(const Offset(500, 300));
    expect(a.samples.last.global, const Offset(300, 300));
    expect(b.samples.last.global, const Offset(500, 300));
    expect(a.samples.last.isCaptured, isTrue);
    expect(b.samples.last.isCaptured, isTrue);
    engine.release(a.entry!);
    engine.release(b.entry!);
    await first.up();
    await second.up();
  });

  engineTest('a recognizer of another type gets enter after the build', (
    tester,
  ) async {
    final old = PhaseRecorder();
    final next = OtherPhaseRecorder();
    await tester.pumpWidget(scene(old));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    await mouse.moveTo(inside);
    await tester.pumpWidget(scene(next));
    expect(old.enterExit, ['enter', 'exit']);
    expect(next.enterExit, ['enter']);
    expect([
      ...old.phases,
      ...next.phases,
    ], isNot(contains(SchedulerPhase.persistentCallbacks)));
  });

  engineTest('capture survives a target moving to another parent', (
    tester,
  ) async {
    final key = GlobalKey();
    final r = Recorder();
    Widget build(bool right) {
      final target = HoverTarget(
        key: key,
        recognizers: [r],
        child: const SizedBox(width: 100, height: 100),
      );
      return MaterialApp(
        home: Stack(
          children: [
            Positioned(
              left: 100,
              top: 100,
              child: right ? const SizedBox() : target,
            ),
            Positioned(
              left: 400,
              top: 100,
              child: right ? target : const SizedBox(),
            ),
          ],
        ),
      );
    }

    await tester.pumpWidget(build(false));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    await mouse.moveTo(inside);
    engine.capture(r.entry!);
    await tester.pumpWidget(build(true));
    await mouse.moveTo(outside);
    expect(engine.captured, same(r.entry));
    expect(r.ends, isEmpty);
    expect(r.enterExit, ['enter']);
    engine.release(r.entry!);
  });

  for (final callback in ['enter', 'exit', 'sample', 'button', 'end']) {
    for (final action in ['capture', 'release', 'remove', 'disable']) {
      engineTest('$action inside $callback is safe', (tester) async {
        final r = ActionRecorder(callback, (r) {
          final entry = r.entry!;
          switch (action) {
            case 'capture':
              engine.capture(entry);
            case 'release':
              engine
                ..capture(entry)
                ..release(entry);
            case 'remove':
              engine.unregister(entry);
            case 'disable':
              entry.enabled = false;
          }
        });
        await tester.pumpWidget(scene(r));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: inside);
        await mouse.moveTo(inside);
        if (callback == 'exit') await mouse.moveTo(outside);
        if (callback == 'button') {
          await mouse.down(inside);
          await mouse.up();
        }
        if (callback == 'end') {
          engine.capture(r.entry!);
          engine.release(r.entry!);
        }
        await tester.pump();
        expect(r.fired, isTrue);
        expect(
          r.enterExit.where((e) => e == 'exit').length,
          lessThanOrEqualTo(r.enterExit.where((e) => e == 'enter').length),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  engineTest('repeated capture end reports an error', (tester) async {
    final r = LoopRecorder();
    await tester.pumpWidget(scene(r));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    await mouse.moveTo(inside);
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      engine.capture(r.entry!);
      engine.release(r.entry!);
    } finally {
      r.looping = false;
      FlutterError.onError = previous;
    }
    expect(errors, hasLength(1));
    expect(errors.single.exception.toString(), contains('without an end'));
    expect(r.ends.length, greaterThan(1));
  });

  engineTest('navigation cancels a captured finger once', (tester) async {
    final r = Recorder();
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return sceneBody(r);
          },
        ),
      ),
    );
    final finger = await tester.startGesture(inside, pointer: 1);
    engine.capture(r.entry!);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('next')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(r.ends, [HoverEnd.canceled]);
    expect(engine.captured, isNull);
    await finger.up();
    expect(r.ends, [HoverEnd.canceled]);
  });
  engineTest('capture blocks other widgets but leaves wheel scrolling', (
    tester,
  ) async {
    final owner = Recorder();
    final other = Recorder();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var enters = 0;
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                child: HoverTarget(
                  recognizers: [owner],
                  child: const SizedBox(width: 100, height: 100),
                ),
              ),
              Positioned(
                left: 200,
                top: 0,
                width: 200,
                height: 300,
                child: MouseRegion(
                  onEnter: (_) => enters++,
                  child: GestureDetector(
                    onTap: () => taps++,
                    child: HoverTarget(
                      recognizers: [other],
                      child: ListView(
                        controller: controller,
                        children: const [SizedBox(height: 1000)],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(250, 50));
    await mouse.moveTo(const Offset(250, 50));
    await tester.pump();
    expect(other.enterExit, ['enter']);
    await mouse.moveTo(const Offset(50, 50));
    engine.capture(owner.entry!);
    final before = other.events.length;
    final beforeEnters = enters;
    await mouse.moveTo(const Offset(250, 50));
    await tester.pump();
    await mouse.down(const Offset(250, 50));
    await mouse.up();
    await tester.pump();
    expect(other.events.length, before);
    expect(other.enterExit, ['enter', 'exit']);
    expect(enters, beforeEnters);
    expect(taps, 0);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(250, 50),
        scrollDelta: Offset(0, 100),
        kind: PointerDeviceKind.mouse,
        device: 1,
      ),
    );
    await tester.pump();
    expect(controller.offset, greaterThan(0));
    engine.release(owner.entry!);
    await mouse.moveTo(const Offset(260, 50));
    await tester.pump();
    await mouse.down(const Offset(260, 50));
    await mouse.up();
    await tester.pump();
    expect(other.enterExit, ['enter', 'exit', 'enter']);
    expect(enters, greaterThan(beforeEnters));
    expect(taps, 1);
  });

  engineTest('a capture gives the pointer to its owner only', (tester) async {
    final target = Recorder();
    var hovers = 0;
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HoverTarget(
              recognizers: [target],
              child: const SizedBox(width: 100, height: 100),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onHover: (_) => hovers++,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
          ],
        ),
      ),
    );
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 20));
    expect(target.enterExit, ['enter']);
    HoverEngine.instance.capture(
      target.entry!,
      cursor: SystemMouseCursors.grabbing,
    );
    await mouse.moveTo(const Offset(150, 20));
    expect(cursor(), SystemMouseCursors.grabbing);
    await mouse.down(const Offset(150, 20));
    await mouse.up();
    expect((hovers, taps), (0, 0));
    expect(target.buttons, hasLength(2));
    expect(target.samples.last.local, const Offset(150, 20));

    HoverEngine.instance.release(target.entry!);
    await mouse.moveTo(const Offset(151, 20));
    expect(target.enterExit, ['enter', 'exit']);
    expect(target.ends, [HoverEnd.released]);
    expect(cursor(), SystemMouseCursors.click);
    expect(hovers, 1);
    await mouse.removePointer();
  });

  engineTest('a link shows its cursor everywhere', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: HoverTarget(
            recognizers: [Link(time: Duration.zero)],
            child: SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 20));
    await mouse.moveTo(const Offset(300, 300));
    expect(cursor(), SystemMouseCursors.grabbing);
    await mouse.down(const Offset(300, 300));
    await mouse.up();
    await mouse.moveTo(const Offset(301, 300));
    expect(cursor(), SystemMouseCursors.basic);
    await mouse.removePointer();
  });

  engineTest('unheld capture stays while the pointer is in the window', (
    tester,
  ) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    engine.capture(r.entry!, hold: false);
    await mouse.moveTo(outside);
    expect(r.ends, isEmpty);
    expect(engine.captured, same(r.entry));
  });

  engineTest('capture takes the pointer that is on the target', (tester) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: inside);
    final finger = await tester.startGesture(outside, pointer: 9);
    engine.capture(r.entry!);
    final before = r.samples.length;
    await finger.moveTo(outside + const Offset(30, 0));
    expect(r.samples, hasLength(before));
    await mouse.moveTo(outside);
    expect(r.samples.last.device, 1);
    await finger.up();
  });

  engineTest('Flutter cancels a pointer by its id only', (tester) async {
    final r = Recorder();
    await tester.pumpWidget(scene(r));
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      pointer: 42,
    );
    await mouse.addPointer(location: inside);
    engine.capture(r.entry!);
    await mouse.down(inside);
    // This event has the device 0 and the position (0, 0).
    tester.binding.cancelPointer(42);
    await tester.pump();
    expect(r.ends, [HoverEnd.canceled]);
    expect(r.buttons.last, isA<PointerCancelEvent>());
  });

  engineTest('a release in dispose calls nobody during the build', (
    tester,
  ) async {
    final r = PhaseRecorder();
    Widget build({required bool withChild}) => MaterialApp(
      home: Column(
        children: [
          HoverTarget(
            recognizers: [r],
            child: const SizedBox(width: 100, height: 100),
          ),
          if (withChild) ReleaseOnDispose(r),
        ],
      ),
    );
    await tester.pumpWidget(build(withChild: true));
    hover(const Offset(400, 50));
    engine.capture(r.entry!);
    r.phases.clear();
    await tester.pumpWidget(build(withChild: false));
    expect(r.ends, [HoverEnd.released]);
    expect(r.phases, isNot(contains(SchedulerPhase.persistentCallbacks)));
  });
}

Widget sceneBody(Recorder r) => Stack(
  children: [
    Positioned(
      left: 100,
      top: 100,
      child: HoverTarget(
        recognizers: [r],
        child: const SizedBox(width: 100, height: 100),
      ),
    ),
  ],
);
