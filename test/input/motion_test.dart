import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/input/motion.dart';

void main() {
  test('constant speed is measured after filter settles', () {
    final tracker = MotionTracker();
    for (var i = 0; i <= 200; i++) {
      tracker.add(Offset(i * 2.0, 0), i * 0.01);
    }
    expect(tracker.speedOver(0, 0.2), closeTo(200, 2));
  });

  test('rest has zero speed and reset clears history', () {
    final tracker = MotionTracker();
    for (var i = 0; i < 20; i++) {
      tracker.add(const Offset(10, 20), i * 0.01);
    }
    expect(tracker.speedOver(0, 0.2), 0);
    tracker.add(const Offset(100, 20), 0.2);
    expect(tracker.speedOver(0, 0.2), greaterThan(0));
    tracker.reset();
    expect(tracker.speedOver(0, 0.2), 0);
    tracker.add(const Offset(500, 500), 1);
    expect(tracker.speedOver(0, 0.2), 0);
  });

  test('filter reduces jitter at rest', () {
    final filter = OneEuroFilter();
    filter.filter(0, 0);
    for (var i = 1; i <= 100; i++) {
      final raw = i.isEven ? -1.0 : 1.0;
      expect(filter.filter(raw, i * 0.01).abs(), lessThan(1));
    }
  });
}
