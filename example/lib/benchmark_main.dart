// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

/// Measures what the engine costs with many targets: its look after a frame, and
/// one pointer event.
///
///     flutter build macos --release -t lib/benchmark_main.dart
///     build/macos/Build/Products/Release/vin_hover_engine_example.app/Contents/MacOS/vin_hover_engine_example -NSAppSleepDisabled YES
///
/// It prints one line for each case, in microseconds, and `BENCHMARK DONE`.
Future<void> main() async {
  HoverBinding.ensureInitialized();
  debugPrint('targets,scene,metric,median_us,p99_us');
  for (final count in [1000, 10000]) {
    for (final scene in Scene.values) {
      await _measure(count, scene);
    }
  }
  debugPrint('BENCHMARK DONE');
}

enum Scene {
  /// Each row is a layer, like the items of a `ListView`.
  rows,

  /// Everything is in one layer, so each scroll paints all targets again.
  oneLayer,

  /// Rows again, and each target has a state, a dwell and an approach of 60
  /// pixels. So about 50 targets react to each event.
  glowing,
}

const _samples = 60;
const _warmUp = 20;

Future<void> _measure(int count, Scene scene) async {
  final controller = ScrollController();
  runApp(_Page(count: count, scene: scene, controller: controller));
  await WidgetsBinding.instance.endOfFrame;
  if (!_watchesLooks) {
    _watchesLooks = true;
    // The engine is registered already, so this runs after the paint, and the
    // inner callback after the look of the engine. The time includes the mouse
    // check of Flutter, which can start the work of the engine.
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      _spin();
      final start = _clock.elapsedMicroseconds;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _lookTime = _clock.elapsedMicroseconds - start;
      });
    });
  }

  final engine = HoverEngine.instance;
  final results = <String, List<int>>{};
  var x = 0.0;
  void event() {
    x = (x + 7) % 200;
    GestureBinding.instance.handlePointerEvent(
      PointerHoverEvent(
        position: Offset(x, 110),
        kind: PointerDeviceKind.mouse,
        timeStamp: Duration(microseconds: _clock.elapsedMicroseconds),
      ),
    );
  }

  event();
  for (var i = -_warmUp; i < _samples; i++) {
    controller.jumpTo(i.isEven ? 1 : 2);
    await WidgetsBinding.instance.endOfFrame;
    final afterScroll = _lookTime;
    SchedulerBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    final sample = {
      'look after a frame that scrolled': afterScroll,
      'look after a frame with no motion': _lookTime,
      'one event, with Flutter': _time(event),
    };
    if (i < 0) continue;
    sample.forEach((name, us) => (results[name] ??= []).add(us));
  }

  final targets = <RenderHoverTarget>[];
  void collect(RenderObject object) {
    if (object is RenderHoverTarget) targets.add(object);
    object.visitChildren(collect);
  }

  collect(WidgetsBinding.instance.rootElement!.renderObject!);
  assert(targets.length == count);
  for (var i = 0; i < 10; i++) {
    (results['remove all'] ??= []).add(
      _time(() {
        for (final target in targets) {
          engine.unregister(target.entry);
        }
      }),
    );
    for (final target in targets) {
      engine.register(target.entry);
    }
    await SchedulerBinding.instance.endOfFrame;
  }

  results.forEach((name, values) {
    values.sort();
    final median = values[values.length ~/ 2];
    final p99 = values[(values.length * 0.99).ceil() - 1];
    debugPrint('$count,${scene.name},$name,$median,$p99');
  });
  runApp(const SizedBox.shrink());
  await WidgetsBinding.instance.endOfFrame;
  controller.dispose();
}

final _clock = Stopwatch()..start();

int _lookTime = 0;
bool _watchesLooks = false;

/// The processor slows down while the app waits for a frame. Work for 2 ms, so
/// that each sample starts at full speed.
void _spin() {
  final start = _clock.elapsedMicroseconds;
  while (_clock.elapsedMicroseconds - start < 2000) {}
}

int _time(void Function() action) {
  _spin();
  final before = _clock.elapsedMicroseconds;
  action();
  return _clock.elapsedMicroseconds - before;
}

class _Page extends StatelessWidget {
  _Page({required this.count, required this.scene, required this.controller})
    : super(key: UniqueKey());

  final int count;
  final Scene scene;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    const box = SizedBox(width: 20, height: 20);
    final target = scene == Scene.glowing
        ? HoverTarget(
            recognizers: const [Approach(60), Dwell()],
            builder: (_, _, child) => child!,
            child: box,
          )
        : const HoverTarget(child: box);
    final rows = [
      for (var i = 0; i < count; i += 10)
        Row(children: [for (var j = 0; j < 10; j++) target]),
    ];
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          controller: controller,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows)
                scene == Scene.oneLayer ? row : RepaintBoundary(child: row),
            ],
          ),
        ),
      ),
    );
  }
}
