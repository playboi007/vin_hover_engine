import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/input/pressure_lane.dart';

void main() {
  test('each time sees the last sample before it', () {
    final lane = PressureLane();
    // They all arrive at the time 10, but they are from 9.7, 9.8 and 9.9. The
    // last one shows how much later its clock starts.
    lane
      ..add(1.7, 9.7, .1, 1)
      ..add(1.8, 10, .2, 1)
      ..add(1.9, 10, .3, 2);
    lane.moveTo(9.6);
    expect((lane.pressure, lane.stage), (0, 0));
    lane.moveTo(9.7);
    expect((lane.pressure, lane.stage), (.1, 1));
    lane.moveTo(9.85);
    expect((lane.pressure, lane.stage), (.2, 1));
    expect(lane.since, closeTo(9.8, 1e-9));
    lane.moveTo(20);
    expect((lane.pressure, lane.stage), (.3, 2));
    lane.moveTo(9.7);
    expect(lane.pressure, .3, reason: 'it never goes back');
  });

  test('a full lane forgets the oldest samples', () {
    final lane = PressureLane(capacity: 4);
    for (var i = 1; i <= 6; i++) {
      lane.add(i / 10, i / 10, i / 10, 1);
    }
    lane.moveTo(.25);
    expect(lane.pressure, 0);
    for (var i = 3; i <= 6; i++) {
      lane.moveTo(i / 10);
      expect(lane.pressure, i / 10);
    }
  });

  test('clear and reset', () {
    final lane = PressureLane()
      ..add(1, 100, .5, 1)
      ..moveTo(100);
    lane.clear();
    expect((lane.pressure, lane.stage), (0, 0));
    lane
      ..add(2, 101, .7, 1)
      ..reset()
      ..moveTo(1000);
    expect(lane.pressure, 0, reason: 'the sample is gone');
    // The time can start again.
    lane
      ..add(5, 1, .9, 2)
      ..moveTo(1);
    expect(lane.pressure, .9);
  });

  test('random samples and times: the same as a full search', () {
    final random = Random(1);
    for (var round = 0; round < 200; round++) {
      final lane = PressureLane(capacity: 16);
      final all = <(double, double)>[];
      var time = 0.0;
      var look = 0.0;
      for (var i = 0; i < 100; i++) {
        time += random.nextDouble() * .02;
        if (random.nextBool()) {
          final value = random.nextDouble();
          lane.add(time - 65000, time, value, 1);
          all.add((time, value));
        } else {
          look = max(look, time - random.nextDouble() * .05);
          lane.moveTo(look);
          // The clock conversion can have a small rounding error.
          final edge = all.any((s) => (s.$1 - look).abs() < 1e-6);
          if (edge) continue;
          final expected = all.where((s) => s.$1 <= look).lastOrNull?.$2 ?? 0;
          expect(lane.pressure, expected);
        }
      }
    }
  });
}
