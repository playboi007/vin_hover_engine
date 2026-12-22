import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// One Euro filter. Removes jitter at low speed and keeps low lag at high
/// speed.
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
    final dt = math.max(t - _t!, 1e-4);
    _t = t;
    final rawDx = (x - _x!) / dt;
    _dx += _alpha(dCutoff, dt) * (rawDx - _dx);
    final cutoff = minCutoff + beta * _dx.abs();
    _x = _x! + _alpha(cutoff, dt) * (x - _x!);
    return _x!;
  }
}

class MotionSample {
  const MotionSample(this.t, this.p);
  final double t;
  final Offset p;
}

/// Keeps a short buffer of filtered samples and calculates motion features.
class MotionTracker {
  final _fx = OneEuroFilter();
  final _fy = OneEuroFilter();
  final List<MotionSample> _buf = [];

  void reset() {
    _buf.clear();
    _fx.reset();
    _fy.reset();
  }

  void add(Offset raw, double t) {
    final p = Offset(_fx.filter(raw.dx, t), _fy.filter(raw.dy, t));
    _buf.add(MotionSample(t, p));
    while (t - _buf.first.t > 0.4) {
      _buf.removeAt(0);
    }
  }

  /// Average speed (px/s) of the samples with an age between [fromAge] and
  /// [toAge] seconds, relative to the newest sample.
  double speedOver(double fromAge, double toAge) {
    if (_buf.length < 2) return 0.0;
    final newest = _buf.last.t;
    MotionSample? first;
    MotionSample? prev;
    var dist = 0.0;
    for (final s in _buf) {
      final age = newest - s.t;
      if (age > toAge || age < fromAge) continue;
      if (prev != null) dist += (s.p - prev.p).distance;
      first ??= s;
      prev = s;
    }
    if (first == null || prev == null) return 0.0;
    final span = prev.t - first.t;
    return span <= 0 ? 0.0 : dist / span;
  }

  /// True when the pointer stopped from a constant speed with no
  /// deceleration. On a trackpad, this often means that the finger lifted.
  bool get abruptStop {
    final before = speedOver(0.06, 0.25);
    final last = speedOver(0, 0.06);
    return before > 300 && last > 0.6 * before;
  }
}
