import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/engine_test.dart';

Widget page(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  engineTest('A dialog blocks targets under it', (tester) async {
    final probe = Recorder();
    late BuildContext context;
    await tester.pumpWidget(
      page(
        Builder(
          builder: (value) {
            context = value;
            return Center(
              child: HoverTarget(
                recognizers: [probe],
                child: const SizedBox(width: 100, height: 40),
              ),
            );
          },
        ),
      ),
    );
    showDialog<void>(
      context: context,
      builder: (_) => const Center(
        child: Material(child: SizedBox(width: 400, height: 300)),
      ),
    );
    await tester.pumpAndSettle();
    hover(const Offset(400, 300));
    expect(probe.events, isEmpty, reason: 'pointer is on the dialog');
  });

  engineTest('List items outside the viewport cannot be hovered', (
    tester,
  ) async {
    final probes = List.generate(40, (_) => Recorder());
    await tester.pumpWidget(
      page(
        Column(
          children: [
            SizedBox(
              height: 300,
              child: ListView.builder(
                itemCount: 40,
                itemBuilder: (_, i) => HoverTarget(
                  recognizers: [probes[i]],
                  child: const SizedBox(height: 50),
                ),
              ),
            ),
            const Expanded(
              child: ColoredBox(color: Colors.white, child: SizedBox.expand()),
            ),
          ],
        ),
      ),
    );
    hover(const Offset(400, 420));
    expect([
      for (var i = 0; i < 40; i++)
        if (probes[i].events.isNotEmpty) i,
    ], isEmpty);
  });

  engineTest('A rotated target uses its real shape', (tester) async {
    final probe = Recorder();
    await tester.pumpWidget(
      page(
        Center(
          child: Transform.rotate(
            angle: 0.7853981633974483,
            child: HoverTarget(
              recognizers: [probe],
              child: const SizedBox(width: 200, height: 20),
            ),
          ),
        ),
      ),
    );
    hover(const Offset(460, 240));
    expect(probe.events, isEmpty);
  });

  engineTest('The top sibling wins over the smaller sibling', (tester) async {
    final small = Recorder();
    final big = Recorder();
    await tester.pumpWidget(
      page(
        Stack(
          children: [
            Positioned(
              left: 100,
              top: 100,
              child: HoverTarget(
                recognizers: [small],
                debugName: 'small, below',
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
            Positioned(
              left: 50,
              top: 50,
              child: HoverTarget(
                recognizers: [big],
                debugName: 'big, on top',
                child: const ColoredBox(
                  color: Colors.red,
                  child: SizedBox(width: 200, height: 200),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    hover(const Offset(120, 120));
    expect(
      big.entry!.covered,
      isFalse,
      reason: 'the big opaque sibling is on top',
    );
  });

  engineTest('after a scroll, the right list item is found', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final items = List.generate(100, (_) => Recorder());
    await tester.pumpWidget(
      page(
        ListView.builder(
          controller: controller,
          itemExtent: 50,
          itemCount: 100,
          itemBuilder: (_, i) => HoverTarget(
            recognizers: [items[i]],
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    hover(const Offset(400, 125));
    expect(items[2].events, ['enter', 'sample']);
    controller.jumpTo(100);
    await tester.pump();
    hover(const Offset(400, 126));
    expect(items[2].events, ['enter', 'sample', 'exit']);
    expect(items[4].events, ['enter', 'sample']);
    expect(items[4].samples.single.local, const Offset(400, 26));
  });

  engineTest('a captured target gets its own place far outside', (
    tester,
  ) async {
    final r = Recorder();
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            recognizers: [r],
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    hover(const Offset(400, 300));
    HoverEngine.instance.capture(r.entry!);
    hover(const Offset(10, 590));
    expect(r.samples.last.local, const Offset(-340, 310));
    HoverEngine.instance.release(r.entry!);
  });
}
