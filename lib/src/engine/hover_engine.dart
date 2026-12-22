import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../input/clock_offset.dart';
import '../input/motion.dart';

/// What a recognizer knows about the pointer, relative to its target.
class HoverContext {
  const HoverContext({
    required this.now,
    required this.global,
    required this.local,
    required this.inside,
    required this.covered,
    required this.captured,
    required this.speed,
    required this.stillSince,
    required this.abruptStop,
    this.kind,
  });

  /// Engine time in seconds.
  final double now;
  final Offset global;
  final Offset local;

  /// The pointer is inside the target bounds.
  final bool inside;

  /// The pointer is inside, but a smaller nested target is on top of it.
  final bool covered;

  /// This target captured the pointer.
  final bool captured;

  /// Filtered speed in px/s.
  final double speed;

  /// Engine time of the last movement larger than the dwell radius.
  final double stillSince;

  /// The last stop had no deceleration.
  final bool abruptStop;
  final PointerDeviceKind? kind;

  double get stillFor => now - stillSince;
}

/// Base class for hover recognizers. A recognizer attaches to one target.
abstract class HoverRecognizer {
  HoverTargetEntry? entry;

  /// Return true while the recognizer needs a callback each frame.
  bool get wantsTicks => false;

  void onEnter(HoverContext c) {}
  void onExit(HoverContext c) {}
  void onSample(HoverContext c) {}
  void onButton(PointerEvent event, HoverContext c) {}
  void onTick(HoverContext c) {}
}

/// One registered target. The render object keeps it up to date.
class HoverTargetEntry {
  HoverTargetEntry(this.box, {required this.debugName});

  final RenderBox box;
  String debugName;
  bool enabled = true;
  List<HoverRecognizer> recognizers = const [];

  bool inside = false;
  bool covered = false;
  Offset local = Offset.zero;

  Rect? get globalRect {
    if (!enabled || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }
}

class HoverStats {
  const HoverStats({
    this.speed = 0,
    this.rate = 0,
    this.abruptStop = false,
    this.kind = '-',
    this.signal = '-',
    this.targets = const [],
    this.captured,
  });

  final double speed;
  final int rate;
  final bool abruptStop;
  final String kind;
  final String signal;

  /// Targets under the pointer, innermost first.
  final List<String> targets;
  final String? captured;
}

/// The hover engine. One instance for the full app.
///
/// It owns:
/// * the input (a tap in [HoverBinding], or a global route as a fallback),
/// * the target registry and a geometric hit test,
/// * pointer capture,
/// * one clock and one ticker for all recognizers.
class HoverEngine {
  HoverEngine._();

  static final HoverEngine instance = HoverEngine._();
  static final Stopwatch _stopwatch = Stopwatch()..start();

  /// Time source in seconds. Replace it in tests.
  double Function() clock = () => _stopwatch.elapsedMicroseconds / 1e6;
  double get now => clock();

  /// Pixels the pointer can drift and still count as still.
  double dwellRadius = 6;

  /// When set, the engine ignores all other devices. The self-test uses it.
  int? exclusiveDevice;

  /// Set by [HoverBinding]. When false, the engine uses a global route.
  bool bindingTapActive = false;
  bool _routeInstalled = false;

  final List<HoverTargetEntry> _entries = [];
  List<HoverTargetEntry> _stack = const [];
  HoverTargetEntry? _captured;

  final ClockOffset _eventClock = ClockOffset();

  /// One history for each device, so a finger does not change the speed of the
  /// mouse. The clock is the same for all of them.
  final Map<int, MotionTracker> _motions = {};
  MotionTracker _motion = MotionTracker();
  int? _device;
  Offset? _global;
  PointerDeviceKind? _kind;
  double _lastEventT = -1;
  Offset _anchor = Offset.zero;
  double _anchorT = 0;
  bool _abrupt = false;
  double _speed = 0;
  final List<double> _eventTimes = [];
  String _signal = '-';

  final ValueNotifier<HoverStats> stats = ValueNotifier(const HoverStats());

  Ticker? _ticker;

  HoverTargetEntry? get captured => _captured;

  // ── Registry ───────────────────────────────────────────────

  void register(HoverTargetEntry entry) {
    _entries.add(entry);
    if (!bindingTapActive && !_routeInstalled) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onRoute);
      _routeInstalled = true;
    }
  }

  void unregister(HoverTargetEntry entry) {
    _entries.remove(entry);
    if (_captured == entry) _captured = null;
    _stack = List.of(_stack)..remove(entry);
  }

  void _onRoute(PointerEvent e) {
    if (!bindingTapActive) ingest(e);
  }

  // ── Capture ────────────────────────────────────────────────

  /// Sends all pointer samples to [entry], wherever the pointer is.
  void capture(HoverTargetEntry entry) {
    _captured = entry;
    requestTicks();
  }

  void release(HoverTargetEntry entry) {
    if (_captured != entry) return;
    _captured = null;
    _updateStack();
  }

  // ── Input ──────────────────────────────────────────────────

  void ingest(PointerEvent e) {
    if (exclusiveDevice != null && e.device != exclusiveDevice) return;

    if (e is PointerSignalEvent ||
        e is PointerPanZoomStartEvent ||
        e is PointerPanZoomUpdateEvent ||
        e is PointerPanZoomEndEvent) {
      _signal = '${e.runtimeType} (${e.kind.name})';
      requestTicks();
      return;
    }

    if (e is PointerRemovedEvent) {
      _motions.remove(e.device);
      if (e.device != _device) return;
      _global = null;
      _updateStack();
      requestTicks();
      return;
    }

    final isMotion = e is PointerHoverEvent || e is PointerMoveEvent;
    final isButton = e is PointerDownEvent || e is PointerUpEvent;
    if (!isMotion && !isButton) return;

    final time = _record(e);
    if (isMotion && (e.position - _anchor).distance > dwellRadius) {
      _anchor = e.position;
      _anchorT = time;
      _abrupt = _motion.abruptStop;
    }
    _updateStack();

    final targets = _captured != null ? [_captured!] : List.of(_stack);
    for (final entry in targets) {
      final c = _context(entry);
      for (final r in List.of(entry.recognizers)) {
        if (isMotion) {
          r.onSample(c);
        } else {
          r.onButton(e, c);
        }
      }
    }
    requestTicks();
  }

  /// Adds the event to the motion history. Returns its engine time, which is
  /// earlier than [now] when the event had to wait for a slow frame.
  double _record(PointerEvent e) {
    final arrival = now;
    if (arrival < _lastEventT) {
      // Only a replaced [clock] can go back.
      _eventClock.reset();
      _motions.clear();
    }
    final time = _eventClock.toEngine(
      e.timeStamp.inMicroseconds / Duration.microsecondsPerSecond,
      arrival,
    );
    _device = e.device;
    _motion = _motions[e.device] ??= MotionTracker();
    _motion.add(e.position, time);
    _speed = _motion.speedAt(time);
    _lastEventT = arrival;
    _eventTimes.add(arrival);
    _kind = e.kind;
    _global = e.position;
    return time;
  }

  // ── Hit test ───────────────────────────────────────────────

  /// Geometric hit test. Smallest target first, so nested targets cover
  /// their parents. A grid or a quadtree can replace the linear scan when
  /// there are many targets.
  void _updateStack() {
    final g = _global;
    final hits = <(HoverTargetEntry, double)>[];
    if (g != null) {
      for (final e in _entries) {
        final r = e.globalRect;
        if (r != null && r.contains(g)) hits.add((e, r.width * r.height));
      }
    }
    hits.sort((a, b) => a.$2.compareTo(b.$2));
    final stack = [for (final h in hits) h.$1];

    for (final e in List.of(_entries)) {
      final was = e.inside;
      final isIn = stack.contains(e);
      e.inside = isIn;
      e.covered = isIn && stack.first != e;
      if (g != null && e.box.attached) e.local = e.box.globalToLocal(g);
      if (was != isIn) {
        final c = _context(e);
        for (final r in List.of(e.recognizers)) {
          if (isIn) {
            r.onEnter(c);
          } else {
            r.onExit(c);
          }
        }
      }
    }
    _stack = stack;
  }

  HoverContext _context(HoverTargetEntry e) => HoverContext(
    now: now,
    global: _global ?? Offset.zero,
    local: e.local,
    inside: e.inside,
    covered: e.covered,
    captured: _captured == e,
    speed: _speed,
    stillSince: _anchorT,
    abruptStop: _abrupt,
    kind: _kind,
  );

  // ── Clock ──────────────────────────────────────────────────

  void requestTicks() {
    final ticker = _ticker ??= Ticker(_tick, debugLabel: 'HoverEngine');
    if (!ticker.isActive) ticker.start();
  }

  void _tick(Duration _) {
    final t = now;
    while (_eventTimes.isNotEmpty && t - _eventTimes.first > 1) {
      _eventTimes.removeAt(0);
    }
    _speed = _motion.speedAt(t);

    var wants = false;
    for (final e in List.of(_entries)) {
      final active = e.recognizers.where((r) => r.wantsTicks).toList();
      if (active.isEmpty) continue;
      wants = true;
      final c = _context(e);
      for (final r in active) {
        r.onTick(c);
      }
    }

    stats.value = HoverStats(
      speed: _speed,
      rate: _eventTimes.length,
      abruptStop: _abrupt,
      kind: _kind?.name ?? '-',
      signal: _signal,
      targets: [for (final e in _stack) e.debugName],
      captured: _captured?.debugName,
    );

    if (!wants && t - _lastEventT > 0.3) _ticker?.stop();
  }
}
