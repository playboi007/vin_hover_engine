import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/input/sample_buffer.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);

typedef Sample = ({
  double time,
  double x,
  double y,
  SampleKind kind,
  int buttons,
});

class Model {
  Model(this.capacity);
  final int capacity;
  final samples = <Sample>[];
  int joined = 0;
  double? lastTime;

  bool add(Sample sample) {
    if (samples.length == capacity) {
      var pair = -1;
      for (var i = 0; i < samples.length - 1; i++) {
        if (samples[i].kind == SampleKind.motion &&
            samples[i + 1].kind == SampleKind.motion &&
            samples[i].buttons == samples[i + 1].buttons) {
          pair = i;
          break;
        }
      }
      if (pair < 0) return false;
      samples.removeAt(pair);
      joined++;
    }
    if (lastTime != null && sample.time < lastTime!) {
      sample = (
        time: lastTime!,
        x: sample.x,
        y: sample.y,
        kind: sample.kind,
        buttons: sample.buttons,
      );
    }
    lastTime = sample.time;
    samples.add(sample);
    return true;
  }

  void clear() {
    samples.clear();
    joined = 0;
    lastTime = null;
  }
}

Sample sample(
  int id, {
  SampleKind kind = SampleKind.motion,
  int buttons = 0,
  double? time,
}) => (
  time: time ?? id.toDouble(),
  x: id.toDouble(),
  y: -id.toDouble(),
  kind: kind,
  buttons: buttons,
);

bool add(SampleBuffer buffer, Sample s) =>
    buffer.add(time: s.time, x: s.x, y: s.y, kind: s.kind, buttons: s.buttons);

List<Sample> take(SampleBuffer buffer) {
  final result = <Sample>[];
  buffer.take(
    (time, x, y, kind, buttons) =>
        result.add((time: time, x: x, y: y, kind: kind, buttons: buttons)),
  );
  return result;
}

void main() {
  test('capacity must be a power of two and at least eight', () {
    for (final capacity in [0, 4, 9, 15]) {
      expect(() => SampleBuffer(capacity: capacity), throwsAssertionError);
    }
    expect(SampleBuffer().pending, 0);
  });

  test('joins the oldest matching neighbours and keeps their newer sample', () {
    final b = SampleBuffer(capacity: 8);
    final kinds = [
      SampleKind.down,
      SampleKind.motion,
      SampleKind.motion,
      SampleKind.motion,
      SampleKind.up,
      SampleKind.motion,
      SampleKind.motion,
      SampleKind.cancel,
    ];
    for (var i = 0; i < 8; i++) {
      expect(add(b, sample(i, kind: kinds[i])), isTrue);
    }
    expect(add(b, sample(8)), isTrue);
    expect(add(b, sample(9)), isTrue);
    expect(b.joined, 2);
    expect(take(b).map((s) => s.x), [0, 3, 4, 5, 6, 7, 8, 9]);
  });

  test(
    'different buttons and edges prevent joins; failed add changes nothing',
    () {
      final b = SampleBuffer(capacity: 8);
      final expected = <Sample>[];
      for (var i = 0; i < 8; i++) {
        final s = sample(
          i,
          kind: i == 4 ? SampleKind.down : SampleKind.motion,
          buttons: i % 2,
        );
        expected.add(s);
        expect(add(b, s), isTrue);
      }
      expect(add(b, sample(99, time: 1000)), isFalse);
      expect(b.pending, 8);
      expect(b.joined, 0);
      expect(take(b), expected);
      expect(add(b, sample(8, time: 8)), isTrue);
      expect(take(b).single.time, 8);
    },
  );

  test('time is monotonic across takes and clear starts a new stream', () {
    final b = SampleBuffer();
    add(b, sample(1, time: 10));
    add(b, sample(2, time: 2));
    expect(take(b).map((s) => s.time), [10, 10]);
    add(b, sample(3, time: 1));
    expect(take(b).single.time, 10);
    b.clear();
    add(b, sample(4, time: 1));
    expect(take(b).single.time, 1);
  });

  test('clear discards pending samples and resets diagnostics', () {
    final b = SampleBuffer(capacity: 8);
    for (var i = 0; i < 9; i++) {
      add(b, sample(i));
    }
    expect(b.joined, 1);
    b.clear();
    expect(b.pending, 0);
    expect(b.joined, 0);
    expect(take(b), isEmpty);
    expect(add(b, sample(10)), isTrue);
    expect(take(b), [sample(10)]);
  });

  test(
    'take permits add, rejects nested take, and consumes a throwing sample',
    () {
      final b = SampleBuffer(capacity: 8);
      add(b, sample(0));
      add(b, sample(1));
      final seen = <double>[];
      b.take((time, x, y, kind, buttons) {
        seen.add(x);
        if (x == 0) {
          expect(() => b.take((_, _, _, _, _) {}), throwsStateError);
          add(b, sample(2));
        }
      });
      expect(seen, [0, 1, 2]);
      for (var i = 3; i < 6; i++) {
        add(b, sample(i));
      }
      expect(
        () => b.take((time, x, y, kind, buttons) {
          throw StateError('visitor');
        }),
        throwsStateError,
      );
      expect(b.pending, 2);
      expect(take(b).map((s) => s.x), [4, 5]);
    },
  );

  test('random operations match a list model and preserve edges', () {
    for (final capacity in [8, 16]) {
      for (var seed = 0; seed < seeds; seed++) {
        final random = Random(seed);
        final b = SampleBuffer(capacity: capacity);
        final model = Model(capacity);
        final accepted = <Sample>[];
        final visited = <Sample>[];
        for (var id = 0; id < 1000; id++) {
          final op = random.nextInt(100);
          if (op < 84) {
            final s = sample(
              id,
              kind: SampleKind
                  .values[random.nextInt(5) == 0 ? 1 + random.nextInt(3) : 0],
              buttons: random.nextInt(3),
              time: (id - random.nextInt(8)).toDouble(),
            );
            final before = List<Sample>.of(model.samples);
            final expected = model.add(s);
            expect(add(b, s), expected, reason: 'seed $seed');
            if (expected) {
              accepted.add(model.samples.last);
              if (before.length == capacity) {
                // The final motion before each edge must survive every join.
                for (var i = 1; i < before.length; i++) {
                  if (before[i].kind != SampleKind.motion &&
                      before[i - 1].kind == SampleKind.motion) {
                    expect(
                      model.samples,
                      contains(before[i - 1]),
                      reason: 'seed $seed',
                    );
                  }
                }
              }
            }
          } else if (op < 95) {
            final actual = take(b);
            expect(actual, model.samples, reason: 'seed $seed');
            visited.addAll(actual);
            model.samples.clear();
          } else {
            if (random.nextBool()) {
              b.clear();
              model.clear();
              visited.clear();
              accepted.clear();
              expect(b.pending, 0, reason: 'seed $seed');
              expect(b.joined, 0, reason: 'seed $seed');
              continue;
            }
            // Compare each uninterrupted stream separately.
            final actual = take(b);
            expect(actual, model.samples, reason: 'seed $seed');
            visited.addAll(actual);
            expect(
              visited.where((s) => s.kind != SampleKind.motion),
              accepted.where((s) => s.kind != SampleKind.motion),
              reason: 'seed $seed',
            );
            expect(
              visited.map((s) => s.x).toSet().length,
              visited.length,
              reason: 'seed $seed',
            );
            for (var i = 1; i < visited.length; i++) {
              expect(
                visited[i].time,
                greaterThanOrEqualTo(visited[i - 1].time),
                reason: 'seed $seed',
              );
            }
            visited.clear();
            accepted.clear();
            b.clear();
            model.clear();
          }
          expect(b.pending, model.samples.length, reason: 'seed $seed');
          expect(b.joined, model.joined, reason: 'seed $seed');
        }
        expect(take(b), model.samples, reason: 'seed $seed');
      }
    }
  });
}
