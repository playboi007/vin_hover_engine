import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/input/motion.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);

// A list model that computes the filter independently for each axis.
class ModelFilter {
  double? value;
  double? time;
  double derivative = 0;

  double filter(double input, double now) {
    if (value == null) {
      value = input;
      time = now;
      return input;
    }
    final dt = now - time!;
    time = now;
    double alpha(double cutoff) => 1 / (1 + (1 / (2 * math.pi * cutoff)) / dt);
    final rawDerivative = (input - value!) / dt;
    derivative += alpha(1) * (rawDerivative - derivative);
    value = value! + alpha(1.5 + 0.02 * derivative.abs()) * (input - value!);
    return value!;
  }
}

class Model {
  final xs = ModelFilter();
  final ys = ModelFilter();
  final samples = <(double, Offset)>[];

  void add(double t, Offset p) {
    samples.add((t, Offset(xs.filter(p.dx, t), ys.filter(p.dy, t))));
    samples.removeWhere((s) => t - s.$1 > 0.4);
  }

  double speed(double now, double from, double to) {
    final window = samples
        .where((s) => now - s.$1 >= from && now - s.$1 <= to)
        .toList();
    if (window.length < 2) return 0;
    var distance = 0.0;
    for (var i = 1; i < window.length; i++) {
      distance += (window[i].$2 - window[i - 1].$2).distance;
    }
    return distance / (window.last.$1 - window.first.$1);
  }

  Offset velocity(double now) {
    final window = samples
        .where((s) => now - s.$1 >= 0 && now - s.$1 <= 0.06)
        .toList();
    if (window.length < 2) return Offset.zero;
    return (window.last.$2 - window.first.$2) /
        (window.last.$1 - window.first.$1);
  }
}

void main() {
  test('rounded timestamps preserve constant speed for 1, 3 and 8 samples', () {
    final trackers = [MotionTracker(), MotionTracker(), MotionTracker()];
    final counts = [1, 3, 8];
    for (var i = 0; i <= 1000; i++) {
      final t = i / 1000;
      for (var j = 0; j < trackers.length; j++) {
        for (var k = 0; k < counts[j]; k++) {
          trackers[j].add(Offset(500 * t, 0), t);
        }
        if (i > 100) {
          expect(trackers[j].speedAt(t), greaterThan(0));
          expect(trackers[j].speedAt(t), closeTo(trackers[0].speedAt(t), 10));
        }
      }
    }
    expect(trackers[0].speedAt(1), closeTo(500, 10));
  });

  test('velocity follows diagonal and circle; speed uses path length', () {
    final diagonal = MotionTracker();
    for (var i = 0; i <= 500; i++) {
      diagonal.add(Offset(i * 2.0, i * 3.0), i * 0.002);
    }
    final v = diagonal.velocityAt(1);
    expect(v.dx, closeTo(1000, 20));
    expect(v.dy, closeTo(1500, 30));
    final circle = MotionTracker();
    for (var i = 0; i <= 500; i++) {
      final a = i * 0.004 * math.pi;
      circle.add(Offset(100 * math.cos(a), 100 * math.sin(a)), i * 0.002);
    }
    final cv = circle.velocityAt(1);
    expect(cv.dy, greaterThan(500));
    expect(cv.dx, greaterThan(0));
    expect(circle.speedAt(1), greaterThan(cv.distance));
  });

  test('rest, stale window and reset', () {
    final tracker = MotionTracker();
    for (var i = 0; i < 20; i++) {
      tracker.add(const Offset(10, 20), i * 0.01);
    }
    expect(tracker.speedAt(0.19), 0);
    tracker.add(const Offset(100, 20), 0.2);
    expect(tracker.speedAt(0.2), greaterThan(0));
    expect(tracker.speedAt(0.261), 0);
    expect(tracker.velocityAt(0.261), Offset.zero);
    expect(tracker.speedAt(0.255), 0);
    tracker.reset();
    expect(tracker.speedOver(0, 0.2), 0);
    expect(tracker.velocityAt(0.2), Offset.zero);
  });

  test('long gap resets and reversed time joins newest group', () {
    final tracker = MotionTracker();
    final expected = MotionTracker();
    for (var i = 0; i < 50; i++) {
      tracker.add(Offset(i * 5.0, 0), i * 0.01);
    }
    tracker.add(const Offset(50, 40), 2);
    expected.add(const Offset(50, 40), 2);
    tracker.add(const Offset(100, 80), 1);
    expected.add(const Offset(100, 80), 2);
    tracker.add(const Offset(110, 90), 2.01);
    expected.add(const Offset(110, 90), 2.01);
    expect(tracker.speedAt(2.01), expected.speedAt(2.01));
    expect(tracker.velocityAt(2.01), expected.velocityAt(2.01));
  });

  test('abruptStop is read at the last movement', () {
    final sudden = MotionTracker();
    final slow = MotionTracker();
    for (var i = 0; i <= 100; i++) {
      final t = i * 0.01;
      sudden.add(Offset(t * 1000, 0), t);
      final x = t < 0.8 ? t * 1000 : 800 + (t - 0.8) * 50;
      slow.add(Offset(x, 0), t);
    }
    expect(sudden.abruptStop, isTrue);
    expect(slow.abruptStop, isFalse);
    final always = MotionTracker();
    for (var i = 0; i <= 100; i++) {
      always.add(Offset(i * 2, 0), i * 0.01);
    }
    expect(always.abruptStop, isFalse, reason: '200 px/s is not fast');
  });

  test('8000 samples per second retain correct history', () {
    final tracker = MotionTracker();
    for (var i = 0; i <= 16000; i++) {
      final t = i / 8000;
      tracker.add(Offset(t * 800, 0), t);
    }
    expect(tracker.speedAt(2), closeTo(800, 16));
    expect(tracker.speedOver(0.06, 0.25), closeTo(800, 16));
    expect(tracker.velocityAt(2).dx, closeTo(800, 16));
  });

  test('random groups equal a last-sample-only model exactly', () {
    for (var seed = 0; seed < seeds; seed++) {
      final random = math.Random(seed);
      final tracker = MotionTracker();
      final model = Model();
      for (var i = 0; i < 300; i++) {
        final start = i * 0.003;
        final count = 1 + random.nextInt(8);
        var t = start;
        var p = Offset.zero;
        for (var j = 0; j < count; j++) {
          t = start + j * 0.0001;
          p = Offset(random.nextDouble() * 1000, random.nextDouble() * 1000);
          tracker.add(p, t);
        }
        model.add(t, p);
        final reason = 'seed $seed, group $i';
        expect(tracker.speedAt(t), model.speed(t, 0, 0.06), reason: reason);
        expect(
          tracker.speedOver(0.06, 0.25),
          model.speed(t, 0.06, 0.25),
          reason: reason,
        );
        expect(tracker.velocityAt(t), model.velocity(t), reason: reason);
      }
    }
  });
}
