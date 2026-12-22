import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

/// Engine time of the running test, in seconds. A test moves it by hand.
double time = 1000;

/// Remembers every call that a recognizer gets.
class Recorder extends HoverRecognizer {
  final events = <String>[];
  final samples = <HoverContext>[];
  final buttons = <PointerEvent>[];
  final ends = <HoverCaptureEnd>[];
  bool ticking = false;
  int ticks = 0;

  /// The events without the samples.
  List<String> get enterExit => [
    for (final e in events)
      if (e != 'sample') e,
  ];

  @override
  bool get wantsTicks => ticking;
  @override
  void onEnter(HoverContext c) => events.add('enter');
  @override
  void onExit(HoverContext c) => events.add('exit');
  @override
  void onSample(HoverContext c) {
    events.add('sample');
    samples.add(c);
  }

  @override
  void onButton(PointerEvent event, HoverContext c) => buttons.add(event);
  @override
  void onTick(HoverContext c) => ticks++;
  @override
  void onCaptureEnd(HoverCaptureEnd reason, HoverContext c) => ends.add(reason);
}

/// A mouse move at the present [time].
void hover(Offset position, {int device = 1}) => HoverEngine.instance.ingest(
  PointerHoverEvent(
    position: position,
    device: device,
    kind: PointerDeviceKind.mouse,
    timeStamp: Duration(microseconds: (time * 1000000).round()),
  ),
);

/// A widget test with a fake engine clock. The engine is one object for the
/// full app, so the test leaves nothing behind in it.
void engineTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    final engine = HoverEngine.instance;
    final clock = engine.clock;
    final radius = engine.dwellRadius;
    final device = engine.exclusiveDevice;
    final binding = engine.bindingTapActive;
    time = 1000;
    engine
      ..clock = (() => time)
      ..dwellRadius = 6
      ..exclusiveDevice = null
      ..bindingTapActive = tester.binding is HoverBindingMixin
      ..ingest(const PointerHoverEvent(position: Offset(10000, 10000)))
      ..ingest(const PointerRemovedEvent());
    time += 1; // The ticker of these two events stops at the first frame.
    try {
      await body(tester);
    } finally {
      engine.exclusiveDevice = null;
      while (engine.captured != null) {
        engine.release(engine.captured!);
      }
      for (final device in [0, 1, 2]) {
        engine.ingest(PointerRemovedEvent(device: device));
      }
      time += 2;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      engine
        ..clock = clock
        ..dwellRadius = radius
        ..exclusiveDevice = device
        ..bindingTapActive = binding;
    }
  });
}
