import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../arena/target_contact.dart';
import '../input/motion.dart';
import 'hover_target_entry.dart';
import 'target_finder.dart';

typedef SessionKey = ({bool isTouch, int id});

/// Everything the engine knows about one pointer.
class PointerSession {
  PointerSession(this.key);

  PointerSession.of(PointerEvent event) : this(keyOf(event));

  /// A finger is known by its pointer, because all fingers can have the same
  /// device. A mouse has a new pointer for each press.
  static SessionKey keyOf(PointerEvent event) =>
      event.kind == PointerDeviceKind.touch
      ? (isTouch: true, id: event.pointer)
      : (isTouch: false, id: event.device);

  SessionKey key;
  int device = 0;
  int viewId = 0;
  PointerDeviceKind kind = PointerDeviceKind.unknown;

  /// The last known place. Null before the first event.
  Offset? position;

  /// The pointer left the window or the screen. The engine forgets the session,
  /// but not while a capture waits for the pointer.
  bool isAway = false;

  /// The system or Flutter cancelled the pointer.
  bool isCanceled = false;

  /// The pointer id while a button or a finger is down.
  int? down;

  /// What the last hit test found.
  List<TargetPlace> places = const [];

  /// The targets on or near the pointer: first the ones that it is on, the top
  /// one first.
  Map<HoverTargetEntry, TargetContact> contacts = const {};
  PointerCapture? capture;

  // One history for each pointer, so a finger does not change the speed of the
  // mouse.
  MotionTracker motion = MotionTracker();
  double speed = 0;

  /// At the last movement that was no small drift.
  Offset velocity = Offset.zero;
  bool abruptStop = false;

  /// See `HoverState`.
  double pressure = 0;
  int stage = 0;

  /// Flutter has no real pressure for these.
  bool get isMouse =>
      kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.trackpad;
  bool get isPressing => stage > 0 || pressure > 0;

  /// Takes the pressure of a finger or a pen from its event.
  void readPressure(PointerEvent event) {
    final range = event.pressureMax - event.pressureMin;
    final hasSensor = event.down && range > 0;
    stage = hasSensor ? 1 : 0;
    pressure = hasSensor
        ? ((event.pressure - event.pressureMin) / range).clamp(0.0, 1.0)
        : 0;
  }

  /// Engine time of the last movement.
  double movedAt = 0;

  /// Where and since when the pointer rests. A small drift is still a rest.
  Offset anchor = Offset.zero;
  double restSince = 0;

  /// Counts the rests. A new number means that the pointer moved.
  int rests = 0;
}

/// One target owns one pointer.
///
/// Flutter finds only this object at the pointer. So no widget gets it, and the
/// cursor stays the same everywhere.
class PointerCapture extends MouseTrackerAnnotation implements HitTestTarget {
  PointerCapture(this.owner, {required this.hold, required super.cursor});
  final HoverTargetEntry owner;

  /// Wait when the pointer leaves the window.
  bool hold;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {}
}
