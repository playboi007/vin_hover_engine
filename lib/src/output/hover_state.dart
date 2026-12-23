import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The newest values of a target. Paint with it.
///
/// With several pointers, [proximity] is the highest one. The other values are
/// those of the last used pointer that is on the target.
@immutable
class HoverState {
  const HoverState({
    this.isHovered = false,
    this.isTop = false,
    this.isPressed = false,
    this.isCaptured = false,
    this.pressure = 0,
    this.stage = 0,
    this.owner,
    this.proximity = 0,
    this.distance = double.infinity,
    this.local = Offset.zero,
    this.global = Offset.zero,
    this.speed = 0,
  });

  /// No pointer is near the target.
  static const idle = HoverState();

  /// A pointer is on the target, or the target captured it.
  final bool isHovered;

  /// A pointer is on the target, and no other target is on top of it.
  final bool isTop;
  final bool isPressed;
  final bool isCaptured;

  /// How hard the pointer presses, from 0 to 1 in each [stage].
  ///
  /// Only for a trackpad with Force Touch on macOS, and for a finger or a pen
  /// on a screen that measures it. For all others it is 0, also during a click.
  final double pressure;

  /// 0 = no click, 1 = click, 2 = deep click (only macOS). A trackpad starts
  /// again with [pressure] 0 in each stage.
  final int stage;

  /// The type of the recognizer that owns the target, for example `Dwell`.
  final Type? owner;

  /// 0 = out of reach, 1 = on the target. An `Approach` sets it.
  final double proximity;

  /// To the box of the target. Infinite when no pointer is near.
  final double distance;

  /// The last position in the coordinates of the target and of the screen. It
  /// stays when the pointer leaves, so a glow can fade out there.
  final Offset local;
  final Offset global;

  /// In logical pixels for each second.
  final double speed;

  @override
  bool operator ==(Object other) =>
      other is HoverState &&
      isHovered == other.isHovered &&
      isTop == other.isTop &&
      isPressed == other.isPressed &&
      isCaptured == other.isCaptured &&
      pressure == other.pressure &&
      stage == other.stage &&
      owner == other.owner &&
      proximity == other.proximity &&
      distance == other.distance &&
      local == other.local &&
      global == other.global &&
      speed == other.speed;

  @override
  int get hashCode => Object.hash(
    isHovered,
    isTop,
    isPressed,
    isCaptured,
    pressure,
    stage,
    owner,
    proximity,
    distance,
    local,
    global,
    speed,
  );

  @override
  String toString() =>
      'HoverState(${[if (isHovered) 'hovered', if (isTop) 'top', if (isPressed) 'pressed', if (isCaptured) 'captured', if (owner != null) '$owner', 'proximity ${proximity.toStringAsFixed(2)}'].join(', ')})';
}
