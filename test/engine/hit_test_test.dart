import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/harness.dart';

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

  engineTest('Something see-through does not cover a target', (tester) async {
    Future<List<String>> eventsUnder(Widget top) async {
      final probe = Recorder();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              Positioned.fill(
                child: HoverTarget(
                  recognizers: [probe],
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned.fill(child: top),
            ],
          ),
        ),
      );
      hover(const Offset(20, 20));
      return probe.events;
    }

    const box = ColoredBox(color: Colors.blue);
    expect(await eventsUnder(const MouseRegion(child: box)), isEmpty);
    expect(
      await eventsUnder(const MouseRegion(opaque: false, child: box)),
      contains('sample'),
      reason: 'also not covered by the content of the region',
    );
    expect(
      await eventsUnder(const Listener(behavior: HitTestBehavior.translucent)),
      contains('sample'),
      reason: 'a translucent listener lets the pointer through',
    );
  });

  engineTest('A custom render object can let the pointer through', (
    tester,
  ) async {
    final probe = Recorder();
    const box = ColoredBox(color: Colors.blue);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            HoverTarget(recognizers: [probe], child: box),
            const _LetThrough(child: box),
          ],
        ),
      ),
    );
    hover(const Offset(20, 20));
    expect(probe.events, contains('enter'));
  });

  engineTest('A Flow decides its own paint order', (tester) async {
    final first = Recorder();
    final second = Recorder();
    Widget box(Recorder probe) => HoverTarget(
      recognizers: [probe],
      child: const ColoredBox(
        color: Colors.blue,
        child: SizedBox(width: 100, height: 100),
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Flow(
          delegate: _LastChildFirst(),
          children: [box(first), box(second)],
        ),
      ),
    );
    hover(const Offset(20, 20));
    expect(first.events, contains('enter'), reason: 'it is painted last');
    expect(second.events, isEmpty);
  });

  engineTest('A target that moves to another parent can enter again', (
    tester,
  ) async {
    final key = GlobalKey();
    final probe = Recorder();
    Widget scene({required bool right}) {
      final target = HoverTarget(
        key: key,
        recognizers: [probe],
        child: const SizedBox(width: 100, height: 100),
      );
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned(left: 0, child: right ? const SizedBox() : target),
            Positioned(left: 300, child: right ? target : const SizedBox()),
          ],
        ),
      );
    }

    await tester.pumpWidget(scene(right: false));
    hover(const Offset(20, 20));
    await tester.pumpWidget(scene(right: true));
    hover(const Offset(320, 20));
    expect(probe.events.where((e) => e == 'enter'), hasLength(2));
  });
}

class _LastChildFirst extends FlowDelegate {
  @override
  void paintChildren(FlowPaintingContext context) {
    for (var i = context.childCount - 1; i >= 0; i--) {
      context.paintChild(i);
    }
  }

  @override
  bool shouldRepaint(_LastChildFirst oldDelegate) => false;
}

class _LetThrough extends SingleChildRenderObjectWidget {
  const _LetThrough({super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLetThrough();
}

class _RenderLetThrough extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    super.hitTest(result, position: position);
    return false;
  }
}
