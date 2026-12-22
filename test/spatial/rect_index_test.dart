import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/spatial/rect_index.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);

void main() {
  test('random changes match a list', () {
    for (var seed = 0; seed < seeds; seed++) {
      final random = Random(seed);
      final index = RectIndex();
      final boxes = <List<double>>[];
      void query(double x, double y) {
        final actual = <int>[];
        index.query(x, y, actual.add);
        final expected = <int>[];
        for (var i = 0; i < boxes.length; i++) {
          final b = boxes[i];
          if (b[0] <= x && x < b[2] && b[1] <= y && y < b[3]) expected.add(i);
        }
        actual.sort();
        expect(actual, expected, reason: 'seed $seed at $x, $y');
      }

      for (var step = 0; step < 350; step++) {
        if (step % 35 == 0) {
          final n = [0, 191, 192, 200, 256, 257, 1000, 2000][random.nextInt(8)];
          index.setLength(n);
          if (n < boxes.length) boxes.removeRange(n, boxes.length);
          while (boxes.length < n) {
            boxes.add([0, 0, 0, 0]);
          }
        } else if (boxes.isNotEmpty && random.nextInt(4) != 0) {
          final id = random.nextInt(boxes.length);
          final x = random.nextInt(40).toDouble(),
              y = random.nextInt(40).toDouble();
          final b = random.nextInt(8) == 0
              ? <double>[0, 0, 0, 0]
              : <double>[x, y, x + random.nextInt(8), y + random.nextInt(8)];
          boxes[id] = b;
          if (b[2] == 0) {
            index.clearRect(id);
          } else {
            index.setRect(id, b[0], b[1], b[2], b[3]);
          }
          if (step % 7 == 0) {
            query(b[0], b[1]);
            query(b[2], b[3]);
          }
        } else {
          query(random.nextInt(40).toDouble(), random.nextInt(40).toDouble());
        }
      }
    }
  });

  test('edges, invalid and infinite boxes in both modes', () {
    for (final n in [4, 300]) {
      final index = RectIndex()..setLength(n);
      index.setRect(0, 1, 2, 3, 4);
      index.setRect(
        1,
        double.negativeInfinity,
        double.negativeInfinity,
        double.infinity,
        double.infinity,
      );
      index.setRect(2, double.nan, 0, 10, 10);
      index.setRect(3, -1e200, -1e200, 1e200, 1e200);
      List<int> at(double x, double y) {
        final ids = <int>[];
        index.query(x, y, ids.add);
        return ids..sort();
      }

      expect(at(1, 2), [0, 1, 3]);
      expect(at(3, 4), [1, 3]);
      expect(at(double.infinity, 0), isEmpty);
      expect(at(double.nan, 0), isEmpty);
    }
  });

  test('lazy refit, reflow rebuild and overlaps', () {
    const n = 1024;
    final index = RectIndex()..setLength(n);
    for (var i = 0; i < n; i++) {
      index.setRect(
        i,
        (i % 32) * 10.0,
        (i ~/ 32) * 10.0,
        (i % 32) * 10.0 + 5,
        (i ~/ 32) * 10.0 + 5,
      );
    }
    void query() => index.query(155, 155, (_) {});
    query();
    expect(index.debugBuilds, 1);
    index.setRect(0, 0, 0, 5, 5);
    query();
    expect(index.debugRefits, 0);
    final order = List<int>.generate(n, (i) => i)..shuffle(Random(7));
    for (var i = 0; i < n; i++) {
      final j = order[i];
      index.setRect(
        i,
        (j % 32) * 10.0,
        (j ~/ 32) * 10.0,
        (j % 32) * 10.0 + 5,
        (j ~/ 32) * 10.0 + 5,
      );
    }
    query();
    expect(index.debugRefits, 1);
    expect(index.debugRead, greaterThan(n ~/ 2));
    query();
    expect(index.debugBuilds, 2);
    expect(index.debugRead, lessThan(n ~/ 2));
    for (var i = 0; i < n; i++) {
      index.setRect(i, 0, 0, 10, 10);
    }
    query();
    query();
    query();
    expect(index.debugBuilds, 2);
  });

  test('line layout and tree hysteresis', () {
    final index = RectIndex()..setLength(300);
    for (var i = 0; i < 300; i++) {
      index.setRect(i, i * 2.0, 0, i * 2.0 + 1, 1);
    }
    for (var i = 0; i < 300; i++) {
      final ids = <int>[];
      index.query(i * 2.0, 0, ids.add);
      expect(ids, [i]);
      ids.clear();
      index.query(i * 2.0 + 1, 1, ids.add);
      expect(ids, isEmpty);
    }
    final builds = index.debugBuilds;
    index.setLength(200);
    index.query(0, 0, (_) {});
    expect(index.debugBuilds, builds + 1);
    expect(index.debugRead, lessThan(200));
    index.setLength(191);
    index.query(0, 0, (_) {});
    expect(index.debugRead, 191);
    index.setLength(256);
    index.query(0, 0, (_) {});
    expect(index.debugRead, 256);
    index.setLength(257);
    index.query(0, 0, (_) {});
    expect(index.debugBuilds, builds + 2);
  });

  test('nested queries and changes during callbacks', () {
    final index = RectIndex()
      ..setLength(1)
      ..setRect(0, 0, 0, 1, 1);
    index.query(0, 0, (_) {
      expect(() => index.query(0, 0, (_) {}), throwsStateError);
      expect(
        () => index.setRect(0, 1, 1, 2, 2),
        throwsA(isA<AssertionError>()),
      );
    });
    expect(
      () => index.query(0, 0, (_) => throw StateError('visitor')),
      throwsStateError,
    );
    expect(() => index.query(0, 0, (_) {}), returnsNormally);
  });
}
