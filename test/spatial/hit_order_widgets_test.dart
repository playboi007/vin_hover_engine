import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/src/spatial/hit_order.dart';

const _low = Key('low');
const _high = Key('high');
const _boundary = Key('boundary');

Widget _box(Key key, Color color, {double size = 80}) => ColoredBox(
  key: key,
  color: color,
  child: SizedBox(width: size, height: size),
);

Widget _app(Widget child, {GlobalKey<NavigatorState>? navigatorKey}) =>
    RepaintBoundary(
      key: _boundary,
      child: MaterialApp(navigatorKey: navigatorKey, home: child),
    );

Future<void> _check(
  WidgetTester tester, {
  Offset? point,
  Finder? high,
  Finder? low,
}) async {
  final lowFinder = low ?? find.byKey(_low, skipOffstage: false);
  final highFinder = high ?? find.byKey(_high).last;
  final lowBox = tester.renderObject<RenderBox>(lowFinder);
  final highBox = tester.renderObject<RenderBox>(highFinder);
  point ??= tester.getCenter(highFinder);
  expect(
    tester.getRect(lowFinder).contains(point),
    isTrue,
    reason: 'low misses $point',
  );
  expect(
    tester.getRect(highFinder).contains(point),
    isTrue,
    reason: 'high misses $point',
  );
  // The real pixel proves which box is on top, before the code gives its answer.
  final page = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundary),
  );
  final image = await tester.runAsync(page.toImage);
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  final x = point.dx.floor();
  final y = point.dy.floor();
  final offset = (y * image!.width + x) * 4;
  expect(bytes!.buffer.asUint8List().sublist(offset, offset + 4), [
    33,
    150,
    243,
    255,
  ], reason: 'pixel at $point');
  image.dispose();
  final path = HitTestResult();
  tester.binding.hitTestInView(path, point, tester.view.viewId);
  expect(isAbove(highBox, lowBox), isTrue, reason: 'high above low');
  expect(isAbove(lowBox, highBox), isFalse, reason: 'low below high');
  expect(
    isBlocked(lowBox, path, direct: true, isTarget: (_) => false),
    isTrue,
    reason: 'low blocked',
  );
}

void main() {
  testWidgets('popup menu over page', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              PopupMenuButton<int>(
                itemBuilder: (_) => [
                  PopupMenuItem(value: 1, child: _box(_high, Colors.blue)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(PopupMenuButton<int>));
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('dropdown menu over page', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              Positioned(
                left: 100,
                top: 100,
                child: DropdownMenu<int>(
                  dropdownMenuEntries: [
                    DropdownMenuEntry(
                      value: 1,
                      label: 'one',
                      labelWidget: _box(_high, Colors.blue),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('menu anchor over page', (tester) async {
    final controller = MenuController();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              Positioned(
                left: 100,
                top: 100,
                child: MenuAnchor(
                  controller: controller,
                  menuChildren: [
                    MenuItemButton(
                      onPressed: () {},
                      child: _box(_high, Colors.blue),
                    ),
                  ],
                  child: const SizedBox(width: 50, height: 50),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    controller.open();
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('visible tooltip over page', (tester) async {
    final key = GlobalKey<TooltipState>();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              Positioned(
                left: 100,
                top: 100,
                child: Tooltip(
                  key: key,
                  richMessage: WidgetSpan(child: _box(_high, Colors.blue)),
                  child: const SizedBox(width: 50, height: 50),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    key.currentState!.ensureTooltipVisible();
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('overlay portal over later list item', (tester) async {
    final portal = OverlayPortalController();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ListView(
            children: [
              const ColoredBox(
                key: Key('earlier'),
                color: Colors.red,
                child: SizedBox(height: 100),
              ),
              OverlayPortal(
                controller: portal,
                overlayChildBuilder: (_) => Positioned(
                  left: 50,
                  top: 50,
                  child: _box(_high, Colors.blue, size: 200),
                ),
                child: const SizedBox(height: 100),
              ),
              const ColoredBox(
                key: _low,
                color: Colors.red,
                child: SizedBox(height: 300),
              ),
            ],
          ),
        ),
      ),
    );
    portal.show();
    await tester.pump();
    await _check(
      tester,
      point: const Offset(100, 75),
      low: find.byKey(const Key('earlier')),
    );
    await _check(tester, point: const Offset(100, 225));
  });

  testWidgets('pinned sliver over list', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                title: _box(_high, Colors.blue, size: 30),
              ),
              const SliverToBoxAdapter(
                child: ColoredBox(
                  key: _low,
                  color: Colors.red,
                  child: SizedBox(height: 1200),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('pinned sliver over reversed list', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: CustomScrollView(
            reverse: true,
            slivers: [
              SliverAppBar(
                pinned: true,
                title: _box(_high, Colors.blue, size: 30),
              ),
              const SliverToBoxAdapter(
                child: ColoredBox(
                  key: _low,
                  color: Colors.red,
                  child: SizedBox(height: 1200),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('pinned sliver with center', (tester) async {
    const center = Key('center');
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: CustomScrollView(
            center: center,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
              SliverAppBar(
                key: center,
                pinned: true,
                title: _box(_high, Colors.blue, size: 30),
              ),
              const SliverToBoxAdapter(
                child: ColoredBox(
                  key: _low,
                  color: Colors.red,
                  child: SizedBox(height: 1200),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('indexed stack above page', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              Center(
                child: IndexedStack(
                  index: 1,
                  children: [
                    const SizedBox(width: 80, height: 80),
                    _box(_high, Colors.blue),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await _check(tester);
  });

  testWidgets('reorderable item during drag', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              ReorderableListView(
                // Flutter 3.38 requires this callback.
                // ignore: deprecated_member_use
                onReorder: (_, _) {},
                children: [
                  ReorderableDragStartListener(
                    key: const Key('item'),
                    index: 0,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _box(_high, Colors.blue),
                    ),
                  ),
                  const SizedBox(key: Key('other'), height: 100),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final start = tester.getTopLeft(find.byKey(_high));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_high)),
    );
    await tester.pump(const Duration(seconds: 1));
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(_high)).dy, greaterThan(start.dy + 50));
    await _check(tester);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('positioned stack', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              Positioned(left: 30, top: 30, child: _box(_high, Colors.blue)),
            ],
          ),
        ),
      ),
    );
    await _check(tester);
  });

  testWidgets('floating action button over body', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: const ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: _box(_high, Colors.blue, size: 30),
          ),
        ),
      ),
    );
    await _check(tester);
  });

  testWidgets('app bar over extended body', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(title: _box(_high, Colors.blue, size: 30)),
          body: const ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    await _check(tester);
  });

  testWidgets('dialog over page', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
        ),
        navigatorKey: nav,
      ),
    );
    showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => AlertDialog(content: _box(_high, Colors.blue)),
    );
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('modal barrier over page', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
        ),
        navigatorKey: nav,
      ),
    );
    showDialog<void>(
      context: nav.currentContext!,
      barrierColor: Colors.blue,
      builder: (_) => const AlertDialog(content: Text('dialog')),
    );
    await tester.pumpAndSettle();
    final barrierBox = find.descendant(
      of: find.byType(ModalBarrier),
      matching: find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == Colors.blue,
      ),
    );
    await _check(tester, point: const Offset(30, 30), high: barrierBox);
  });

  testWidgets('bottom sheet over page', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
        ),
        navigatorKey: nav,
      ),
    );
    showModalBottomSheet<void>(
      context: nav.currentContext!,
      builder: (_) => Center(child: _box(_high, Colors.blue)),
    );
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('drawer over page', (tester) async {
    final scaffold = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      _app(
        Scaffold(
          key: scaffold,
          body: const ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
          drawer: Drawer(child: Center(child: _box(_high, Colors.blue))),
        ),
      ),
    );
    scaffold.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('snack bar over body', (tester) async {
    final messenger = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundary,
        child: MaterialApp(
          scaffoldMessengerKey: messenger,
          home: const Scaffold(
            body: ColoredBox(
              key: _low,
              color: Colors.red,
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    messenger.currentState!.showSnackBar(
      SnackBar(content: _box(_high, Colors.blue, size: 30)),
    );
    await tester.pumpAndSettle();
    await _check(tester);
  });

  testWidgets('second opaque route over first', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: ColoredBox(
            key: _low,
            color: Colors.red,
            child: SizedBox.expand(),
          ),
        ),
        navigatorKey: nav,
      ),
    );
    nav.currentState!.push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(seconds: 2),
        pageBuilder: (_, _, _) =>
            Scaffold(body: Center(child: _box(_high, Colors.blue))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _check(tester);
  });

  testWidgets('card button over ink response', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: Stack(
              children: [
                Card(
                  child: InkWell(
                    onTap: () {},
                    child: _box(_low, Colors.red, size: 150),
                  ),
                ),
                Positioned(
                  left: 30,
                  top: 30,
                  child: ElevatedButton(
                    onPressed: () {},
                    child: _box(_high, Colors.blue, size: 30),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _check(tester);
  });

  testWidgets('draggable feedback', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(key: _low, color: Colors.red),
              ),
              Positioned(
                left: 100,
                top: 100,
                child: Draggable<int>(
                  ignoringFeedbackPointer: false,
                  feedback: Material(child: _box(_high, Colors.blue)),
                  child: const ColoredBox(
                    color: Colors.green,
                    child: SizedBox(width: 80, height: 80),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(120, 120));
    await gesture.moveBy(const Offset(30, 30));
    await tester.pump();
    await gesture.moveBy(const Offset(100, 100));
    await tester.pump();
    await _check(tester);
    await gesture.up();
  });
}
