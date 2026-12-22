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
