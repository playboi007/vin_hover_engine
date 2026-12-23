import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// Reduces jitter at low speed while keeping low lag at high speed.
class OneEuroFilter {
  OneEuroFilter({this.minCutoff = 1.5, this.beta = 0.02, this.dCutoff = 1.0});

  final double minCutoff;
  final double beta;
  final double dCutoff;

  double? _x;
  double _dx = 0;
  double? _t;

  static double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }

  void reset() {
    _x = null;
    _t = null;
    _dx = 0;
  }

  double filter(double x, double t) {
    if (_x == null || _t == null) {
      _x = x;
      _t = t;
      _dx = 0;
      return x;
    }
    final dt = t - _t!;
    if (dt <= 0) return _x!;
    _t = t;
    final rawDx = (x - _x!) / dt;
    _dx += _alpha(dCutoff, dt) * (rawDx - _dx);
    final cutoff = minCutoff + beta * _dx.abs();
    _x = _x! + _alpha(cutoff, dt) * (x - _x!);
    return _x!;
  }
}

/// Keeps filtered motion history to measure speed and direction.
class MotionTracker {
  /// The speed is zero after this time without a movement, in seconds.
  static const window = 0.0601;

  // Group starts are at least 1 ms apart, so 512 slots cover 0.4 s.
  static const _capacity = 512;
  final _times = Float64List(_capacity);
  final _xs = Float64List(_capacity);
  final _ys = Float64List(_capacity);
  final _fx = OneEuroFilter();
  final _fy = OneEuroFilter();
  int _start = 0;
  int _length = 0;
  double _groupStart = 0;
  double? _savedX, _savedY, _savedTimeX, _savedTimeY;
  double _savedDx = 0, _savedDy = 0;

  int _index(int offset) => (_start + offset) % _capacity;

  void reset() {
    _start = 0;
    _length = 0;
    _fx.reset();
    _fy.reset();
  }

  void add(Offset raw, double t) {
    if (_length > 0) {
      final newest = _times[_index(_length - 1)];
      if (t < newest) t = newest;
      if (t - newest > 1) reset();
    }
    final sameGroup = _length > 0 && t - _groupStart < 0.001;
    if (sameGroup) {
      _fx._x = _savedX;
      _fx._dx = _savedDx;
      _fx._t = _savedTimeX;
      _fy._x = _savedY;
      _fy._dx = _savedDy;
      _fy._t = _savedTimeY;
    } else {
      _groupStart = t;
      _savedX = _fx._x;
      _savedDx = _fx._dx;
      _savedTimeX = _fx._t;
      _savedY = _fy._x;
      _savedDy = _fy._dx;
      _savedTimeY = _fy._t;
      if (_length == _capacity) {
        _start = _index(1);
        _length--;
      }
      _length++;
    }
    final index = _index(_length - 1);
    _times[index] = t;
    _xs[index] = _fx.filter(raw.dx, t);
    _ys[index] = _fy.filter(raw.dy, t);
    while (_length > 1 && t - _times[_start] > 0.4) {
      _start = _index(1);
      _length--;
    }
  }

  /// Average path speed in the given age range, relative to the newest sample.
  double speedOver(double fromAge, double toAge) {
    if (_length < 2) return 0;
    return _speedInWindow(_times[_index(_length - 1)], fromAge, toAge);
  }

  double _speedInWindow(double newest, double fromAge, double toAge) {
    var first = -1;
    var previous = -1;
    var distance = 0.0;
    for (var i = 0; i < _length; i++) {
      final index = _index(i);
      final age = newest - _times[index];
      if (age > toAge || age < fromAge) continue;
      if (previous != -1) {
        final dx = _xs[index] - _xs[previous];
        final dy = _ys[index] - _ys[previous];
        distance += math.sqrt(dx * dx + dy * dy);
      }
      if (first == -1) first = index;
      previous = index;
    }
    if (first == -1 || previous == first) return 0;
    final span = _times[previous] - _times[first];
    return span <= 0 ? 0 : distance / span;
  }

  /// Path speed over the last 60 ms, or zero after 60 ms without a sample.
  double speedAt(double now) {
    if (_length == 0 || now - _times[_index(_length - 1)] > 0.06) return 0;
    return _speedInWindow(now, 0, 0.06);
  }

  /// Displacement velocity over the last 60 ms, or zero after a pause.
  Offset velocityAt(double now) {
    if (_length < 2) return Offset.zero;
    final last = _index(_length - 1);
    if (now - _times[last] > 0.06) return Offset.zero;
    var first = last;
    for (var i = _length - 2; i >= 0; i--) {
      final index = _index(i);
      if (now - _times[index] > 0.06) break;
      first = index;
    }
    final span = _times[last] - _times[first];
    if (span <= 0) return Offset.zero;
    return Offset(
      (_xs[last] - _xs[first]) / span,
      (_ys[last] - _ys[first]) / span,
    );
  }

  /// Whether the pointer was still fast at its last movement. A normal movement
  /// to a place gets slower before its end.
  bool get abruptStop {
    final last = speedOver(0, 0.06);
    // A longer time would contain the rest before a short movement.
    final before = speedOver(0.06, 0.12);
    return last > 300 && last > 0.6 * before;
  }
}
