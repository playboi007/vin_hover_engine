import 'dart:typed_data';

/// Converts the timestamps of one event source to engine time, in seconds.
///
/// The two clocks have different zero points, and the source clock can stop
/// while the computer sleeps. The only information is the delay between a
/// timestamp and the arrival of its event. The smallest recent delay is the
/// best estimate of the offset, because everything above it is waiting time.
///
/// A slow frame makes many events wait, and then they arrive together. Their
/// timestamps are still correct, so this must not look like a clock that
/// changed. The difference: a waiting batch arrives in one moment, but a
/// changed clock stays different while time passes.
///
/// Inputs must be finite, and arrivals must not go back until [reset].
class ClockOffset {
  ClockOffset({int window = 64, this.jump = 0.05})
    : assert(window > 0 && jump > 0),
      _delays = Float64List(window);

  /// A delay that is longer than usual by this many seconds is late.
  final double jump;

  /// Some events with one timestamp are normal, because browsers round. When
  /// they arrive over a longer time than this, the source has no real clock.
  static const _sameTimestampSpread = 0.004;

  final Float64List _delays;
  int _length = 0;
  int _next = 0;
  double _offset = 0;

  double _source = double.nan;

  /// Arrival of the first event with the timestamp [_source].
  double _sourceSince = double.nan;
  double _arrival = double.negativeInfinity;
  double _result = double.negativeInfinity;

  /// Arrival of the first event in the present series of late events.
  double _lateSince = double.nan;

  /// The engine time of an event, never later than [arrival] and never earlier
  /// than the last result.
  double toEngine(double source, double arrival) {
    if (!(arrival - source).isFinite) {
      throw ArgumentError('The timestamps must be finite: $source, $arrival');
    }
    if (arrival < _arrival) {
      throw ArgumentError.value(
        arrival,
        'arrival',
        'earlier than the last one',
      );
    }
    final delay = arrival - source;
    if (source != _source) {
      _source = source;
      _sourceSince = arrival;
    }
    final noClock = arrival - _sourceSince > _sameTimestampSpread;

    if (_length == 0 || noClock) {
      _startAgain(delay);
    } else if (delay <= _offset + jump) {
      _lateSince = double.nan;
      _add(delay);
    } else if (_lateSince.isNaN) {
      _lateSince = arrival;
    } else if (arrival - _lateSince > jump) {
      _startAgain(delay);
    }

    _arrival = arrival;
    final time = source + _offset;
    if (time > _result) _result = time < arrival ? time : arrival;
    return _result;
  }

  void _add(double delay) {
    _delays[_next] = delay;
    _next = (_next + 1) % _delays.length;
    if (_length < _delays.length) _length++;
    _offset = _delays[0];
    for (var i = 1; i < _length; i++) {
      if (_delays[i] < _offset) _offset = _delays[i];
    }
  }

  void _startAgain(double delay) {
    _length = 0;
    _next = 0;
    _lateSince = double.nan;
    _add(delay);
  }

  void reset() {
    _length = 0;
    _next = 0;
    _lateSince = double.nan;
    _source = double.nan;
    _arrival = double.negativeInfinity;
    _result = double.negativeInfinity;
  }
}
