// Random nested trees. In each frame only 1 to 3 random parameters change, so most targets must come from the cache.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/spatial/space_map.dart';

const from = int.fromEnvironment('SEED_START');
const seeds = int.fromEnvironment('SEEDS', defaultValue: 40);

class Gen {
  Gen(this.r, this.index);
  final math.Random r;
  final SpaceMap index;
  final knobs = <(String, void Function())>[];
  final keys = <GlobalKey>[];
  final links = <LayerLink>[];
  final dispose = <VoidCallback>[];
  double d(double a, double b) => a + r.nextDouble() * (b - a);

  Widget knob<T>(
    String name,
    T first,
    T Function() next,
    Widget Function(T) build,
  ) {
    final n = ValueNotifier<T>(first);
    knobs.add((name, () => n.value = next()));
    dispose.add(n.dispose);
    return ValueListenableBuilder<T>(
      valueListenable: n,
      builder: (_, v, _) => build(v),
    );
  }

  Widget leaf() {
    final k = GlobalKey();
    keys.add(k);
    return knob(
      'reach',
      0.0,
      () => d(0, 20),
      (value) => TargetWidget(
        key: k,
        index: index,
        reach: value,
        child: const SizedBox(width: 24, height: 18),
      ),
    );
  }

  Widget node(int depth) {
    if (depth == 0) return leaf();
    Widget c() => node(depth - 1);
    switch (r.nextInt(20)) {
      case 0:
        final w = c();
        return knob(
          'padding',
          3.0,
          () => d(0, 20),
          (v) => Padding(
            padding: EdgeInsets.only(left: v, top: v / 2),
            child: w,
          ),
        );
      case 1:
        final w = c();
        return knob(
          'translate',
          Offset.zero,
          () => Offset(d(-40, 40), d(-40, 40)),
          (v) => Transform.translate(offset: v, child: w),
        );
      case 2:
        final w = c();
        return knob(
          'rotate',
          .1,
          () => d(-1, 1),
          (v) => Transform.rotate(angle: v, child: w),
        );
      case 3:
        final w = c();
        return knob(
          'perspective',
          .0,
          () => d(0, .002),
          (v) => Transform(
            transform: Matrix4.identity()
              ..setEntry(3, 2, v)
              ..rotateY(.4),
            child: w,
          ),
        );
      case 4:
      case 5:
      case 6:
        return RepaintBoundary(child: c());
      case 7:
        final w = c();
        return knob(
          'opacity',
          1.0,
          () => [0.0, .5, 1.0][r.nextInt(3)],
          (v) => Opacity(opacity: v, child: w),
        );
      case 8:
        return ClipRRect(borderRadius: BorderRadius.circular(6), child: c());
      case 9:
      case 10:
        final s = ScrollController();
        dispose.add(s.dispose);
        knobs.add((
          'scroll',
          () {
            if (s.hasClients && s.positions.length == 1) s.jumpTo(d(0, 90));
          },
        ));
        return SizedBox(
          width: 160,
          height: 120,
          child: SingleChildScrollView(
            controller: s,
            child: Column(
              children: [
                SizedBox(
                  height: 40,
                  child: OverflowBox(maxHeight: 400, maxWidth: 400, child: c()),
                ),
                const SizedBox(height: 200),
              ],
            ),
          ),
        );
      case 11:
      case 12:
        final s = ScrollController();
        dispose.add(s.dispose);
        knobs.add((
          'list',
          () {
            if (s.hasClients && s.positions.length == 1) s.jumpTo(d(0, 200));
          },
        ));
        final kids = List.generate(5, (_) => depth > 2 ? leaf() : c());
        return SizedBox(
          width: 160,
          height: 120,
          child: ListView.builder(
            controller: s,
            itemExtent: 60,
            itemCount: 5,
            addRepaintBoundaries: r.nextBool(),
            itemBuilder: (_, i) => ClipRect(
              child: OverflowBox(maxHeight: 400, maxWidth: 400, child: kids[i]),
            ),
          ),
        );
      case 13:
        final w = c(), x = c();
        return knob(
          'stack',
          0.0,
          () => d(-20, 60),
          (v) => SizedBox(
            width: 160,
            height: 120,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(left: v, top: 5, child: w),
                Positioned(right: v, bottom: 5, child: x),
              ],
            ),
          ),
        );
      case 14:
        final w = c();
        return knob(
          'offstage',
          false,
          () => r.nextBool(),
          (v) => Offstage(offstage: v, child: w),
        );
      case 15:
        final a = KeyedSubtree(key: UniqueKey(), child: c()),
            b = KeyedSubtree(key: UniqueKey(), child: c());
        return knob(
          'reorder',
          false,
          () => r.nextBool(),
          (v) => SizedBox(
            width: 160,
            height: 120,
            child: OverflowBox(
              maxHeight: 600,
              maxWidth: 600,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: v ? [b, a] : [a, b],
              ),
            ),
          ),
        );
      case 16:
        final k = GlobalKey();
        final w = KeyedSubtree(key: k, child: c());
        return knob(
          'reparent',
          false,
          () => r.nextBool(),
          (v) => v
              ? RepaintBoundary(
                  child: Padding(padding: const EdgeInsets.all(3), child: w),
                )
              : Transform.translate(offset: const Offset(9, 4), child: w),
        );
      case 18:
        final child = c();
        return knob(
          'ignore',
          false,
          () => r.nextBool(),
          (v) => IgnorePointer(ignoring: v, child: child),
        );
      case 19:
        final child = c();
        return knob(
          'boundary',
          false,
          () => r.nextBool(),
          (v) => BoundaryWidget(boundary: v, child: child),
        );
      default:
        final link = LayerLink();
        links.add(link);
        final inner = LayerLink();
        links.add(inner);
        return CompositedTransformFollower(
          link: link,
          offset: const Offset(4, 4),
          child: r.nextBool()
              ? RepaintBoundary(child: c())
              : CompositedTransformFollower(link: inner, child: c()),
        );
    }
  }

  Widget scene() {
    final branches = List.generate(4, (_) => node(4 + r.nextInt(3)));
    final leaders = [
      for (final l in links)
        knob(
          'leader',
          Offset(d(0, 300), d(0, 300)),
          () => Offset(d(0, 300), d(0, 300)),
          (v) => Positioned(
            left: v.dx,
            top: v.dy,
            child: RepaintBoundary(
              child: CompositedTransformTarget(
                link: l,
                child: const SizedBox(width: 9, height: 9),
              ),
            ),
          ),
        ),
    ];
    return MaterialApp(
      home: Material(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ...leaders,
            for (var i = 0; i < 4; i++)
              Positioned(
                left: i * 190.0,
                top: 20,
                child: SizedBox(
                  width: 180,
                  height: 400,
                  child: OverflowBox(
                    maxHeight: 900,
                    maxWidth: 900,
                    alignment: Alignment.topLeft,
                    child: branches[i],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class TargetWidget extends SingleChildRenderObjectWidget {
  const TargetWidget({
    super.key,
    required this.index,
    this.reach = 0,
    super.child,
  });
  final SpaceMap index;
  final double reach;
  @override
  TargetBox createRenderObject(BuildContext context) =>
      TargetBox(index)..target.reach = reach;
  @override
  void updateRenderObject(BuildContext context, TargetBox renderObject) {
    if (renderObject.target.reach != reach) {
      renderObject.target.reach = reach;
      renderObject.markNeedsPaint();
    }
  }
}

class TargetBox extends RenderProxyBox {
  TargetBox(this.index) {
    target = SpatialTarget(this);
  }
  final SpaceMap index;
  late final SpatialTarget target;
  bool painted = false;
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    index.add(target);
  }

  @override
  void detach() {
    index.remove(target);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    painted = true;
    index.markMoved(target);
    super.paint(context, offset);
  }
}

class BoundaryWidget extends SingleChildRenderObjectWidget {
  const BoundaryWidget({super.key, required this.boundary, super.child});
  final bool boundary;
  @override
  BoundaryBox createRenderObject(BuildContext context) => BoundaryBox(boundary);
  @override
  void updateRenderObject(BuildContext context, BoundaryBox renderObject) {
    renderObject.boundary = boundary;
  }
}

class BoundaryBox extends RenderProxyBox {
  BoundaryBox(this._boundary);
  bool _boundary;
  @override
  bool get isRepaintBoundary => _boundary;
  set boundary(bool value) {
    if (_boundary == value) return;
    _boundary = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }
}

/// The random trees have only round clips with a radius of 6.
bool inRoundCorners(Size size, Offset at) {
  final radius = math.min(6.0, size.shortestSide / 2);
  final dx = math.max(
    0.0,
    (at.dx - size.width / 2).abs() - size.width / 2 + radius,
  );
  final dy = math.max(
    0.0,
    (at.dy - size.height / 2).abs() - size.height / 2 + radius,
  );
  return dx * dx + dy * dy <= radius * radius;
}

bool truthVisible(RenderBox box, Offset local) {
  RenderObject child = box;
  while (child.parent != null) {
    final p = child.parent!;
    if (p is RenderIgnorePointer && p.ignoring ||
        p is RenderAbsorbPointer && p.absorbing ||
        p is RenderSliverIgnorePointer && p.ignoring ||
        p is RenderFollowerLayer &&
            !p.showWhenUnlinked &&
            p.link.leader == null) {
      return false;
    }
    if (p is RenderIndexedStack) {
      var selected = p.firstChild;
      if (p.index == null) return false;
      for (var i = 0; i < p.index! && selected != null; i++) {
        selected = p.childAfter(selected);
      }
      if (!identical(selected, child)) return false;
    }
    if (!p.paintsChild(child)) return false;
    final clip = p.describeApproximatePaintClip(child);
    if (clip != null) {
      final at = MatrixUtils.transformPoint(box.getTransformTo(p), local);
      if (!clip.contains(at)) return false;
      if (p is RenderClipRRect && !inRoundCorners(clip.size, at)) return false;
    }
    child = p;
  }
  return true;
}

bool truthHit(TargetBox box, Offset g) {
  if (!box.painted) return false;
  final m = Matrix4.tryInvert(
    PointerEvent.removePerspectiveTransform(box.getTransformTo(null)),
  );
  if (m == null) return false;
  final p = MatrixUtils.transformPoint(m, g);
  final dx = math.max(0.0, math.max(-p.dx, p.dx - box.size.width));
  final dy = math.max(0.0, math.max(-p.dy, p.dy - box.size.height));
  final distance = math.sqrt(dx * dx + dy * dy);
  return (box.size.contains(p) ||
          box.target.reach > 0 && distance <= box.target.reach) &&
      truthVisible(box, p);
}

class _HalfOval extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) => const Rect.fromLTWH(20, 10, 50, 70);
  @override
  bool shouldReclip(_HalfOval oldClipper) => false;
}

class _Diamond extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..moveTo(50, 0)
    ..lineTo(100, 50)
    ..lineTo(50, 100)
    ..lineTo(0, 50);
  @override
  bool shouldReclip(_Diamond oldClipper) => false;
}

void main() {
  testWidgets('size, reach, clips and view selection', (tester) async {
    final map = SpaceMap();
    final key = GlobalKey();
    Widget scene(double reach) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 20,
          height: 20,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              maxWidth: 40,
              maxHeight: 40,
              child: TargetWidget(
                key: key,
                index: map,
                reach: reach,
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(scene(0));
    map.refresh();
    final target =
        (key.currentContext!.findRenderObject()! as TargetBox).target;
    List<SpatialHit> hits(Offset p, [int? view]) {
      final result = <SpatialHit>[];
      map.hitTest(p, view ?? tester.view.viewId, result.add);
      return result;
    }

    expect(hits(const Offset(10, 10)).single.target, target);
    expect(hits(const Offset(10, 10)).single.distance, 0);
    expect(hits(const Offset(25, 10)), isEmpty);
    expect(hits(const Offset(10, 10), tester.view.viewId + 1), isEmpty);
    await tester.pumpWidget(scene(5));
    map.refresh();
    expect(hits(const Offset(19, 10)), hasLength(1));
    expect(hits(const Offset(21, 10)), isEmpty);
  });

  testWidgets('reach and exclusive edges use target coordinates', (
    tester,
  ) async {
    final map = SpaceMap();
    final key = GlobalKey();
    Widget scene(double reach) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: Transform.scale(
          scale: 2,
          alignment: Alignment.topLeft,
          child: TargetWidget(
            key: key,
            index: map,
            reach: reach,
            child: const SizedBox(width: 20, height: 10),
          ),
        ),
      ),
    );
    await tester.pumpWidget(scene(0));
    map.refresh();
    List<SpatialHit> hits(Offset p) {
      final out = <SpatialHit>[];
      map.hitTest(p, tester.view.viewId, out.add);
      return out;
    }

    expect(hits(const Offset(40, 4)), isEmpty);
    await tester.pumpWidget(scene(3));
    map.refresh();
    expect(hits(const Offset(44, 4)).single.distance, closeTo(2, 1e-6));
    expect(hits(const Offset(48, 4)), isEmpty);
    expect(
      map.globalToLocal(
        (key.currentContext!.findRenderObject()! as TargetBox).target,
        const Offset(10, 4),
      ),
      const Offset(5, 2),
    );
  });

  testWidgets('paint marks update a changed transform', (tester) async {
    final map = SpaceMap();
    final key = GlobalKey();
    Widget scene(double x) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: Transform.translate(
          offset: Offset(x, 0),
          child: TargetWidget(
            key: key,
            index: map,
            child: const SizedBox(width: 20, height: 20),
          ),
        ),
      ),
    );
    await tester.pumpWidget(scene(0));
    map.refresh();
    await tester.pumpWidget(scene(60));
    map.refresh();
    final hits = <SpatialHit>[];
    map.hitTest(const Offset(65, 5), tester.view.viewId, hits.add);
    expect(hits, hasLength(1));
    expect(hits.single.local, const Offset(5, 5));
  });

  testWidgets('never painted, ignored, absorbed and hidden targets', (
    tester,
  ) async {
    final map = SpaceMap();
    final key = GlobalKey();
    Widget scene({
      bool off = false,
      bool ignore = false,
      bool absorb = false,
      int selected = 0,
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: Offstage(
          offstage: off,
          child: IgnorePointer(
            ignoring: ignore,
            child: AbsorbPointer(
              absorbing: absorb,
              child: IndexedStack(
                index: selected,
                children: [
                  TargetWidget(
                    key: key,
                    index: map,
                    child: const SizedBox(width: 20, height: 20),
                  ),
                  const SizedBox(width: 20, height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    bool hit() {
      var count = 0;
      map.hitTest(const Offset(5, 5), tester.view.viewId, (_) => count++);
      return count > 0;
    }

    await tester.pumpWidget(scene(off: true));
    map.refresh();
    expect(hit(), isFalse);
    expect(
      map.globalToLocal(
        (key.currentContext!.findRenderObject()! as TargetBox).target,
        const Offset(5, 5),
      ),
      isNull,
    );
    await tester.pumpWidget(scene());
    map.refresh();
    expect(hit(), isTrue);
    await tester.pumpWidget(scene(off: true));
    map.refresh();
    expect(hit(), isFalse);
    await tester.pumpWidget(scene(ignore: true));
    map.refresh();
    expect(hit(), isFalse);
    await tester.pumpWidget(scene(absorb: true));
    map.refresh();
    expect(hit(), isFalse);
    await tester.pumpWidget(scene(selected: 1));
    map.refresh();
    expect(hit(), isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(map.debugNodes, 0);
    expect(map.debugSpaces, 0);
  });

  testWidgets('a follower tracks its leader across repaint boundaries', (
    tester,
  ) async {
    final map = SpaceMap();
    final link = LayerLink();
    final target = TargetWidget(
      index: map,
      child: const SizedBox(width: 20, height: 20),
    );
    Widget scene(double x) => Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned(
            left: x,
            top: 30,
            child: CompositedTransformTarget(
              link: link,
              child: const SizedBox(width: 10, height: 10),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: RepaintBoundary(
              child: CompositedTransformFollower(link: link, child: target),
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(scene(30));
    map.refresh();
    await tester.pumpWidget(scene(120));
    map.refresh();
    final hits = <SpatialHit>[];
    map.hitTest(const Offset(125, 35), tester.view.viewId, hits.add);
    expect(hits, hasLength(1));
    expect(hits.single.local, const Offset(5, 5));
  });

  testWidgets('unlinked followers and singular transforms are not hit', (
    tester,
  ) async {
    final map = SpaceMap();
    final link = LayerLink();
    final key = GlobalKey();
    Widget scene(bool linked, double scale) => Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          if (linked)
            CompositedTransformTarget(
              link: link,
              child: const SizedBox(width: 10, height: 10),
            ),
          CompositedTransformFollower(
            link: link,
            showWhenUnlinked: false,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topLeft,
              child: TargetWidget(
                key: key,
                index: map,
                child: const SizedBox(width: 20, height: 20),
              ),
            ),
          ),
        ],
      ),
    );
    List<SpatialHit> hits() {
      final result = <SpatialHit>[];
      map.hitTest(const Offset(5, 5), tester.view.viewId, result.add);
      return result;
    }

    await tester.pumpWidget(scene(true, 1));
    map.refresh();
    expect(hits(), hasLength(1));
    await tester.pumpWidget(scene(false, 1));
    map.refresh();
    expect(hits(), isEmpty);
    await tester.pumpWidget(scene(true, 0));
    map.refresh();
    final target =
        (key.currentContext!.findRenderObject()! as TargetBox).target;
    expect(map.globalToLocal(target, const Offset(5, 5)), isNull);
    expect(hits(), isEmpty);
  });

  testWidgets('a target can move between parents in one frame', (tester) async {
    final map = SpaceMap();
    final key = GlobalKey();
    final target = TargetWidget(
      key: key,
      index: map,
      child: const SizedBox(width: 20, height: 20),
    );
    Widget scene(bool moved) => Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: RepaintBoundary(child: moved ? const SizedBox() : target),
          ),
          Positioned(
            left: 100,
            top: 0,
            child: RepaintBoundary(child: moved ? target : const SizedBox()),
          ),
        ],
      ),
    );
    await tester.pumpWidget(scene(false));
    map.refresh();
    await tester.pumpWidget(scene(true));
    map.refresh();
    final hits = <SpatialHit>[];
    map.hitTest(const Offset(105, 5), tester.view.viewId, hits.add);
    expect(hits, hasLength(1));
    expect(hits.single.local, const Offset(5, 5));
    await tester.pumpWidget(const SizedBox());
    expect(map.debugNodes, 0);
    expect(map.debugSpaces, 0);
  });

  testWidgets('removing one target keeps the other target indexed', (
    tester,
  ) async {
    final map = SpaceMap();
    final firstKey = GlobalKey();
    final first = TargetWidget(
      key: firstKey,
      index: map,
      child: const SizedBox(width: 20, height: 20),
    );
    final second = TargetWidget(
      key: const ValueKey('second'),
      index: map,
      child: const SizedBox(width: 20, height: 20),
    );
    Widget scene(bool showFirst) => Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          if (showFirst) Positioned(left: 0, top: 0, child: first),
          Positioned(left: 100, top: 0, child: second),
        ],
      ),
    );
    await tester.pumpWidget(scene(true));
    map.refresh();
    map.remove(
      (firstKey.currentContext!.findRenderObject()! as TargetBox).target,
    );
    map.refresh();
    final hits = <SpatialHit>[];
    map.hitTest(const Offset(105, 5), tester.view.viewId, hits.add);
    expect(hits, hasLength(1));
    expect(hits.single.local, const Offset(5, 5));
    expect(map.debugSpaces, 1);
    await tester.pumpWidget(const SizedBox());
    expect(map.debugSpaces, 0);
    expect(map.debugNodes, 0);
  });

  testWidgets('round clips cut off their corners', (tester) async {
    const round = BorderRadius.all(Radius.circular(40));
    const colors = [Color(0xFF2196F3), Color(0xFFFFFFFF)];
    final clips = <String, Widget Function(Widget)>{
      'oval': (child) => ClipOval(child: child),
      'smaller oval': (child) => ClipOval(clipper: _HalfOval(), child: child),
      'rrect': (child) => ClipRRect(borderRadius: round, child: child),
      'superellipse': (child) =>
          ClipRSuperellipse(borderRadius: round, child: child),
      'path': (child) => ClipPath(clipper: _Diamond(), child: child),
      'physical shape': (child) => PhysicalShape(
        clipper: _Diamond(),
        clipBehavior: Clip.antiAlias,
        color: colors.first,
        child: child,
      ),
      'physical model': (child) => PhysicalModel(
        borderRadius: round,
        clipBehavior: Clip.antiAlias,
        color: colors.first,
        child: child,
      ),
      'circle model': (child) => PhysicalModel(
        shape: BoxShape.circle,
        clipBehavior: Clip.antiAlias,
        color: colors.first,
        child: child,
      ),
    };
    for (final MapEntry(key: name, value: clip) in clips.entries) {
      final map = SpaceMap();
      final page = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: page,
          child: ColoredBox(
            color: colors.last,
            child: Align(
              alignment: Alignment.topLeft,
              child: clip(
                TargetWidget(
                  key: GlobalKey(),
                  index: map,
                  child: ColoredBox(
                    color: colors.first,
                    child: const SizedBox(width: 100, height: 100),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      map.refresh();
      final boundary =
          page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await tester.runAsync(boundary.toImage);
      final bytes = await tester.runAsync(image!.toByteData);
      var inside = 0;
      for (var y = 2; y < 100; y += 4) {
        for (var x = 2; x < 100; x += 4) {
          // A pixel on the edge has a mixed color.
          final red = bytes!.getUint8((y * image.width + x) * 4);
          if (red != 33 && red != 255) continue;
          final hits = <SpatialHit>[];
          map.hitTest(Offset(x + .5, y + .5), tester.view.viewId, hits.add);
          expect(hits.isNotEmpty, red == 33, reason: '$name at $x, $y');
          if (hits.isNotEmpty) inside++;
        }
      }
      image.dispose();
      expect(inside, inExclusiveRange(100, 620), reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('sliver ignore pointer blocks its targets', (tester) async {
    final map = SpaceMap();
    Widget scene(bool ignore) => Directionality(
      textDirection: TextDirection.ltr,
      child: CustomScrollView(
        slivers: [
          SliverIgnorePointer(
            ignoring: ignore,
            sliver: SliverToBoxAdapter(
              child: TargetWidget(
                index: map,
                child: const SizedBox(height: 40),
              ),
            ),
          ),
        ],
      ),
    );
    bool hit() {
      var found = false;
      map.hitTest(const Offset(5, 5), tester.view.viewId, (_) => found = true);
      return found;
    }

    await tester.pumpWidget(scene(false));
    map.refresh();
    expect(hit(), isTrue);
    await tester.pumpWidget(scene(true));
    map.refresh();
    expect(hit(), isFalse);
    await tester.pumpWidget(scene(false));
    map.refresh();
    expect(hit(), isTrue);
  });

  testWidgets('random trees agree with uncached Flutter transforms', (
    tester,
  ) async {
    var served = 0, computed = 0, queries = 0;
    for (var seed = from; seed < from + seeds; seed++) {
      final r = math.Random(seed), index = SpaceMap();
      final g = Gen(r, index);
      await tester.pumpWidget(
        KeyedSubtree(key: ValueKey(seed), child: g.scene()),
      );
      for (var step = 0; step < 25; step++) {
        if (step > 0) {
          for (var i = 0; i <= r.nextInt(3); i++) {
            if (g.knobs.isNotEmpty) g.knobs[r.nextInt(g.knobs.length)].$2();
          }
        }
        await tester.pump(const Duration(milliseconds: 16));
        final err = tester.takeException();
        if (err != null) fail('seed $seed step $step: $err');
        index.refresh();
        final live = [
          for (final k in g.keys)
            if (k.currentContext?.findRenderObject() case final TargetBox o
                when o.attached && o.hasSize)
              o,
        ];
        for (var q = 0; q < 6 && live.isNotEmpty; q++) {
          final o = live[r.nextInt(live.length)];
          final local = switch (q) {
            0 => o.size.center(Offset.zero),
            1 => Offset(-o.target.reach / 2, o.size.height / 2),
            2 => Offset(o.size.width + o.target.reach / 2, o.size.height / 2),
            _ => Offset(o.size.width / 2, o.size.height + o.target.reach / 2),
          };
          // Not exactly on an edge: there, rounding decides and both are right.
          final jitter = Offset(g.d(.01, .4), g.d(.01, .4));
          final p = q < 4
              ? MatrixUtils.transformPoint(o.getTransformTo(null), local) +
                    jitter
              : Offset(g.d(0, 800), g.d(0, 600));
          if (!p.isFinite) continue;
          final found = <SpatialTarget>{};
          index.hitTest(p, tester.view.viewId, (hit) => found.add(hit.target));
          final expected = live
              .where((box) => truthHit(box, p))
              .map((box) => box.target)
              .toSet();
          expect(
            found,
            expected,
            reason: 'seed $seed step $step query $q at $p',
          );
          queries++;
        }
      }
      served += index.debugServed;
      computed += index.debugRecomputed;
      await tester.pumpWidget(const SizedBox());
      expect(index.debugNodes, 0, reason: 'seed $seed');
      expect(index.debugSpaces, 0, reason: 'seed $seed');
      for (final f in g.dispose) {
        f();
      }
    }
    // ignore: avoid_print
    print(
      'seeds=$seeds queries=$queries from_cache=$served recomputed=$computed',
    );
    expect(
      served,
      greaterThan(computed),
      reason: 'seeds $from to ${from + seeds - 1}',
    );
  });
}
