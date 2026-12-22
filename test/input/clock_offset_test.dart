import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/input/clock_offset.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);

void main() {
  test('the smallest recent delay is the offset', () {
    final clock = ClockOffset(window: 2, jump: 10);
    expect(clock.toEngine(0, 1), 1);
    expect(clock.toEngine(1, 3), 2, reason: 'the delay of 1 is still known');
    expect(clock.toEngine(2, 5), 4, reason: 'only delays 2 and 3 are left');
  });

  test('a result is never later than its arrival and never goes back', () {
    final clock = ClockOffset(jump: 10);
    expect(clock.toEngine(5, 5), 5);
    expect(clock.toEngine(7, 6), 6);
    expect(clock.toEngine(3, 6), 6);
  });

  test('events that wait for a slow frame keep their own times', () {
    final clock = ClockOffset();
    double trueTime(int i) => i * 0.008;
    double source(int i) => 1000 + trueTime(i);
    for (var i = 0; i < 50; i++) {
      clock.toEngine(source(i), trueTime(i) + 0.002);
    }
    // The app is busy for 200 ms. Then 25 events arrive in one moment.
    final arrival = trueTime(74) + 0.002;
    for (var i = 50; i < 75; i++) {
      expect(
        clock.toEngine(source(i), arrival),
        closeTo(trueTime(i) + 0.002, 1e-9),
        reason: 'event $i',
      );
    }
    expect(clock.toEngine(source(75), trueTime(75) + 0.002), greaterThan(0.6));
  });

  test('single late events do not add up to a clock change', () {
    final clock = ClockOffset();
    for (var i = 0; i < 500; i++) {
      final late = i % 50 == 49;
      final time = clock.toEngine(i * 0.1, i * 0.1 + (late ? 0.09 : 0));
      expect(time, closeTo(i * 0.1, 1e-9), reason: 'event $i');
    }
  });

  test('a clock that stopped during 18 hours of sleep is found again', () {
    const sleep = 18 * 3600.0;
    final clock = ClockOffset();
    for (var i = 0; i < 100; i++) {
      clock.toEngine(i * 0.008, i * 0.008);
    }
    var wrong = 0;
    for (var i = 100; i < 200; i++) {
      final arrival = sleep + i * 0.008;
      if ((clock.toEngine(i * 0.008, arrival) - arrival).abs() > 1e-9) wrong++;
    }
    // 50 ms at 125 Hz, and one event more.
    expect(wrong, inInclusiveRange(1, 8));
  });

  test('a source clock that jumps forward is used at once', () {
    final clock = ClockOffset();
    clock.toEngine(0, 1);
    expect(clock.toEngine(500, 2), 2);
    expect(clock.toEngine(500.01, 2.01), closeTo(2.01, 1e-9));
  });

  test('a first event that comes late does not spoil the next ones', () {
    final clock = ClockOffset();
    clock.toEngine(0, 0.3);
    expect(clock.toEngine(0.31, 0.312), 0.312);
    expect(clock.toEngine(0.32, 0.33), closeTo(0.322, 1e-9));
  });

  test('events without a real timestamp follow their arrival', () {
    // The step is the time between two events: a widget test, and a fast mouse.
    for (final step in [0.016, 0.001]) {
      final clock = ClockOffset();
      for (var i = 0; i < 500; i++) {
        final arrival = i * step;
        expect(
          clock.toEngine(0, arrival),
          closeTo(arrival, 0.0041),
          reason: 'event $i, step $step',
        );
      }
    }
  });

  test('timestamps rounded to 1 ms stay within 1 ms', () {
    final clock = ClockOffset();
    for (var i = 0; i < 5000; i++) {
      final arrival = i / 3000;
      final source = (arrival * 1000).floorToDouble() / 1000;
      final time = clock.toEngine(source, arrival);
      if ((time - arrival).abs() > 0.001 + 1e-9) {
        fail('event $i: $time, arrival $arrival');
      }
    }
  });

  test('clocks that drift apart stay together', () {
    // 50 millionths is the drift of a bad quartz clock. In 10 minutes that is
    // 30 ms. The window of 64 events is short, so the error stays small.
    for (final drift in [1.00005, 0.99995]) {
      final clock = ClockOffset();
      for (var i = 0; i < 600 * 125; i++) {
        final arrival = i / 125;
        final error = arrival - clock.toEngine(arrival * drift, arrival);
        if (error < 0 || error > 0.0001) fail('event $i, $drift: $error');
      }
    }
  });

  test('reset forgets everything', () {
    final clock = ClockOffset()..toEngine(0, 100);
    clock.reset();
    expect(clock.toEngine(50, 1), 1);
  });

  test('input that makes no sense is refused and changes nothing', () {
    final clock = ClockOffset();
    expect(clock.toEngine(0, 1), 1);
    expect(() => clock.toEngine(double.nan, 2), throwsArgumentError);
    expect(() => clock.toEngine(1, double.infinity), throwsArgumentError);
    expect(() => clock.toEngine(1, 0), throwsArgumentError);
    expect(clock.toEngine(1, 2), 2);
  });

  // A true time line with waiting events, slow frames and sleep. The bounds
  // must hold for each event. After a quiet period the error must be small.
  test('random time lines keep the bounds and find the right time again', () {
    for (var seed = 0; seed < seeds; seed++) {
      final random = math.Random(seed);
      final clock = ClockOffset();
      var offset = random.nextDouble() * 1e5 - 5e4;
      var now = 0.0;
      var last = double.negativeInfinity;
      for (var block = 0; block < 12; block++) {
        final what = random.nextInt(3);
        if (what == 0) {
          // Sleep: engine time goes on, the source clock does not.
          final sleep = random.nextDouble() * 1e4;
          now += sleep;
          offset -= sleep;
        } else if (what == 1) {
          // A slow frame: all events of this period arrive at its end.
          final end = now + 0.02 + random.nextDouble() * 0.4;
          final step = 0.001 + random.nextDouble() * 0.015;
          for (var t = now; t < end; t += step) {
            last = _checked(clock, t + offset, end, last, 'seed $seed');
          }
          now = end;
        }
        for (var i = 0; i < 80; i++) {
          now += 0.001 + random.nextDouble() * 0.015;
          final arrival = now + 0.002 * random.nextDouble();
          final time = _checked(
            clock,
            now + offset,
            arrival,
            last,
            'seed $seed',
          );
          if (i >= 70) {
            expect(
              time,
              closeTo(now, 0.0021),
              reason: 'seed $seed, $block, $i',
            );
          }
          last = time;
          now = arrival;
        }
      }
    }
  });
}

double _checked(
  ClockOffset clock,
  double source,
  double arrival,
  double last,
  String reason,
) {
  final time = clock.toEngine(source, arrival);
  expect(time, lessThanOrEqualTo(arrival), reason: reason);
  expect(time, greaterThanOrEqualTo(last), reason: reason);
  return time;
}
