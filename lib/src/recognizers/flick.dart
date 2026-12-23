import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../output/hover_event.dart';
import 'hover_context.dart';
import 'hover_recognizer.dart';

/// The pointer flies to the target and stops there suddenly, as if somebody
/// throws it. On a trackpad, this is a finger that goes up while it still moves.
///
/// It owns the target until the pointer leaves. So a `Dwell` of the same target
/// does not start after it. For a second step, use `Dwell.after(FlickTo, time)`
/// or `Link(after: FlickTo)`.
class FlickTo extends HoverRecognizer {
  const FlickTo({this.speed = 1000});

  /// The pointer must be at least this fast directly before the stop, in
  /// logical pixels for each second. A value below 300 is the same as 300.
  final double speed;

  /// A pointer with no event for this time stands still, in seconds.
  static const stopTime = 0.06;

  @override
  int get rank => 2;
  @override
  HoverRecognizerState createState() => _FlickToState();
}

class _FlickToState extends HoverRecognizerState<FlickTo> {
  @override
  HoverVote vote(HoverContext c) {
    if (!c.abruptStop || !c.isFree || c.velocity.distance < recognizer.speed) {
      return HoverVote.none;
    }
    final at = c.restSince + FlickTo.stopTime;
    // A dwell with no time must wait for it.
    return HoverVote(at, hold: at);
  }

  @override
  void onStart(HoverContext c) => emit(FlickedTo(c));
}

/// The pointer flies through the target and out on another side.
///
/// It is passive: it never owns the target, and all targets on the way get it.
/// Very fast movements count too, also when no event is on the target.
class FlickAcross extends HoverRecognizer {
  const FlickAcross({this.speed = 1000});

  /// The pointer must be at least this fast on the full way, in logical pixels
  /// for each second.
  final double speed;

  @override
  bool get passive => true;

  /// It needs the last event before the target. At 60 events for each second,
  /// this is enough for a pointer with 9,600 pixels for each second.
  @override
  double get reach => 160;
  @override
  HoverRecognizerState createState() => _FlickAcrossState();
}

class _FlickAcrossState extends HoverRecognizerState<FlickAcross> {
  /// The part of the width or the height that the pointer must cross. A path
  /// over a corner is not enough.
  static const _crossed = 0.75;

  /// The last event, on the screen and in the target.
  Offset? _global;
  Offset _local = Offset.zero;

  /// Where the pointer came into the target.
  Offset? _entry;

  @override
  void onUpdate(HoverContext c) => _move(c);

  @override
  void onEnd(HoverEnd reason, HoverContext c) {
    // One step can go from the target to a place far away.
    if (reason == HoverEnd.exited) _move(c);
    _global = null;
    _entry = null;
  }

  void _move(HoverContext c) {
    final from = _global == null ? null : _local;
    if (c.global == _global) {
      // The target moved, not the pointer.
      _local = c.local;
      return;
    }
    _global = c.global;
    _local = c.local;
    if (from == null || !c.isFree || c.speed < recognizer.speed) {
      _entry = null;
      return;
    }
    final box = Offset.zero & c.size;
    final isOn = box.contains(c.local);
    final way = _wayIn(box, from, c.local);
    if (!box.contains(from)) _entry = way?.$1 ?? (isOn ? c.local : null);
    if (isOn) return;
    final entry = _entry;
    final exit = way?.$2 ?? from;
    if (entry == null) return;
    final part = math.max(
      (exit.dx - entry.dx).abs() / box.width,
      (exit.dy - entry.dy).abs() / box.height,
    );
    if (part >= _crossed) emit(FlickedAcross(c));
  }

  /// The part of the line that is in the [box], or null.
  static (Offset, Offset)? _wayIn(Rect box, Offset from, Offset to) {
    final step = to - from;
    var start = 0.0;
    var end = 1.0;
    for (final (position, length, low, high) in [
      (from.dx, step.dx, box.left, box.right),
      (from.dy, step.dy, box.top, box.bottom),
    ]) {
      if (length == 0) {
        if (position < low || position > high) return null;
        continue;
      }
      final a = (low - position) / length;
      final b = (high - position) / length;
      start = math.max(start, math.min(a, b));
      end = math.min(end, math.max(a, b));
    }
    return start <= end ? (from + step * start, from + step * end) : null;
  }
}
