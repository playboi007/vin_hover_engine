// Test recognizers remember what happened.
// ignore_for_file: must_be_immutable

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/harness.dart';

class Thrower extends Recorder {
  @override
  void onSample(HoverContext c) => throw StateError('recognizer bug');
}

/// Writes to a list that several recorders share.
class Named extends Recorder {
  Named(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  void onEnter(HoverContext c) => log.add('enter $name');
  @override
  void onExit(HoverContext c) => log.add('exit $name');
}

Widget page(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  engineTest('A still pointer sees content that scrolls under it', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final probes = List.generate(40, (_) => Recorder());
    await tester.pumpWidget(
      page(
        ListView.builder(
          controller: controller,
          itemExtent: 100,
          itemCount: 40,
          itemBuilder: (_, i) => HoverTarget(
            recognizers: [probes[i]],
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    hover(const Offset(400, 50));
    expect(probes[0].enterExit, ['enter']);
    controller.jumpTo(100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(probes[1].enterExit, [
      'enter',
    ], reason: 'item 1 is now under the pointer');
  });

  engineTest('Removing a hovered target sends an exit', (tester) async {
    final probe = Recorder();
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            recognizers: [probe],
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    hover(const Offset(400, 300));
    await tester.pumpWidget(page(const SizedBox()));
    expect(probe.enterExit, ['enter', 'exit']);
  });

  engineTest('A recognizer exception stays in that recognizer', (tester) async {
    final other = Recorder();
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            recognizers: [Thrower(), other],
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    expect(() => hover(const Offset(400, 300)), returnsNormally);
    expect(tester.takeException(), isStateError);
    expect(other.events, contains('sample'), reason: 'the others continue');
  });

  engineTest('Disabling a target under a still pointer sends an exit', (
    tester,
  ) async {
    final card = Recorder();
    final button = Recorder();
    Widget scene({required bool enabled}) => page(
      Center(
        child: HoverTarget(
          recognizers: [card],
          child: SizedBox(
            width: 200,
            height: 200,
            child: Center(
              child: HoverEnabled(
                enabled: enabled,
                child: HoverTarget(
                  recognizers: [button],
                  child: const SizedBox(width: 50, height: 50),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(scene(enabled: true));
    hover(tester.getCenter(find.byType(HoverTarget).last));
    expect(card.isTop, isFalse);
    await tester.pumpWidget(scene(enabled: false));
    await tester.pump(const Duration(milliseconds: 16));
    expect(button.enterExit, ['enter', 'exit']);
    expect(card.isTop, isTrue);
  });

  engineTest('Enter goes from outside in, exit from inside out', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            recognizers: [Named('card', log)],
            child: SizedBox(
              width: 200,
              height: 200,
              child: Center(
                child: HoverTarget(
                  recognizers: [Named('button', log)],
                  child: const SizedBox(width: 50, height: 50),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    hover(const Offset(400, 300));
    hover(const Offset(10, 10));
    expect(log, ['enter card', 'enter button', 'exit button', 'exit card']);
  });
}
