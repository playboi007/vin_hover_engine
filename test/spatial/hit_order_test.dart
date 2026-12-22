import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/spatial/hit_order.dart';

const seeds = int.fromEnvironment('SEEDS', defaultValue: 50);

void main() {
  testWidgets('stack order agrees with Flutter hit test', (tester) async {
    const a = Key('a');
    const b = Key('b');
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(key: a, color: Colors.red),
            ),
            Positioned.fill(
              child: ColoredBox(key: b, color: Colors.blue),
            ),
          ],
        ),
      ),
    );
    final lower = tester.renderObject(find.byKey(a));
    final upper = tester.renderObject(find.byKey(b));
    final result = HitTestResult();
    tester.binding.hitTestInView(
      result,
      const Offset(20, 20),
      tester.view.viewId,
    );
    expect(result.path.any((entry) => identical(entry.target, upper)), isTrue);
    expect(result.path.any((entry) => identical(entry.target, lower)), isFalse);
    expect(isAbove(upper, lower), isTrue);
    expect(isAbove(lower, upper), isFalse);
    expect(isAbove(upper, upper), isFalse);
    expect(
      isBlocked(lower, result, direct: true, isTarget: (_) => false),
      isTrue,
    );
  });

  testWidgets('random stack order follows child list', (tester) async {
    for (var seed = 0; seed < seeds; seed++) {
      final random = Random(seed);
      final keys = List.generate(12, (i) => ValueKey(i));
      final shuffled = [...keys]..shuffle(random);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [for (final key in shuffled) SizedBox(key: key)],
          ),
        ),
      );
      for (var n = 0; n < 20; n++) {
        final a = random.nextInt(keys.length);
        final b = random.nextInt(keys.length);
        expect(
          isAbove(
            tester.renderObject(find.byKey(keys[a])),
            tester.renderObject(find.byKey(keys[b])),
          ),
          shuffled.indexOf(keys[a]) > shuffled.indexOf(keys[b]),
          reason: 'seed $seed, a $a, b $b',
        );
      }
    }
  });

  testWidgets('extended hits yield to interactive entries below', (
    tester,
  ) async {
    const lowerKey = Key('lower');
    const upperKey = Key('upper');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Listener(
              key: lowerKey,
              onPointerDown: (_) {},
              child: const SizedBox.expand(),
            ),
            const Positioned.fill(
              child: ColoredBox(key: upperKey, color: Colors.blue),
            ),
          ],
        ),
      ),
    );
    final lower = tester.renderObject(find.byKey(lowerKey));
    final upper = tester.renderObject(find.byKey(upperKey));
    final path = HitTestResult()..add(HitTestEntry(lower));
    expect(
      isBlocked(upper, path, direct: true, isTarget: (_) => false),
      isFalse,
    );
    expect(
      isBlocked(upper, path, direct: false, isTarget: (_) => false),
      isTrue,
    );
    expect(
      isBlocked(
        upper,
        path,
        direct: false,
        isTarget: (node) => identical(node, lower),
      ),
      isTrue,
    );
  });

  testWidgets('ancestors and descendants do not block', (tester) async {
    const outer = Key('outer');
    const inner = Key('inner');
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          key: outer,
          child: SizedBox(key: inner),
        ),
      ),
    );
    final a = tester.renderObject(find.byKey(outer));
    final b = tester.renderObject(find.byKey(inner));
    expect(isAbove(b, a), isTrue);
    expect(isAbove(a, b), isFalse);
    expect(
      isBlocked(
        a,
        HitTestResult()..add(HitTestEntry(b)),
        direct: false,
        isTarget: (_) => true,
      ),
      isFalse,
    );
    expect(
      isBlocked(
        b,
        HitTestResult()..add(HitTestEntry(a)),
        direct: false,
        isTarget: (_) => true,
      ),
      isFalse,
    );
  });
  testWidgets('pinned header order agrees with Flutter hit test', (
    tester,
  ) async {
    const headerKey = Key('header');
    const listKey = Key('list');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              const SliverAppBar(
                pinned: true,
                title: ColoredBox(
                  key: headerKey,
                  color: Colors.red,
                  child: SizedBox(width: 80, height: 30),
                ),
              ),
              SliverList(
                delegate: SliverChildListDelegate([
                  const ColoredBox(
                    key: listKey,
                    color: Colors.blue,
                    child: SizedBox(height: 1000),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();
    final header = tester.renderObject(find.byKey(headerKey));
    final list = tester.renderObject(find.byKey(listKey));
    final point = tester.getCenter(find.byKey(headerKey));
    final path = HitTestResult();
    tester.binding.hitTestInView(path, point, tester.view.viewId);
    expect(path.path.any((entry) => identical(entry.target, header)), isTrue);
    expect(path.path.any((entry) => identical(entry.target, list)), isFalse);
    expect(isAbove(header, list), isTrue);
    expect(isAbove(list, header), isFalse);
  });

  testWidgets('ignoring overlay is absent from Flutter hit test', (
    tester,
  ) async {
    const bottomKey = Key('bottom');
    const overlayKey = Key('overlay');
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(key: bottomKey, color: Colors.red),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(key: overlayKey, color: Colors.blue),
              ),
            ),
          ],
        ),
      ),
    );
    final bottom = tester.renderObject(find.byKey(bottomKey));
    final overlay = tester.renderObject(find.byKey(overlayKey));
    final path = HitTestResult();
    tester.binding.hitTestInView(
      path,
      const Offset(20, 20),
      tester.view.viewId,
    );
    expect(isAbove(overlay, bottom), isTrue);
    expect(path.path.any((entry) => identical(entry.target, overlay)), isFalse);
    expect(
      isBlocked(bottom, path, direct: true, isTarget: (_) => false),
      isFalse,
    );
  });
  testWidgets('translucent listener does not block a direct hit', (
    tester,
  ) async {
    const bottomKey = Key('bottom');
    const listenerKey = Key('listener');
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(key: bottomKey, color: Colors.red),
            ),
            Positioned.fill(
              child: Listener(
                key: listenerKey,
                behavior: HitTestBehavior.translucent,
              ),
            ),
          ],
        ),
      ),
    );
    final bottom = tester.renderObject(find.byKey(bottomKey));
    final listener = tester.renderObject(find.byKey(listenerKey));
    final path = HitTestResult();
    tester.binding.hitTestInView(
      path,
      const Offset(20, 20),
      tester.view.viewId,
    );
    expect(path.path.any((entry) => identical(entry.target, listener)), isTrue);
    expect(isAbove(listener, bottom), isTrue);
    expect(
      isBlocked(bottom, path, direct: true, isTarget: (_) => false),
      isFalse,
    );
  });
  testWidgets('neighbours in a long list are compared fast', (tester) async {
    final parent = _CountingFlex(
      children: List.generate(10000, (_) => RenderPositionedBox()),
    );
    addTearDown(parent.dispose);
    final children = parent.getChildrenAsList();
    for (final at in [0, 5000, 9997]) {
      parent.steps = 0;
      expect(isAbove(children[at + 2], children[at]), isTrue);
      expect(isAbove(children[at], children[at + 2]), isFalse);
      expect(parent.steps, lessThan(12), reason: 'index $at');
    }
    parent.steps = 0;
    expect(isAbove(children.last, children.first), isTrue);
    expect(parent.steps, lessThanOrEqualTo(10001));
  });
}

class _CountingFlex extends RenderFlex {
  _CountingFlex({super.children});

  int steps = 0;

  @override
  RenderBox? childAfter(RenderBox child) {
    steps++;
    return super.childAfter(child);
  }

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    steps += childCount;
    super.visitChildren(visitor);
  }
}
