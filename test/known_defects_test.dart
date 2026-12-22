import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

class Probe extends HoverRecognizer {
  final log = <String>[];

  @override
  void onEnter(HoverContext context) => log.add('enter');

  @override
  void onExit(HoverContext context) => log.add('exit');

  @override
  void onButton(PointerEvent event, HoverContext context) =>
      log.add(event is PointerDownEvent ? 'down' : 'up');
}

class Thrower extends HoverRecognizer {
  @override
  void onSample(HoverContext context) => throw StateError('recognizer bug');
}

var timestamp = 0;

void feed(Offset position) {
  timestamp += 8;
  HoverEngine.instance.ingest(
    PointerHoverEvent(
      position: position,
      timeStamp: Duration(milliseconds: timestamp),
      kind: PointerDeviceKind.mouse,
    ),
  );
}

Widget page(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUp(() {
    final engine = HoverEngine.instance;
    final oldClock = engine.clock;
    final oldBindingTapActive = engine.bindingTapActive;
    final oldExclusiveDevice = engine.exclusiveDevice;
    engine.bindingTapActive = true;
    engine.exclusiveDevice = null;
    engine.clock = () => 0;
    engine.ingest(const PointerRemovedEvent(kind: PointerDeviceKind.mouse));
    timestamp = 0;
    addTearDown(() {
      engine.exclusiveDevice = null;
      engine.ingest(const PointerRemovedEvent(kind: PointerDeviceKind.mouse));
      engine.clock = oldClock;
      engine.bindingTapActive = oldBindingTapActive;
      engine.exclusiveDevice = oldExclusiveDevice;
    });
  });

  testWidgets('A still pointer sees content that scrolls under it', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final probes = List.generate(40, (_) => Probe());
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
    feed(const Offset(400, 50));
    expect(probes[0].log, ['enter']);
    controller.jumpTo(100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(probes[1].log, ['enter'], reason: 'item 1 is now under the pointer');
  }, tags: 'known_defect');

  testWidgets('Removing a hovered target sends an exit', (tester) async {
    final probe = Probe();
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
    feed(const Offset(400, 300));
    await tester.pumpWidget(page(const SizedBox()));
    expect(probe.log, ['enter', 'exit']);
  }, tags: 'known_defect');

  testWidgets('A recognizer exception stays in that recognizer', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            recognizers: [Thrower()],
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    expect(() => feed(const Offset(400, 300)), returnsNormally);
  }, tags: 'known_defect');

  testWidgets('A press reaches a target outside its parent bounds', (
    tester,
  ) async {
    var taps = 0;
    final probe = Probe();
    await tester.pumpWidget(
      page(
        Center(
          child: SizedBox(
            width: 100,
            height: 100,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 140,
                  top: 0,
                  child: HoverTarget(
                    recognizers: [probe],
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                      child: const SizedBox(width: 50, height: 50),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const at = Offset(515, 275);
    feed(at);
    expect(probe.log, [
      'enter',
    ], reason: 'engine hover works outside the parent');
    await tester.tapAt(at);
    expect(taps, 1, reason: 'the target is outside the parent');
  }, tags: 'known_defect');

  testWidgets('Disabling a target under a still pointer sends an exit', (
    tester,
  ) async {
    final card = Probe();
    final button = Probe();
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
    feed(tester.getCenter(find.byType(HoverTarget).last));
    expect(card.entry!.covered, isTrue);
    await tester.pumpWidget(scene(enabled: false));
    await tester.pump(const Duration(milliseconds: 16));
    expect(button.log, ['enter', 'exit']);
    expect(card.entry!.covered, isFalse);
  }, tags: 'known_defect');
}
