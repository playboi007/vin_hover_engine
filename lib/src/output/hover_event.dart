import 'package:flutter/gestures.dart';
import 'package:flutter/painting.dart';

import '../recognizers/hover_context.dart';
import '../recognizers/hover_recognizer.dart';

/// Something happened on a target. Your own recognizers can send their own
/// events: extend this class.
abstract class HoverEvent {
  HoverEvent(HoverContext c)
    : time = c.now,
      global = c.global,
      local = c.local,
      device = c.device,
      kind = c.kind;

  /// Engine time in seconds.
  final double time;

  /// The pointer on the screen and in the coordinates of the target.
  final Offset global;
  final Offset local;
  final int device;
  final PointerDeviceKind kind;

  @override
  String toString() => '$runtimeType($local)';
}

/// The first pointer is on the target.
class HoverEntered extends HoverEvent {
  HoverEntered(super.c);
}

/// The last pointer left the target. This comes also when the target is removed
/// or disabled, or when something covers it.
class HoverExited extends HoverEvent {
  HoverExited(super.c);
}

/// The pointer came into the reach of an `Approach`.
class ApproachStarted extends HoverEvent {
  ApproachStarted(super.c);
}

/// The pointer left the reach of an `Approach`.
class ApproachEnded extends HoverEvent {
  ApproachEnded(super.c);
}

/// The pointer rested long enough for a `Dwell`.
class DwellStarted extends HoverEvent {
  DwellStarted(super.c);
}

class DwellEnded extends HoverEvent {
  DwellEnded(super.c, this.reason);

  /// [HoverEnd.replaced] when a `Link` or another recognizer continues.
  final HoverEnd reason;
}

/// The pointer flew to the target and stopped there. See `FlickTo`.
class FlickedTo extends Flicked {
  FlickedTo(super.c);
}

/// The pointer flew through the target. See `FlickAcross`.
class FlickedAcross extends Flicked {
  FlickedAcross(super.c);
}

/// The two kinds of flicks.
abstract class Flicked extends HoverEvent {
  Flicked(super.c) : velocity = c.velocity;

  /// On the screen, in logical pixels for each second.
  final Offset velocity;

  /// The main direction of the flick on the screen.
  AxisDirection get direction => velocity.dx.abs() > velocity.dy.abs()
      ? (velocity.dx < 0 ? AxisDirection.left : AxisDirection.right)
      : (velocity.dy < 0 ? AxisDirection.up : AxisDirection.down);
}

/// The target is tied to the pointer.
class LinkStarted extends HoverEvent {
  LinkStarted(super.c);
}

class LinkEnded extends HoverEvent {
  LinkEnded(super.c, this.reason);
  final HoverEnd reason;

  /// The user dropped the target with a click. Otherwise the link was stopped,
  /// for example with the Escape key.
  bool get isDrop => reason == HoverEnd.finished;
}

/// A capture of the target ended.
class CaptureEnded extends HoverEvent {
  CaptureEnded(super.c, this.reason);
  final HoverEnd reason;
}
