import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

import '../spatial/space_map.dart';
import 'pointer_session.dart';

/// What a recognizer knows about the pointer, relative to its target.
class HoverContext {
  const HoverContext({
    required this.now,
    required this.global,
    required this.local,
    required this.inside,
    required this.covered,
    required this.captured,
    required this.speed,
    required this.stillSince,
    required this.abruptStop,
    this.kind,
    this.device = 0,
  });

  /// Engine time in seconds.
  final double now;
  final Offset global;

  /// The pointer in the coordinates of the target. It can be outside the box,
  /// for example in the `pressReach` or during a capture.
  final Offset local;

  /// The pointer is on the target: in its box or in its `pressReach`.
  final bool inside;

  /// The pointer is inside, but another target is on top of this one.
  final bool covered;

  /// This target captured the pointer.
  final bool captured;

  /// Filtered speed in px/s.
  final double speed;

  /// Engine time of the last movement larger than the dwell radius.
  final double stillSince;

  /// The last stop had no deceleration.
  final bool abruptStop;
  final PointerDeviceKind? kind;

  /// The device of the pointer. Each finger is its own device.
  final int device;

  double get stillFor => now - stillSince;
}

/// Why a capture ended.
enum HoverCaptureEnd {
  /// `release` was called.
  released,

  /// The system cancelled the pointer.
  canceled,

  /// The pointer left the window, and the capture did not hold it.
  pointerLeft,

  /// The target is not in the tree any more.
  targetRemoved,

  /// The target was disabled.
  targetDisabled,

  /// The app is not in front any more.
  focusLost,

  /// The user pressed the Escape key.
  escape,

  /// Another target captured the same pointer.
  replaced,
}

/// Base class for hover recognizers. A recognizer attaches to one target.
///
/// The engine calls it between frames, never during a build. An error in one of
/// these methods is reported to Flutter, and all other recognizers continue.
abstract class HoverRecognizer {
  HoverTargetEntry? entry;

  /// Return true while the recognizer needs a callback each frame.
  bool get wantsTicks => false;

  /// The first pointer comes to the target.
  void onEnter(HoverContext c) {}

  /// The last pointer leaves the target.
  ///
  /// This also comes after the target was removed. If you change a widget here,
  /// check `mounted` first.
  void onExit(HoverContext c) {}

  /// The pointer moved.
  void onSample(HoverContext c) {}

  /// A `PointerDownEvent`, `PointerUpEvent` or `PointerCancelEvent`.
  void onButton(PointerEvent event, HoverContext c) {}
  void onTick(HoverContext c) {}

  /// Each capture of the target ends with one call of this method.
  void onCaptureEnd(HoverCaptureEnd reason, HoverContext c) {}
}

/// One registered target. The render object keeps it up to date.
class HoverTargetEntry extends SpatialTarget {
  HoverTargetEntry(super.box, {required this.debugName});

  String debugName;
  bool enabled = true;
  List<HoverRecognizer> recognizers = const [];

  /// How far outside its box the target still gets the pointer, also for a
  /// press.
  double get pressReach => reach;

  /// The pointers on this target, the last used one at the end.
  @internal
  final List<PointerSession> sessions = [];

  /// The recognizers that got `onEnter` and no `onExit` yet.
  @internal
  List<HoverRecognizer> entered = const [];

  /// A pointer is on the target.
  bool get inside => sessions.isNotEmpty;

  /// A pointer is on the target, but another target is on top.
  bool get covered =>
      sessions.isNotEmpty && !identical(sessions.last.stack.first, this);
}
