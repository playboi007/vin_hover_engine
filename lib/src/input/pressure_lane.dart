import 'dart:typed_data';

import 'clock_offset.dart';

/// Pressure from a source that is not Flutter, for example a trackpad.
///
/// Its samples come over another way than the positions, with another delay.
/// When the app was busy, many of both arrive in one moment, and not in their
/// order in time. So this converts the timestamps to engine time and keeps the
/// samples until the engine gets to their time.
class PressureLane {
  PressureLane({int capacity = 64})
    : _time = Float64List(capacity),
      _value = Float64List(capacity),
      _stages = Uint8List(capacity);

  final ClockOffset _clock = ClockOffset();
  final Float64List _time, _value;
  final Uint8List _stages;

  // Both only go up. The place in the lists is the rest of the division.
  int _added = 0;
  int _used = 0;

  /// The present sample.
  double pressure = 0;
  int stage = 0;

  /// Engine time of the present sample.
  double since = double.negativeInfinity;

  /// [source] is the timestamp of the source, [arrival] the engine time now.
  /// When it is full, the oldest sample goes away.
  void add(double source, double arrival, double pressure, int stage) {
    final time = _clock.toEngine(source, arrival);
    final i = _added % _time.length;
    _time[i] = time;
    _value[i] = pressure;
    _stages[i] = stage;
    _added++;
    if (_added - _used > _time.length) _used++;
  }

  /// The newest sample at or before the engine time [time] becomes the present
  /// one. It never goes back to an older one.
  void moveTo(double time) {
    while (_used < _added) {
      final i = _used % _time.length;
      if (_time[i] > time) return;
      since = _time[i];
      pressure = _value[i];
      stage = _stages[i];
      _used++;
    }
  }

  /// Nobody presses any more.
  void clear() {
    pressure = 0;
    stage = 0;
  }

  void reset() {
    _clock.reset();
    _used = _added;
    since = double.negativeInfinity;
    clear();
  }
}
