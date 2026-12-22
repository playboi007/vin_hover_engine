// Test recognizers remember what happened.
// ignore_for_file: must_be_immutable

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/binding.dart';
import '../support/harness.dart';

class PhaseRecorder extends Recorder {
  final phases = <SchedulerPhase>[];
  @override
  void onEnter(HoverContext c) {
    phases.add(SchedulerBinding.instance.schedulerPhase);
    super.onEnter(c);
  }
}

void main() {
  final binding = HoverTestBinding();

  Widget page(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(alignment: Alignment.topLeft, child: child),
  );

  engineTest('an event during a build waits for the end of the frame', (
    tester,
  ) async {
    final r = PhaseRecorder();
    Widget build({required bool send}) => page(
      Column(
        children: [
          HoverTarget(
            recognizers: [r],
            child: const SizedBox(width: 40, height: 40),
          ),
          Builder(
            builder: (_) {
              if (send) {
                HoverEngine.instance.ingest(
                  const PointerHoverEvent(device: 1, position: Offset(20, 20)),
                );
              }
              return const SizedBox();
            },
          ),
        ],
      ),
    );
    await tester.pumpWidget(build(send: false));
    await tester.pumpWidget(build(send: true));
    expect(r.phases, [SchedulerPhase.postFrameCallbacks]);
  });

  engineTest('each event arrives once, and before the widgets', (tester) async {
    final log = <String>[];
    final r = _Logger(log);
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: [r],
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerHover: (_) => log.add('widget hover'),
            onPointerDown: (_) => log.add('widget down'),
            onPointerMove: (_) => log.add('widget move'),
            onPointerUp: (_) => log.add('widget up'),
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 300));
    await mouse.moveTo(const Offset(20, 20));
    await mouse.down(const Offset(20, 20));
    await mouse.moveTo(const Offset(30, 20));
    await mouse.up();
    expect(log, [
      'sample',
      'widget hover',
      'down',
      'widget down',
      'sample',
      'widget move',
      'up',
      'widget up',
    ]);
  });

  engineTest('resampled touches stay together with Flutter', (tester) async {
    final log = <String>[];
    await tester.pumpWidget(
      page(
        HoverTarget(
          recognizers: [_Logger(log)],
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => log.add('widget down'),
            onPointerUp: (_) => log.add('widget up'),
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    binding
      ..resamplingEnabled = true
      ..samplingOffset = const Duration(milliseconds: -5);
    addTearDown(() => binding.resamplingEnabled = false);
    final start = Duration(
      milliseconds: binding.clock.now().millisecondsSinceEpoch,
    );
    ui.PointerData data(ui.PointerChange change, int ms) => ui.PointerData(
      viewId: tester.view.viewId,
      change: change,
      physicalX: 20 + ms / 10,
      physicalY: 20,
      timeStamp: start + Duration(milliseconds: ms),
    );
    binding.platformDispatcher.onPointerDataPacket!(
      ui.PointerDataPacket(
        data: [
          data(ui.PointerChange.add, 0),
          data(ui.PointerChange.down, 0),
          data(ui.PointerChange.move, 10),
          data(ui.PointerChange.up, 40),
          data(ui.PointerChange.remove, 40),
        ],
      ),
    );
    for (var i = 0; i < 10; i++) {
      expect(
        log.contains('down'),
        log.contains('widget down'),
        reason: 'the engine is not ahead of Flutter',
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(log.where((e) => e != 'sample'), [
      'down',
      'widget down',
      'up',
      'widget up',
    ]);
  });
}

class _Logger extends Recorder {
  _Logger(this.log);
  final List<String> log;
  @override
  void onSample(HoverContext c) => log.add('sample');
  @override
  void onButton(PointerEvent event, HoverContext c) =>
      log.add(event is PointerDownEvent ? 'down' : 'up');
}
