import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../input/motion.dart';
import 'hover_recognizer.dart';

/// Everything the engine knows about one pointer.
class PointerSession {
  PointerSession(this.device);

  int device;
  int viewId = 0;
  PointerDeviceKind? kind;

  /// The last known place. Null before the first event.
  Offset? position;

  /// The pointer left the window or the screen. The engine forgets the session,
  /// but not while a capture waits for the pointer.
  bool away = false;

  /// The pointer id while a button or a finger is down.
  int? down;

  /// The targets at the pointer, the top one first.
  List<HoverTargetEntry> stack = const [];
  PointerCapture? capture;

  // One history for each pointer, so a finger does not change the speed of the
  // mouse.
  MotionTracker motion = MotionTracker();
  double speed = 0;
  Offset anchor = Offset.zero;
  double stillSince = 0;
  bool abruptStop = false;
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
