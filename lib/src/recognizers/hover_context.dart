import 'package:flutter/gestures.dart';
import 'package:flutter/painting.dart';

/// What the engine knows about one pointer, seen from one target.
class HoverContext {
  const HoverContext({
    required this.now,
    required this.global,
    required this.local,
    required this.size,
    required this.distance,
    required this.regionReach,
    required this.inside,
    required this.isTop,
    required this.isCaptured,
    required this.isPressed,
    required this.isFree,
    required this.pressure,
    required this.stage,
    required this.speed,
    required this.velocity,
    required this.restSince,
    required this.ownedSince,
    required this.abruptStop,
    required this.kind,
    required this.device,
  });

  /// Engine time in seconds. It only goes up, and starts at any value.
  ///
  /// To wait for a time, use `HoverRecognizerState.vote`. While the app is busy,
  /// movements wait, so a pointer can look as if it rests. Only a vote is safe
  /// from that.
  final double now;
  final Offset global;

  /// The pointer in the coordinates of the target. It can be outside the box.
  final Offset local;

  /// The size of the target.
  final Size size;

  /// Zero in the box of the target, otherwise the distance to it.
  final double distance;

  /// The largest distance that is possible in the `HoverRegion` of the target,
  /// or zero without a region.
  final double regionReach;

  /// The pointer is on the target: in its box or in its `pressReach`.
  final bool inside;

  /// The pointer is on the target, and no other target is on top of it.
  final bool isTop;

  /// The target captured the pointer.
  final bool isCaptured;

  /// A button or a finger went down on the target and is still down.
  final bool isPressed;

  /// No button is down, also not one that went down on another target. A finger
  /// is always free.
  final bool isFree;

  /// How hard the pointer presses. See `HoverState.pressure`.
  final double pressure;
  final int stage;

  /// Speed in logical pixels for each second, without jitter.
  final double speed;

  /// Speed and direction on the screen at the last movement. It stays while the
  /// pointer rests. See [abruptStop].
  final Offset velocity;

  /// The time when the pointer started to rest on this target. A drift that is
  /// smaller than `HoverEngine.dwellRadius` is still a rest.
  final double restSince;

  /// The time when the present owner of the target started, or zero.
  final double ownedSince;

  /// The pointer came to this target and was still fast at its last movement.
  final bool abruptStop;
  final PointerDeviceKind kind;

  /// The device of the pointer. Each finger is its own device.
  final int device;
}
