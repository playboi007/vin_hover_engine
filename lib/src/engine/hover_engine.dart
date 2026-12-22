import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../input/clock_offset.dart';
import '../input/motion.dart';
import '../spatial/hit_order.dart';
import '../spatial/space_map.dart';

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

  /// The pointer is inside, but another target is on top of this one.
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
class HoverTargetEntry extends SpatialTarget {
  HoverTargetEntry(super.box, {required this.debugName});

  String debugName;
  bool enabled = true;
  List<HoverRecognizer> recognizers = const [];

  bool inside = false;
  bool covered = false;
  Offset local = Offset.zero;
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

  final Set<HoverTargetEntry> _entries = {};
  final SpaceMap _map = SpaceMap();

  /// A frame was painted after the last look, so targets can have moved.
  bool _positionsAreOld = true;
  bool _watchesFrames = false;

  /// The targets at the pointer, the top one first.
  List<HoverTargetEntry> _stack = const [];
  HoverTargetEntry? _captured;

  final ClockOffset _eventClock = ClockOffset();

  /// One history for each device, so a finger does not change the speed of the
  /// mouse. The clock is the same for all of them.
  final Map<int, MotionTracker> _motions = {};
  MotionTracker _motion = MotionTracker();
  int? _device;
  int _viewId = 0;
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
    _map.add(entry);
    _positionsAreOld = true;
    if (!_watchesFrames) {
      _watchesFrames = true;
      // This runs after the paint of the frame, because Flutter registered its
      // own callback before.
      SchedulerBinding.instance.addPersistentFrameCallback(
        (_) => _positionsAreOld = true,
      );
    }
    if (!bindingTapActive && !_routeInstalled) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onRoute);
      _routeInstalled = true;
    }
  }

  void unregister(HoverTargetEntry entry) {
    _entries.remove(entry);
    _map.remove(entry);
    if (_captured == entry) _captured = null;
    _stack = List.of(_stack)..remove(entry);
    // With a `GlobalKey` the same entry comes back at another place.
    entry
      ..inside = false
      ..covered = false;
  }

  /// Each paint of a target calls this. It is the only sign that a target moved
  /// inside its layer.
  @internal
  void markMoved(HoverTargetEntry entry) => _map.markMoved(entry);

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
    _viewId = e.viewId;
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

  /// The targets at this point that nothing covers, the top one first.
  List<HoverTargetEntry> _hitTest(Offset global) {
    _refreshPositions();
    final hits = <HoverTargetEntry>[];
    _map.hitTest(global, _viewId, (hit) {
      final entry = hit.target as HoverTargetEntry;
      if (!entry.enabled) return;
      entry.local = hit.local;
      hits.add(entry);
    });
    if (hits.isEmpty) return hits;

    // Flutter knows what is really on top, for example a dialog.
    final path = HitTestResult();
    RendererBinding.instance.hitTestInView(path, global, _viewId);
    hits.removeWhere(
      (e) => isBlocked(e.box, path, direct: true, isTarget: (_) => false),
    );
    hits.sort((a, b) {
      if (identical(a, b)) return 0;
      return isAbove(a.box, b.box) ? -1 : 1;
    });
    return hits;
  }

  void _refreshPositions() {
    if (!_positionsAreOld) return;
    _positionsAreOld = false;
    _map.refresh();
  }

  void _updateStack() {
    final global = _global;
    final before = _stack;
    final now = global == null ? <HoverTargetEntry>[] : _hitTest(global);
    _stack = now;

    // First all flags, then the callbacks. So each callback sees the new state.
    final exits = [
      for (final e in before)
        if (!now.contains(e)) e,
    ];
    final enters = [
      for (final e in now.reversed)
        if (!e.inside) e,
    ];
    for (final e in exits) {
      e
        ..inside = false
        ..covered = false;
    }
    for (final e in now) {
      e
        ..inside = true
        ..covered = !identical(e, now.first);
    }
    // Out from the inner target to the outer one, in from the outer one to the
    // inner one.
    for (final e in exits) {
      final c = _context(e);
      for (final r in List.of(e.recognizers)) {
        r.onExit(c);
      }
    }
    for (final e in enters) {
      final c = _context(e);
      for (final r in List.of(e.recognizers)) {
        r.onEnter(c);
      }
    }
  }

  /// The hit test already knows the place inside a hovered target. Others, for
  /// example one that captured the pointer, are calculated on request.
  Offset _localOf(HoverTargetEntry e) {
    final global = _global;
    if (e.inside || global == null) return e.local;
    _refreshPositions();
    return e.local = _map.globalToLocal(e, global) ?? e.local;
  }

  HoverContext _context(HoverTargetEntry e) => HoverContext(
    now: now,
    global: _global ?? Offset.zero,
    local: _localOf(e),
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
