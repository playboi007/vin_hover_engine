/// Random pages and random steps. After each step, the output of each target
/// must follow its rules.
library;

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/scene.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);

class Target {
  Target(this.id, this.recognizers) {
    controller.events.listen((event) {
      events.add(event);
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        errors.add('event during persistent callbacks: $event');
      }
      if (event is DwellStarted &&
          singlePointer() &&
          controller.state.value.owner == null) {
        errors.add('DwellStarted with no owner');
      }
    });
  }
  final int id;
  final controller = HoverController();
  List<HoverRecognizer> recognizers;
  final events = <HoverEvent>[];
  final errors = <String>[];
  bool Function() singlePointer = () => true;
  bool present = true;
  bool enabled = true;
}

List<HoverRecognizer> randomRecognizers(Random r) => [
  if (r.nextBool())
    if (r.nextBool()) const Approach(60) else const Approach.inRegion(),
  if (r.nextBool())
    if (r.nextBool())
      const Dwell()
    else
      const Dwell(Duration(milliseconds: 100)),
  if (r.nextInt(3) == 0) const Dwell.after(Dwell, Duration(milliseconds: 200)),
  if (r.nextBool())
    if (r.nextBool())
      const Link(after: Dwell, time: Duration(milliseconds: 200))
    else
      const Link(time: Duration(milliseconds: 300)),
];

void main() {
  for (var part = 0; part < 10; part++) {
    testWidgets('random steps keep the rules, part $part', (tester) async {
      for (var seed = part; seed < seeds; seed += 10) {
        final random = Random(seed);
        final steps = <String>[];
        final targets = List.generate(
          2 + random.nextInt(5),
          (i) => Target(i, randomRecognizers(random)),
        );
        Widget wrap(Target target, Widget child) => HoverEnabled(
          enabled: target.enabled,
          child: HoverTarget(
            key: ValueKey(target.id),
            controller: target.controller,
            recognizers: target.recognizers,
            child: child,
          ),
        );
        Widget scene() {
          final children = <Widget>[];
          // Targets 0 and 1 are nested. The remaining cards overlap in a stack.
          if (targets[0].present) {
            children.add(
              Positioned(
                left: 20,
                top: 20,
                child: wrap(
                  targets[0],
                  SizedBox(
                    width: 150,
                    height: 150,
                    child: targets[1].present
                        ? Center(
                            child: wrap(
                              targets[1],
                              const SizedBox(width: 80, height: 80),
                            ),
                          )
                        : const SizedBox(),
                  ),
                ),
              ),
            );
          } else if (targets[1].present) {
            children.add(
              Positioned(
                left: 55,
                top: 55,
                child: wrap(targets[1], const SizedBox(width: 80, height: 80)),
              ),
            );
          }
          for (var i = 2; i < targets.length; i++) {
            if (targets[i].present) {
              children.add(
                Positioned(
                  left: 90.0 + (i - 2) * 45,
                  top: 60.0 + (i % 2) * 35,
                  child: wrap(
                    targets[i],
                    const SizedBox(width: 120, height: 120),
                  ),
                ),
              );
            }
          }
          return page(
            HoverRegion(
              child: SizedBox(
                width: 400,
                height: 300,
                child: Stack(children: children),
              ),
            ),
          );
        }

        final mouseGesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          pointer: 1,
        );
        final finger = TestGesture(
          dispatcher: tester.sendEventToBinding,
          kind: PointerDeviceKind.touch,
          pointer: 2,
          device: 2,
        );
        var fingerDown = false;
        for (final target in targets) {
          target.singlePointer = () => !fingerDown;
        }
        var position = const Offset(500, 500);
        var fingerPosition = Offset.zero;
        try {
          // Each seed starts with a way out of a target that still senses the
          // pointer, because random moves seldom do this after a dwell.
          final initialRecognizers = targets[0].recognizers;
          targets[0].recognizers = const [
            Approach(60),
            Dwell(Duration(milliseconds: 100)),
          ];
          await tester.pumpWidget(scene());
          steps.add('probe move (30,30), rest 400ms, move (10,30)');
          await mouseGesture.moveTo(const Offset(30, 30));
          await tester.pump(ms(400));
          expect(targets[0].controller.state.value.owner, Dwell);
          await mouseGesture.moveTo(const Offset(10, 30));
          await tester.pump();
          expect(
            targets[0].controller.state.value.owner,
            isNull,
            reason: 'owner ends on leaving while still in approach range',
          );
          expect(
            targets[0].events.whereType<DwellEnded>().single.reason,
            HoverEnd.exited,
          );
          targets[0].recognizers = initialRecognizers;
          await tester.pumpWidget(scene());
          position = const Offset(10, 30);
          for (var step = 0; step < 40; step++) {
            final before = [for (final t in targets) t.events.length];
            final hadFinger = fingerDown;
            final t = targets[random.nextInt(targets.length)];
            final op = random.nextInt(14);
            switch (op) {
              case 0:
              case 1:
                position = random.nextBool()
                    ? Offset(
                        random.nextInt(370).toDouble(),
                        random.nextInt(280).toDouble(),
                      )
                    : position + Offset((1 + random.nextInt(4)).toDouble(), 0);
                steps.add('move $position');
                await mouseGesture.moveTo(position);
              case 2:
                final duration = [0, 16, 100, 400, 1000][random.nextInt(5)];
                steps.add('pump $duration ms');
                await tester.pump(ms(duration));
              case 3:
                steps.add('click $position');
                await mouseGesture.down(position);
                await mouseGesture.up();
              case 4:
                if (!fingerDown) {
                  fingerPosition = Offset(
                    random.nextInt(300).toDouble(),
                    random.nextInt(250).toDouble(),
                  );
                  steps.add('finger down $fingerPosition');
                  fingerDown = true;
                  await finger.down(fingerPosition);
                } else {
                  fingerPosition += const Offset(5, 3);
                  steps.add('finger move $fingerPosition');
                  await finger.moveTo(fingerPosition);
                }
              case 5:
                steps.add('finger ${fingerDown ? 'up/cancel' : 'idle'}');
                if (fingerDown) {
                  if (random.nextBool()) {
                    await finger.up();
                  } else {
                    await finger.cancel();
                  }
                  fingerDown = false;
                }
              case 6:
                steps.add('scroll $position');
                await tester.sendEventToBinding(
                  PointerScrollEvent(
                    position: position,
                    scrollDelta: const Offset(0, 10),
                    device: 1,
                  ),
                );
              case 7:
                steps.add('start ${t.id}');
                if (random.nextBool()) {
                  t.controller.start<Dwell>();
                } else {
                  t.controller.start<Link>();
                }
              case 8:
                steps.add('stop ${t.id}');
                t.controller.stop();
              case 9:
                steps.add('capture/release ${t.id}');
                if (random.nextBool()) {
                  t.controller.capture();
                } else {
                  t.controller.release();
                }
              case 10:
                steps.add('escape');
                await tester.sendKeyEvent(LogicalKeyboardKey.escape);
              case 11:
                steps.add('recognizers ${t.id}');
                t.recognizers = randomRecognizers(random);
                await tester.pumpWidget(scene());
              case 12:
                t.present = !t.present;
                steps.add('present ${t.id} ${t.present}');
                await tester.pumpWidget(scene());
              case 13:
                t.enabled = !t.enabled;
                steps.add('enabled ${t.id} ${t.enabled}');
                await tester.pumpWidget(scene());
            }
            await tester.pump();
            for (final target in targets) {
              final open = <(Type, int)>{};
              var hovered = false;
              for (final event in target.events) {
                final (type, start, end) = switch (event) {
                  ApproachStarted() => (Approach, true, false),
                  ApproachEnded() => (Approach, false, true),
                  DwellStarted() => (Dwell, true, false),
                  DwellEnded() => (Dwell, false, true),
                  LinkStarted() => (Link, true, false),
                  LinkEnded() => (Link, false, true),
                  _ => (Object, false, false),
                };
                final key = (type, event.device);
                if (start) {
                  expect(
                    open.add(key),
                    isTrue,
                    reason: 'duplicate $key target ${target.id}',
                  );
                }
                if (end) {
                  expect(
                    open.remove(key),
                    isTrue,
                    reason: 'unmatched end $key target ${target.id}',
                  );
                }
                if (event is HoverEntered) {
                  expect(hovered, isFalse);
                  hovered = true;
                }
                if (event is HoverExited) {
                  expect(hovered, isTrue);
                  hovered = false;
                }
              }
              expect(target.errors, isEmpty, reason: 'target ${target.id}');
              final state = target.controller.state.value;
              expect(state.isHovered, hovered, reason: 'target ${target.id}');
              expect([null, Dwell, Link], contains(state.owner));
              if (state.owner != null) {
                expect(
                  open.any((key) => key.$1 == state.owner),
                  isTrue,
                  reason: 'target ${target.id} owner ${state.owner}',
                );
              }
              expect(state.proximity, inInclusiveRange(0.0, 1.0));
              if (!open.any((key) => key.$1 == Approach)) {
                expect(state.proximity, 0);
              }
            }
            if (!hadFinger && !fingerDown && op != 7) {
              final startedTargets = <int>{};
              for (var i = 0; i < targets.length; i++) {
                if (targets[i].events
                    .skip(before[i])
                    .any((e) => e is DwellStarted || e is LinkStarted)) {
                  startedTargets.add(i);
                }
              }
              expect(
                startedTargets.length,
                lessThanOrEqualTo(1),
                reason: 'starts $startedTargets',
              );
            }
          }
          steps.add('settle');
          await tester.pump(const Duration(seconds: 2));
          expect(tester.binding.hasScheduledFrame, isFalse);
          if (fingerDown) await finger.cancel();
          await mouseGesture.removePointer();
          await tester.pumpWidget(page(const SizedBox()));
          await tester.pump();
          for (final target in targets) {
            final balance = <(Type, int), int>{};
            for (final e in target.events) {
              final (type, delta) = switch (e) {
                ApproachStarted() => (Approach, 1),
                ApproachEnded() => (Approach, -1),
                DwellStarted() => (Dwell, 1),
                DwellEnded() => (Dwell, -1),
                LinkStarted() => (Link, 1),
                LinkEnded() => (Link, -1),
                _ => (Object, 0),
              };
              if (delta != 0) {
                balance.update(
                  (type, e.device),
                  (v) => v + delta,
                  ifAbsent: () => delta,
                );
              }
            }
            expect(
              balance.values,
              everyElement(0),
              reason: 'target ${target.id}',
            );
            expect(target.controller.state.value.isHovered, isFalse);
          }
        } catch (error) {
          debugPrint(
            'seed $seed\n${steps.asMap().entries.map((e) => '${e.key}: ${e.value}').join('\n')}',
          );
          for (final t in targets) {
            debugPrint(
              'target ${t.id} recognizers ${t.recognizers.map((r) => r.runtimeType).toList()} events ${t.events.map((e) => '${e.runtimeType}:${e.device}').toList()}',
            );
          }
          rethrow;
        } finally {
          await tester.pumpWidget(page(const SizedBox()));
          await tester.pump();
          for (final t in targets) {
            t.controller.dispose();
          }
        }
      }
    });
  }
}
