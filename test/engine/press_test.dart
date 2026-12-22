import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../support/binding.dart';
import '../support/harness.dart';

Widget page(Widget child) => MaterialApp(home: Scaffold(body: child));

Widget tapTarget({
  required double reach,
  required VoidCallback onTap,
  required double width,
  required double height,
}) => HoverTarget(
  pressReach: reach,
  child: GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: SizedBox(width: width, height: height),
  ),
);

class DepthBinding extends HoverTestBinding {
  int hitDepth = 0;
  int maxHitDepth = 0;
  @override
  void hitTestInView(HitTestResult result, Offset position, int viewId) {
    hitDepth++;
    if (hitDepth > maxHitDepth) maxHitDepth = hitDepth;
    try {
      super.hitTestInView(result, position, viewId);
    } finally {
      hitDepth--;
    }
  }
}

class RecordingSplash extends InteractiveInkFeatureFactory {
  Offset? position;
  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    this.position = position;
    return InkSplash(
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      radius: radius,
      onRemoved: onRemoved,
    );
  }
}

void main() {
  final binding = DepthBinding();

  engineTest('A press reaches a target outside its parent bounds', (
    tester,
  ) async {
    var taps = 0;
    final probe = Recorder();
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
    hover(at);
    expect(probe.enterExit, [
      'enter',
    ], reason: 'engine hover works outside the parent');
    await tester.tapAt(at);
    expect(taps, 1, reason: 'the target is outside the parent');
  });

  Widget scene(Widget child) => MaterialApp(
    home: Material(
      child: Align(alignment: Alignment.topLeft, child: child),
    ),
  );

  engineTest('touch reaches child painted beyond Stack', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 50,
          height: 50,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 65,
                top: 0,
                child: tapTarget(
                  reach: 10,
                  onTap: () => taps++,
                  width: 30,
                  height: 30,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(75, 15));
    expect(taps, 1);
  });

  engineTest('touch reach preserves actual tap-up positions', (tester) async {
    TapUpDetails? up;
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            pressReach: 20,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => up = d,
              child: const SizedBox(width: 30, height: 30),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(45, 60));
    expect(up, isNotNull);
    expect(up!.globalPosition, const Offset(45, 60));
    expect(up!.localPosition, const Offset(-5, 10));
  });

  engineTest('mouse region receives hover in reach', (tester) async {
    var enters = 0;
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            pressReach: 20,
            child: MouseRegion(
              onEnter: (_) => enters++,
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: const SizedBox(width: 30, height: 30),
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(0, 0));
    await mouse.moveTo(const Offset(45, 60));
    await tester.pump();
    expect(enters, 1);
    expect(
      binding.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
    await mouse.removePointer();
  });

  engineTest('wheel follows original path while touch reach works', (
    tester,
  ) async {
    var taps = 0;
    var signals = 0;
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            pressReach: 20,
            child: Listener(
              onPointerSignal: (_) => signals++,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 30, height: 30),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(45, 60));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(45, 60));
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(45, 60),
        scrollDelta: Offset(0, 20),
        kind: PointerDeviceKind.mouse,
      ),
    );
    expect(taps, 1);
    expect(signals, 0);
    await mouse.removePointer();
  });
  engineTest('nearest overlapping reach wins consistently', (tester) async {
    final taps = <int>[];
    Widget target(int n) => HoverTarget(
      pressReach: 25,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => taps.add(n),
        child: const SizedBox(width: 20, height: 20),
      ),
    );
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 200,
          height: 120,
          child: Stack(
            children: [
              Positioned(left: 40, top: 40, child: target(1)),
              Positioned(left: 90, top: 40, child: target(2)),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(72, 50));
    await tester.tapAt(const Offset(72, 50));
    expect(taps, [1, 1]);
  });

  engineTest('sibling gesture control keeps direct hit', (tester) async {
    var targetTaps = 0;
    var siblingTaps = 0;
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 200,
          height: 120,
          child: Stack(
            children: [
              Positioned(
                left: 50,
                top: 50,
                child: tapTarget(
                  reach: 30,
                  onTap: () => targetTaps++,
                  width: 20,
                  height: 20,
                ),
              ),
              Positioned(
                left: 25,
                top: 50,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => siblingTaps++,
                  child: const SizedBox(width: 20, height: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(75, 60));
    await tester.tapAt(const Offset(35, 60));
    expect(targetTaps, 1);
    expect(siblingTaps, 1);
  });

  engineTest('tap cancel and drag from reach', (tester) async {
    var taps = 0;
    var cancels = 0;
    var drags = 0;
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            pressReach: 20,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              onTapCancel: () => cancels++,
              onHorizontalDragUpdate: (_) => drags++,
              child: const SizedBox(width: 30, height: 30),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(45, 60));
    await tester.pump(const Duration(milliseconds: 150));
    await gesture.moveBy(const Offset(50, 0));
    await gesture.moveBy(const Offset(20, 0));
    await gesture.up();
    expect(taps, 0);
    expect(cancels, 1);
    expect(drags, greaterThan(0));
  });

  engineTest('scaled and rotated target gets reach with local coordinates', (
    tester,
  ) async {
    TapUpDetails? up;
    final key = GlobalKey();
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(100),
          child: Transform.rotate(
            angle: 0.4,
            child: Transform.scale(
              scale: 1.5,
              child: HoverTarget(
                key: key,
                pressReach: 20,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => up = d,
                  child: const SizedBox(width: 30, height: 30),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    final point = box.localToGlobal(const Offset(-5, 15));
    await tester.tapAt(point);
    expect(up, isNotNull);
    expect(up!.localPosition.dx, closeTo(-5, 0.001));
    expect(up!.localPosition.dy, closeTo(15, 0.001));
  });
  engineTest('modal barrier prevents reach tap after it was reachable', (
    tester,
  ) async {
    var taps = 0;
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(50),
              child: tapTarget(
                reach: 20,
                onTap: () => taps++,
                width: 30,
                height: 30,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
    showDialog<void>(
      context: navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Dialog')),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
  });

  engineTest('clip blocks out-of-bounds target while another reach works', (
    tester,
  ) async {
    var clippedTaps = 0;
    var visibleTaps = 0;
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 300,
          height: 200,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                child: ClipRect(
                  child: SizedBox(
                    width: 50,
                    height: 50,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 70,
                          child: tapTarget(
                            reach: 20,
                            onTap: () => clippedTaps++,
                            width: 20,
                            height: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 150,
                top: 50,
                child: tapTarget(
                  reach: 20,
                  onTap: () => visibleTaps++,
                  width: 20,
                  height: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(145, 60));
    await tester.tapAt(const Offset(75, 10));
    expect(visibleTaps, 1);
    expect(clippedTaps, 0);
  });

  engineTest('FilledButton responds to an extended touch', (tester) async {
    var taps = 0;
    final key = GlobalKey();
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            key: key,
            pressReach: 20,
            child: FilledButton(
              onPressed: () => taps++,
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    await tester.tapAt(box.localToGlobal(Offset(-5, box.size.height / 2)));
    expect(taps, 1);
  });
  engineTest('InkWell splash uses pointer location in reach', (tester) async {
    final factory = RecordingSplash();
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            pressReach: 20,
            child: InkWell(
              splashFactory: factory,
              onTap: () {},
              child: const SizedBox(width: 30, height: 30),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(45, 60));
    await tester.pump();
    expect(factory.position, const Offset(-5, 10));
    await gesture.up();
  });

  engineTest('scroll viewport clip excludes scrolled-out target', (
    tester,
  ) async {
    final scroll = ScrollController();
    var taps = 0;
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 150,
          height: 80,
          child: ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 40),
              Align(
                alignment: Alignment.centerLeft,
                child: tapTarget(
                  reach: 20,
                  onTap: () => taps++,
                  width: 30,
                  height: 30,
                ),
              ),
              const SizedBox(height: 300),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(35, 50));
    expect(taps, 1);
    scroll.jumpTo(100);
    await tester.pump();
    await tester.tapAt(const Offset(10, 5));
    expect(taps, 1);
  });
  engineTest('noninteractive listener below target does not block reach', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 150,
          height: 150,
          child: Stack(
            children: [
              const Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox.expand(),
                ),
              ),
              Positioned(
                left: 50,
                top: 50,
                child: tapTarget(
                  reach: 20,
                  onTap: () => taps++,
                  width: 30,
                  height: 30,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
  });
  engineTest('non-dismissible modal barrier blocks extended hit', (
    tester,
  ) async {
    var taps = 0;
    Widget build(bool covered) => scene(
      SizedBox(
        width: 150,
        height: 150,
        child: Stack(
          children: [
            Positioned(
              left: 50,
              top: 50,
              child: tapTarget(
                reach: 20,
                onTap: () => taps++,
                width: 30,
                height: 30,
              ),
            ),
            if (covered)
              const Positioned.fill(
                child: ModalBarrier(dismissible: false, color: Colors.black26),
              ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(build(false));
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
    await tester.pumpWidget(build(true));
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
  });
  engineTest('text field selection survives extension hit testing', (
    tester,
  ) async {
    var taps = 0;
    final controller = TextEditingController(text: 'hello world');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 400,
          height: 200,
          child: Column(
            children: [
              TextField(controller: controller),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 50),
                  child: tapTarget(
                    reach: 20,
                    onTap: () => taps++,
                    width: 30,
                    height: 30,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(45, 70));
    expect(taps, 1);
    await tester.tapAt(const Offset(20, 28));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(20, 28));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.selection.isCollapsed, isFalse);
  });
  engineTest('semantics and hit-test call depth', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      scene(
        Padding(
          padding: const EdgeInsets.all(50),
          child: HoverTarget(
            pressReach: 20,
            child: Semantics(
              label: 'test button',
              button: true,
              onTap: () {},
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 30, height: 30),
              ),
            ),
          ),
        ),
      ),
    );
    final node = tester.getSemantics(find.bySemanticsLabel('test button'));
    final beforeRect = node.rect;
    final beforeActions = node.getSemanticsData().actions;
    binding.maxHitDepth = 0;
    await tester.tapAt(const Offset(45, 60));
    await tester.pump();
    expect(taps, 1);
    expect(binding.maxHitDepth, 1);
    expect(node.rect, beforeRect);
    expect(node.getSemanticsData().actions, beforeActions);
    handle.dispose();
  });
  engineTest(
    'outside-parent direct point reaches the child under the pointer',
    (tester) async {
      var selected = '';
      Widget item(String name) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => selected = name,
        child: const SizedBox(width: 40, height: 30),
      );
      await tester.pumpWidget(
        scene(
          SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 50,
                  child: HoverTarget(
                    pressReach: 0,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [item('left'), item('right')],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(60, 10));
      expect(selected, 'left');
    },
  );
  engineTest('opaque overlay entry above target blocks extended hit', (
    tester,
  ) async {
    var taps = 0;
    final overlayKey = GlobalKey<OverlayState>();
    final lower = OverlayEntry(
      builder: (_) => Positioned(
        left: 50,
        top: 50,
        child: tapTarget(reach: 20, onTap: () => taps++, width: 30, height: 30),
      ),
    );
    final upper = OverlayEntry(
      builder: (_) =>
          const Positioned.fill(child: ColoredBox(color: Colors.black)),
    );
    await tester.pumpWidget(
      scene(
        SizedBox(
          width: 150,
          height: 150,
          child: Overlay(key: overlayKey, initialEntries: [lower]),
        ),
      ),
    );
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
    overlayKey.currentState!.insert(upper);
    await tester.pump();
    await tester.tapAt(const Offset(45, 60));
    expect(taps, 1);
  });

  Widget reachScene(Widget Function(Widget target) wrap, VoidCallback onTap) =>
      MaterialApp(
        home: Scaffold(
          body: wrap(
            HoverTarget(
              pressReach: 20,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
          ),
        ),
      );

  engineTest('opaque box blocks only from above', (tester) async {
    for (final above in [true, false]) {
      var taps = 0;
      const box = Positioned(
        left: 0,
        top: 0,
        width: 300,
        height: 300,
        child: ColoredBox(color: Colors.red),
      );
      await tester.pumpWidget(
        reachScene(
          (t) => Stack(
            children: [
              if (!above) box,
              Positioned(left: 100, top: 100, child: t),
              if (above) box,
            ],
          ),
          () => taps++,
        ),
      );
      await tester.tapAt(const Offset(90, 120));
      expect(taps, above ? 0 : 1, reason: 'above: $above');
    }
  });
  engineTest('translucent listener above does not block', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      reachScene(
        (t) => Stack(
          children: [
            Positioned(left: 100, top: 100, child: t),
            const Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                child: SizedBox.expand(),
              ),
            ),
          ],
        ),
        () => taps++,
      ),
    );
    await tester.tapAt(const Offset(90, 120));
    expect(taps, 1);
  });
  engineTest('pushed route blocks the target', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      reachScene(
        (t) => Stack(children: [Positioned(left: 100, top: 100, child: t)]),
        () => taps++,
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: SizedBox.expand()),
          ),
        );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(90, 120));
    expect(taps, 0);
  });

  engineTest('outside child drag reaches parent', (tester) async {
    var pans = 0, taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: GestureDetector(
            onPanStart: (_) => pans++,
            child: ColoredBox(
              color: Colors.blue,
              child: SizedBox(
                width: 100,
                height: 100,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 140,
                      top: 0,
                      child: tapTarget(
                        reach: 0,
                        onTap: () => taps++,
                        width: 40,
                        height: 40,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    const at = Offset(350 + 160, 250 + 20);
    await tester.tapAt(at);
    await tester.dragFrom(at, const Offset(60, 0));
    expect((taps, pans), (1, 1));
  });
  engineTest('pointer blockers stop an extended press', (tester) async {
    for (final wrap in <Widget Function(Widget)>[
      (c) => IgnorePointer(child: c),
      (c) => AbsorbPointer(child: c),
    ]) {
      var taps = 0;
      await tester.pumpWidget(
        reachScene(
          (t) => Stack(
            children: [Positioned(left: 100, top: 100, child: wrap(t))],
          ),
          () => taps++,
        ),
      );
      await tester.tapAt(const Offset(90, 120));
      expect(taps, 0);
    }
  });
  engineTest('icon wins near it and card wins farther away', (tester) async {
    var icon = 0;
    var card = 0;
    final key = GlobalKey();
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            child: GestureDetector(
              onTap: () => card++,
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: 200,
                height: 100,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 40),
                    child: HoverTarget(
                      key: key,
                      pressReach: 15,
                      child: GestureDetector(
                        onTap: () => icon++,
                        behavior: HitTestBehavior.opaque,
                        child: const SizedBox(width: 24, height: 24),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    await tester.tapAt(box.localToGlobal(const Offset(-5, 12)));
    expect((icon, card), (1, 0));
    await tester.tapAt(box.localToGlobal(const Offset(100, 12)));
    expect((icon, card), (1, 1));
  });

  for (final kind in ['slider', 'text field', 'link', 'button']) {
    engineTest('direct $kind keeps the press', (tester) async {
      var targetTaps = 0;
      var controlTaps = 0;
      final focus = FocusNode();
      final link = TapGestureRecognizer()..onTap = () => controlTaps++;
      addTearDown(focus.dispose);
      addTearDown(link.dispose);
      final control = switch (kind) {
        'slider' => Slider(value: 0, onChanged: (_) => controlTaps++),
        'text field' => TextField(focusNode: focus),
        'link' => Align(
          alignment: Alignment.centerRight,
          child: RichText(
            text: TextSpan(
              text: 'A link',
              recognizer: link,
              style: const TextStyle(fontSize: 20, color: Colors.black),
            ),
          ),
        ),
        _ => TextButton(
          onPressed: () => controlTaps++,
          child: const Text('Button'),
        ),
      };
      final controlKey = GlobalKey();
      await tester.pumpWidget(
        page(
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  key: controlKey,
                  width: 150,
                  height: 50,
                  child: control,
                ),
                tapTarget(
                  reach: 30,
                  onTap: () => targetTaps++,
                  width: 30,
                  height: 50,
                ),
              ],
            ),
          ),
        ),
      );
      final box = controlKey.currentContext!.findRenderObject()! as RenderBox;
      final point = kind == 'link'
          ? tester.getRect(find.byType(RichText).last).centerRight -
                const Offset(5, 0)
          : box.localToGlobal(const Offset(140, 25));
      await tester.tapAt(point);
      await tester.pump();
      expect(targetTaps, 0);
      if (kind == 'text field') {
        expect(focus.hasFocus, isTrue);
      } else {
        expect(controlTaps, greaterThan(0));
      }
    });
  }

  engineTest('normal custom hit entry keeps its type', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      page(
        Stack(
          children: [
            const Positioned.fill(child: EntryWidget()),
            Positioned(
              left: 100,
              top: 100,
              child: tapTarget(
                reach: 20,
                onTap: () => taps++,
                width: 30,
                height: 30,
              ),
            ),
          ],
        ),
      ),
    );
    final result = HitTestResult();
    tester.binding.hitTestInView(
      result,
      const Offset(95, 110),
      tester.view.viewId,
    );
    expect(result.path.whereType<SpecialEntry>(), hasLength(1));
    await tester.tapAt(const Offset(95, 110));
    expect(taps, 1);
  });

  for (final transformed in [false, true]) {
    engineTest(
      transformed
          ? 'hover and tap agree after transform'
          : 'hover and tap agree',
      (tester) async {
        final key = GlobalKey();
        final probe = Recorder();
        var taps = 0;
        Widget target = HoverTarget(
          key: key,
          pressReach: 12,
          recognizers: [probe],
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(width: 40, height: 40),
          ),
        );
        if (transformed) {
          target = Transform.rotate(
            angle: 0.4,
            child: Transform.scale(scale: 1.5, child: target),
          );
        }
        await tester.pumpWidget(page(Center(child: target)));
        final box = key.currentContext!.findRenderObject()! as RenderBox;
        final mismatches = <String>[];
        var enteredCount = 0;
        var missedCount = 0;
        var extendedCount = 0;
        for (final x in [
          -18.0,
          -10.0,
          -2.0,
          5.0,
          20.0,
          39.0,
          45.0,
          50.0,
          58.0,
        ]) {
          for (final y in [
            -18.0,
            -10.0,
            -2.0,
            5.0,
            20.0,
            39.0,
            45.0,
            50.0,
            58.0,
          ]) {
            hover(const Offset(10, 10));
            probe.events.clear();
            final point = box.localToGlobal(Offset(x, y));
            hover(point);
            final entered = probe.events.contains('enter');
            if (entered) {
              enteredCount++;
              if (x < 0 || x >= 40 || y < 0 || y >= 40) extendedCount++;
            } else {
              missedCount++;
            }
            final before = taps;
            await tester.tapAt(point);
            if (entered != (taps > before)) {
              mismatches.add('($x, $y): enter=$entered tap=${taps > before}');
            }
          }
        }
        expect(mismatches, isEmpty);
        expect(enteredCount, greaterThan(0));
        expect(missedCount, greaterThan(0));
        expect(extendedCount, greaterThan(0));
      },
    );
  }

  engineTest('an area with a normal cursor does not block', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      page(
        Stack(
          children: [
            const Positioned.fill(
              child: MouseRegion(cursor: SystemMouseCursors.basic),
            ),
            Positioned(
              left: 100,
              top: 100,
              child: tapTarget(
                reach: 20,
                onTap: () => taps++,
                width: 40,
                height: 40,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tapAt(const Offset(90, 120));
    expect(taps, 1);
  });

  engineTest('a press beside a round target reaches it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      page(
        Center(
          child: HoverTarget(
            pressReach: 10,
            child: ClipOval(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
          ),
        ),
      ),
    );
    // Beside the corner of the box, where the oval has nothing.
    await tester.tapAt(const Offset(377, 277));
    expect(taps, 1);
  });

  engineTest('the top one of two equal targets wins', (tester) async {
    final taps = <String>[];
    Widget box(String name) => tapTarget(
      reach: 10,
      onTap: () => taps.add(name),
      width: 40,
      height: 40,
    );
    await tester.pumpWidget(
      page(Center(child: Stack(children: [box('low'), box('high')]))),
    );
    await tester.tapAt(const Offset(375, 300));
    expect(taps, ['high']);
  });

  engineTest('a press outside a rotated parent reaches the child', (
    tester,
  ) async {
    var taps = 0;
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform.rotate(
            angle: 0.785,
            child: SizedBox(
              width: 300,
              height: 300,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: -40,
                    top: 130,
                    child: HoverTarget(
                      key: key,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => taps++,
                        child: const SizedBox(width: 40, height: 40),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    await tester.tapAt(box.localToGlobal(const Offset(20, 20)));
    expect(taps, 1);
  });

  engineTest('a hit test during a build uses no positions', (tester) async {
    HitTestResult? path;
    Widget build({required bool look}) => page(
      Builder(
        builder: (context) {
          if (look) {
            path = HitTestResult();
            tester.binding.hitTestInView(
              path!,
              const Offset(375, 300),
              tester.view.viewId,
            );
          }
          return Center(
            child: tapTarget(reach: 10, onTap: () {}, width: 40, height: 40),
          );
        },
      ),
    );
    await tester.pumpWidget(build(look: false));
    await tester.pumpWidget(build(look: true));
    bool hasListener(HitTestResult path) => path.path.any(
      (e) => identical(
        e.target,
        tester.renderObject(
          find.descendant(
            of: find.byType(HoverTarget),
            matching: find.byType(Listener),
          ),
        ),
      ),
    );
    expect(hasListener(path!), isFalse);
    path = HitTestResult();
    tester.binding.hitTestInView(
      path!,
      const Offset(375, 300),
      tester.view.viewId,
    );
    expect(hasListener(path!), isTrue);
  });
}

class SpecialEntry extends BoxHitTestEntry {
  SpecialEntry(super.target, super.localPosition);
}

class EntryWidget extends SingleChildRenderObjectWidget {
  const EntryWidget({super.key});
  @override
  RenderObject createRenderObject(BuildContext context) => EntryBox();
}

class EntryBox extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    result.add(SpecialEntry(this, position));
    return true;
  }
}
