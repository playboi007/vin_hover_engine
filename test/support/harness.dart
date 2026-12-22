// Test recognizers remember what happened.
// ignore_for_file: must_be_immutable

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/engine/hover_target_entry.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

export 'package:vin_hover_engine/src/engine/hover_target_entry.dart';

extension RestTime on HoverContext {
  /// How long the pointer rests on the target.
  double get stillFor => now - restSince;
}

/// Engine time of the running test, in seconds. A test moves it by hand.
double time = 1000;

/// Remembers every call that a recognizer gets, for all pointers together. It
/// is passive, so it is active while a pointer is on the target.
class Recorder extends HoverRecognizer {
  Recorder({this.reach = 0});

  @override
  final double reach;
  @override
  bool get passive => true;

  /// `enter` with the first pointer, `exit` with the last one, and `sample` for
  /// each new position.
  final events = <String>[];
  final samples = <HoverContext>[];
  final buttons = <PointerEvent>[];
  final ends = <HoverEnd>[];
  final _active = <_RecorderState>[];

  /// The events without the samples.
  List<String> get enterExit => [
    for (final e in events)
      if (e != 'sample') e,
  ];

  /// The engine's object for the target with this recorder. It stays the same
  /// when the target leaves the tree.
  HoverTargetEntry? get entry {
    void visit(RenderObject object) {
      if (object is RenderHoverTarget &&
          object.entry.recognizers.contains(this)) {
        _entry = object.entry;
      }
      object.visitChildren(visit);
    }

    if (WidgetsBinding.instance.rootElement?.renderObject case final root?) {
      visit(root);
    }
    return _entry;
  }

  HoverTargetEntry? _entry;

  /// A pointer is on the target, and nothing is on top of it.
  bool get isTop => entry!.contacts.any((c) => c.isTop);

  @override
  HoverRecognizerState createState() => _RecorderState();

  // A test can override these.
  void onEnter(HoverContext c) => events.add('enter');
  void onExit(HoverContext c) => events.add('exit');
  void onSample(HoverContext c) {
    events.add('sample');
    samples.add(c);
  }

  void onButton(PointerEvent event, HoverContext c) => buttons.add(event);
  void onCaptureEnd(HoverEnd reason, HoverContext c) => ends.add(reason);
}

class _RecorderState extends HoverRecognizerState<Recorder> {
  Offset? _position;

  @override
  void onStart(HoverContext c) {
    recognizer._active.add(this);
    if (recognizer._active.length == 1) recognizer.onEnter(c);
  }

  @override
  void onUpdate(HoverContext c) {
    if (c.global == _position) return;
    _position = c.global;
    recognizer.onSample(c);
  }

  @override
  void onEnd(HoverEnd reason, HoverContext c) {
    recognizer._active.remove(this);
    if (recognizer._active.isEmpty) recognizer.onExit(c);
  }

  @override
  void onButton(PointerEvent event, HoverContext c) =>
      recognizer.onButton(event, c);

  @override
  void onCaptureEnd(HoverEnd reason, HoverContext c) =>
      recognizer.onCaptureEnd(reason, c);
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
      ..bindingTapActive = tester.binding is HoverBindingMixin;
    try {
      await body(tester);
    } finally {
      engine.exclusiveDevice = null;
      while (engine.captured != null) {
        engine.release(engine.captured!);
      }
      for (final device in [0, 1, 2]) {
        engine.ingest(
          PointerRemovedEvent(device: device, kind: PointerDeviceKind.mouse),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      engine
        ..clock = clock
        ..dwellRadius = radius
        ..exclusiveDevice = device
        ..bindingTapActive = binding;
    }
  });
}
