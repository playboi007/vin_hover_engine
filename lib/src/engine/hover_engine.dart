import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../input/clock_offset.dart';
import '../input/motion.dart';
import '../spatial/hit_order.dart';
import '../spatial/space_map.dart';
import 'hover_recognizer.dart';
import 'pointer_session.dart';
import 'press_path.dart';

export 'hover_recognizer.dart';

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
/// * the input (from `HoverBindingMixin`, or a global route as a fallback),
/// * the target registry and the hit test,
/// * one session for each pointer, with its capture,
/// * one clock and one ticker for all recognizers.
///
/// It looks for the targets at a pointer at each event, and after each frame,
/// because the content can move under a pointer that rests. It never looks
/// during build, layout or paint.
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

  /// Set by `HoverBindingMixin`. When false, the engine uses a global route.
  bool bindingTapActive = false;
  bool _routeInstalled = false;

  /// The hit test of Flutter, without the targets that the engine adds.
  @internal
  void Function(HitTestResult result, Offset position, int viewId)?
  flutterHitTest;

  final Set<HoverTargetEntry> _entries = {};
  final SpaceMap _map = SpaceMap();

  /// A frame was painted after the last look, so targets can have moved.
  bool _positionsAreOld = true;
  bool _watchesFrames = false;

  final Map<int, PointerSession> _sessions = {};

  /// The session of the last event. It stays here after its end.
  PointerSession _last = PointerSession(0);

  /// One clock for all devices, because Flutter has one.
  final ClockOffset _eventClock = ClockOffset();
  double _lastEventT = -1;
  final List<double> _eventTimes = [];
  String _signal = '-';

  final ValueNotifier<HoverStats> stats = ValueNotifier(const HoverStats());

  Ticker? _ticker;

  // ── Registry ───────────────────────────────────────────────

  void register(HoverTargetEntry entry) {
    _entries.add(entry);
    _map.add(entry);
    _positionsAreOld = true;
    if (!_watchesFrames) {
      _watchesFrames = true;
      // This runs after the paint of the frame, because Flutter registered its
      // own callback before.
      SchedulerBinding.instance.addPersistentFrameCallback(_afterPaint);
    }
    if (!bindingTapActive && !_routeInstalled) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onRoute);
      _routeInstalled = true;
    }
  }

  /// The exit of a hovered target comes after the frame. If the target only
  /// moved to another parent, it is registered again before that.
  void unregister(HoverTargetEntry entry) {
    _entries.remove(entry);
    _map.remove(entry);
  }

  /// Each paint of a target calls this. It is the only sign that a target moved
  /// inside its layer.
  @internal
  void markMoved(HoverTargetEntry entry) => _map.markMoved(entry);

  void _onRoute(PointerEvent e) {
    if (!bindingTapActive) ingest(e);
  }

  void _afterPaint(Duration _) {
    _positionsAreOld = true;
    if (_entries.isEmpty) _ticker?.stop();
    if (_sessions.isEmpty) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _round(() => _needsLook.addAll(_sessions.values));
    }, debugLabel: 'HoverEngine.look');
  }

  // ── Capture ────────────────────────────────────────────────

  /// The target of the newest capture.
  HoverTargetEntry? get captured => _captures.lastOrNull?.capture!.owner;

  /// The sessions with a capture, the newest one last.
  final List<PointerSession> _captures = [];
  _CaptureGuard? _guard;

  /// Gives one pointer to [entry], wherever the pointer goes. Until [release]
  /// it is the only target of this pointer, and Flutter widgets do not get the
  /// pointer.
  ///
  /// It takes the pointer that is on the target, or else the last used one. When
  /// there is no pointer, it waits for the next one.
  ///
  /// The mouse shows the [cursor] until the end of the capture. With [hold], the
  /// capture waits when the pointer leaves the window. Without it, the capture
  /// ends there. The Escape key, a removed or disabled
  /// target, a cancelled pointer and an app that goes to the back always end
  /// it. See [HoverRecognizer.onCaptureEnd].
  void capture(
    HoverTargetEntry entry, {
    bool hold = true,
    MouseCursor cursor = MouseCursor.defer,
  }) {
    var session = _captures
        .where((s) => identical(s.capture!.owner, entry))
        .firstOrNull;
    if (session != null) {
      session.capture!.hold = hold;
      return;
    }
    session = entry.sessions.lastOrNull ?? _sessions[_last.device];
    session ??= _sessions.values.lastOrNull;
    if (session == null) {
      session = PointerSession(_noDevice)..away = true;
      _sessions[_noDevice] = session;
    }
    _endCapture(session, HoverCaptureEnd.replaced);
    _sessions[session.device] = session;
    session.capture = PointerCapture(entry, hold: hold, cursor: cursor);
    _captures.add(session);
    _guard ??= _CaptureGuard(this);

    // Flutter gave a press to the widgets under it. They lose it now.
    final down = session.down;
    if (down != null && bindingTapActive) {
      _ownCancels.add(down);
      GestureBinding.instance.cancelPointer(down);
    }
    _lookSoon(session);
    requestTicks();
  }

  void release(HoverTargetEntry entry) {
    for (final session in List.of(_captures)) {
      if (!identical(session.capture!.owner, entry)) continue;
      _endCapture(session, HoverCaptureEnd.released);
      _lookSoon(session);
    }
  }

  static const _noDevice = -0x7fffffff;
  final Set<int> _ownCancels = {};

  /// Ends of captures that the recognizers do not know yet.
  final List<(HoverTargetEntry, HoverCaptureEnd, PointerSession)> _ends = [];

  void _endCapture(PointerSession session, HoverCaptureEnd reason) {
    final capture = session.capture;
    if (capture == null) return;
    session.capture = null;
    _captures.remove(session);
    _ends.add((capture.owner, reason, session));
    if (session.away) {
      _sessions.remove(session.device);
      _needsLook.add(session);
    }
    if (_captures.isEmpty) {
      _guard?.dispose();
      _guard = null;
    }
  }

  void _endAllCaptures(HoverCaptureEnd reason) => _round(() {
    for (final session in List.of(_captures)) {
      _endCapture(session, reason);
      _needsLook.add(session);
    }
  });

  /// The capture of the pointer at this position. [event] is the event that
  /// Flutter handles now, if there is one.
  @internal
  PointerCapture? captureAt(PointerEvent? event, Offset position, int viewId) {
    if (_captures.isEmpty) return null;
    if (event != null) return _sessionOf(event)?.capture;
    for (final session in _captures) {
      if (session.position == position && session.viewId == viewId) {
        return session.capture;
      }
    }
    return null;
  }

  /// With resampling, Flutter dispatches a touch later, as another event. But it
  /// does not dispatch the events of a pointer that it cancelled, and a capture
  /// cancels its pointer. So a captured finger comes at once.
  @internal
  bool comesLater(PointerEvent e) =>
      e.kind == PointerDeviceKind.touch &&
      (e is PointerCancelEvent && _ownCancels.contains(e.pointer) ||
          captureAt(e, e.position, e.viewId) == null);

  // ── Input ──────────────────────────────────────────────────

  /// Handles one event. [path] is what Flutter finds at its position, when the
  /// caller knows it already.
  void ingest(PointerEvent e, {@internal HitTestResult? path}) {
    if (exclusiveDevice != null && e.device != exclusiveDevice) return;
    if (_mustNotLook) {
      SchedulerBinding.instance.addPostFrameCallback((_) => ingest(e));
      return;
    }
    if (e is PointerSignalEvent ||
        e is PointerPanZoomStartEvent ||
        e is PointerPanZoomUpdateEvent ||
        e is PointerPanZoomEndEvent) {
      _signal = '${e.runtimeType} (${e.kind.name})';
      requestTicks();
      return;
    }
    if (e is PointerCancelEvent && _ownCancels.remove(e.pointer)) return;
    _round(() => _handle(e, path));
    requestTicks();
  }

  void _handle(PointerEvent e, HitTestResult? path) {
    if (e is PointerRemovedEvent || e is PointerCancelEvent) {
      final session = _sessionOf(e);
      if (session == null) return;
      if (e is PointerCancelEvent) {
        _sendButton(session, e);
        _endCapture(session, HoverCaptureEnd.canceled);
        session.down = null;
        if (session.kind != PointerDeviceKind.touch) {
          _needsLook.add(session);
          return;
        }
      }
      _leave(session);
      return;
    }

    final isButton = e is PointerDownEvent || e is PointerUpEvent;
    final isMotion =
        e is PointerHoverEvent ||
        e is PointerMoveEvent ||
        e is PointerAddedEvent && e.kind != PointerDeviceKind.touch;
    if (!isMotion && !isButton) return;

    final session = _record(e);
    if (e is PointerDownEvent) session.down = e.pointer;
    if (e is PointerUpEvent) session.down = null;

    if (session.capture case final capture? when !capture.hold) {
      if (!_isInWindow(e)) _endCapture(session, HoverCaptureEnd.pointerLeft);
    }
    _look(session, path);
    if (isMotion) {
      for (final entry in List.of(session.stack)) {
        final c = _context(entry, session);
        for (final r in List.of(entry.recognizers)) {
          _call(r, () => r.onSample(c));
        }
      }
    } else {
      _sendButton(session, e);
      // A finger that is up is nowhere.
      if (e is PointerUpEvent && e.kind == PointerDeviceKind.touch) {
        _leave(session);
      }
    }
  }

  void _sendButton(PointerSession session, PointerEvent e) {
    for (final entry in List.of(session.stack)) {
      final c = _context(entry, session);
      for (final r in List.of(entry.recognizers)) {
        _call(r, () => r.onButton(e, c));
      }
    }
  }

  void _leave(PointerSession session) {
    session
      ..down = null
      ..away = true
      ..motion = MotionTracker()
      ..speed = 0;
    if (session.capture case final capture?) {
      if (capture.hold) return;
      _endCapture(session, HoverCaptureEnd.pointerLeft);
    }
    _sessions.remove(session.device);
    _needsLook.add(session);
  }

  PointerSession? _sessionOf(PointerEvent e) {
    if (e is PointerCancelEvent) {
      // Flutter can cancel a pointer itself. Then only the pointer id is
      // correct: the device and the position are 0.
      for (final session in _sessions.values) {
        if (session.down == e.pointer) return session;
      }
    }
    final session = _sessions[e.device];
    if (session != null || e is PointerRemovedEvent) return session;
    for (final waiting in _captures) {
      if (waiting.away) return waiting;
    }
    return null;
  }

  bool _isInWindow(PointerEvent e) => RendererBinding.instance.renderViews.any(
    (view) =>
        view.flutterView.viewId == e.viewId && view.size.contains(e.position),
  );

  /// Adds the event to the motion of its session.
  PointerSession _record(PointerEvent e) {
    final arrival = now;
    if (arrival < _lastEventT) {
      // Only a replaced [clock] can go back.
      _eventClock.reset();
      for (final session in _sessions.values) {
        session.motion = MotionTracker();
      }
    }
    // The engine time can be earlier than [now] when the event had to wait for
    // a slow frame.
    final time = _eventClock.toEngine(
      e.timeStamp.inMicroseconds / Duration.microsecondsPerSecond,
      arrival,
    );
    final session = _sessionOf(e) ?? PointerSession(e.device);
    if (session.device != e.device) {
      _sessions.remove(session.device);
      session.device = e.device;
    }
    _sessions[e.device] = session;
    final isNew = session.position == null || session.away;
    session
      ..away = false
      ..kind = e.kind
      ..viewId = e.viewId
      ..position = e.position;
    session.motion.add(e.position, time);
    session.speed = session.motion.speedAt(time);
    if (isNew || (e.position - session.anchor).distance > dwellRadius) {
      session
        ..anchor = e.position
        ..stillSince = time
        ..abruptStop = session.motion.abruptStop;
    }
    _last = session;
    _lastEventT = arrival;
    _eventTimes.add(arrival);
    return session;
  }

  // ── Rounds ─────────────────────────────────────────────────

  final Set<PointerSession> _needsLook = {};
  bool _inRound = false;

  /// Runs [action], then everything that follows from it. A recognizer can
  /// call the engine again. That starts no second round in the first one.
  void _round(VoidCallback action) {
    if (_inRound) return action();
    _inRound = true;
    try {
      action();
      for (var i = 0; _needsLook.isNotEmpty || _ends.isNotEmpty; i++) {
        if (i == 32) {
          _needsLook.clear();
          _ends.clear();
          throw FlutterError(
            'The hover recognizers start and end captures without an end.',
          );
        }
        _sendEnds();
        final sessions = List.of(_needsLook);
        _needsLook.clear();
        for (final session in sessions) {
          _look(session, null);
        }
      }
    } catch (error, stack) {
      _report(error, stack, 'while the hover engine handled the pointer');
    } finally {
      _inRound = false;
    }
  }

  /// Looks now, or after the frame when Flutter builds or paints one.
  void _lookSoon(PointerSession session) {
    _needsLook.add(session);
    if (_mustNotLook) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _round(() {}));
    } else {
      _round(() {});
    }
  }

  void _sendEnds() {
    final ends = List.of(_ends);
    _ends.clear();
    for (final (entry, reason, session) in ends) {
      final c = _context(entry, session);
      for (final r in List.of(entry.recognizers)) {
        _call(r, () => r.onCaptureEnd(reason, c));
      }
    }
  }

  void _call(HoverRecognizer recognizer, VoidCallback callback) {
    try {
      callback();
    } catch (error, stack) {
      _report(error, stack, 'in ${recognizer.runtimeType}');
    }
  }

  void _report(Object error, StackTrace stack, String where) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'vin_hover_engine',
          context: ErrorDescription(where),
        ),
      );

  // ── Hit test ───────────────────────────────────────────────

  /// True when a target here is out of reach for Flutter: the pointer is only
  /// in its extended area, or outside one of its parents.
  @internal
  bool needsPressPath(Offset position, int viewId) {
    if (_mustNotLook) return false;
    for (final hit in _hitsAt(position, viewId)) {
      if (hit.distance > 0 || !_map.isInsideParents(hit.target, position)) {
        return true;
      }
    }
    return false;
  }

  /// Puts the top target in front of the [result], when Flutter does not find
  /// it. [normal] is what Flutter finds.
  @internal
  void addPressPath(
    HitTestResult result,
    Offset position,
    int viewId,
    HitTestResult normal,
  ) {
    final top = _resolve(_hitsAt(position, viewId), normal).firstOrNull;
    if (top == null || normal.path.any((e) => identical(e.target, top.box))) {
      return;
    }
    addSkippedPath(result, top.box, position, normal);
  }

  /// Between the build and the paint of a frame, nothing has a valid place.
  bool get _mustNotLook =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  List<SpatialHit> _hitsAt(Offset position, int viewId) {
    if (_positionsAreOld) {
      _positionsAreOld = false;
      _map.refresh();
    }
    final hits = <SpatialHit>[];
    _map.hitTest(position, viewId, (hit) {
      if ((hit.target as HoverTargetEntry).enabled) hits.add(hit);
    });
    return hits;
  }

  /// The targets that get the pointer, the top one first. [path] is what
  /// Flutter finds here: it knows what is really on top, for example a dialog.
  List<HoverTargetEntry> _resolve(List<SpatialHit> hits, HitTestResult path) {
    final direct = <HoverTargetEntry>[];
    final near = <SpatialHit>[];
    for (final hit in hits) {
      if (isBlocked(hit.target.box, path, direct: hit.distance == 0)) continue;
      if (hit.distance == 0) {
        direct.add(hit.target as HoverTargetEntry);
      } else {
        near.add(hit);
      }
    }
    direct.sort((a, b) {
      if (identical(a, b)) return 0;
      return isAbove(a.box, b.box) ? -1 : 1;
    });
    if (near.isEmpty) return direct;

    // A direct hit wins against an extended one, but an icon in a card wins
    // against the card. The same is true for an icon in a group.
    final stack = direct;
    while (true) {
      final top = stack.firstOrNull;
      SpatialHit? next;
      for (final hit in near) {
        if (identical(hit.target, top) ||
            top != null && !isInside(hit.target.box, top.box)) {
          continue;
        }
        if (next == null ||
            hit.distance < next.distance ||
            hit.distance == next.distance &&
                isAbove(hit.target.box, next.target.box)) {
          next = hit;
        }
      }
      if (next == null) return stack;
      stack.insert(0, next.target as HoverTargetEntry);
    }
  }

  void _look(PointerSession session, HitTestResult? path) {
    if (session.capture case final capture?) {
      if (!_entries.contains(capture.owner)) {
        _endCapture(session, HoverCaptureEnd.targetRemoved);
      } else if (!capture.owner.enabled) {
        _endCapture(session, HoverCaptureEnd.targetDisabled);
      }
    }
    var next = const <HoverTargetEntry>[];
    final position = session.position;
    if (session.capture case final capture?) {
      next = [capture.owner];
    } else if (position != null && !session.away) {
      final hits = _hitsAt(position, session.viewId);
      if (hits.isNotEmpty) {
        next = _resolve(hits, path ?? _flutterPath(position, session.viewId));
      }
    }

    // First the state of all targets, then the callbacks. So each callback sees
    // the new state.
    final before = session.stack;
    session.stack = next;
    final left = [
      for (final e in before)
        if (!next.contains(e)) e,
    ];
    for (final e in left) {
      e.sessions.remove(session);
    }
    for (final e in next) {
      if (identical(e.sessions.lastOrNull, session)) continue;
      e.sessions
        ..remove(session)
        ..add(session);
    }
    // Out from the inner target to the outer one, in from the outer one to the
    // inner one.
    for (final e in left) {
      _sendEnterAndExit(e, session);
    }
    for (final e in next.reversed) {
      _sendEnterAndExit(e, session);
    }
  }

  HitTestResult _flutterPath(Offset position, int viewId) {
    final result = HitTestResult();
    final hitTest = flutterHitTest ?? RendererBinding.instance.hitTestInView;
    hitTest(result, position, viewId);
    return result;
  }

  /// The recognizers can change while the pointer is on the target, so compare
  /// who knows about the pointer with who must know.
  void _sendEnterAndExit(HoverTargetEntry entry, PointerSession session) {
    final wanted = entry.inside ? entry.recognizers : const <HoverRecognizer>[];
    final entered = entry.entered;
    if (listEquals(wanted, entered)) return;
    entry.entered = List.of(wanted);
    final c = _context(entry, session);
    for (final r in entered) {
      if (!wanted.contains(r)) _call(r, () => r.onExit(c));
    }
    for (final r in entry.entered) {
      if (!entered.contains(r)) _call(r, () => r.onEnter(c));
    }
  }

  HoverContext _context(HoverTargetEntry entry, PointerSession session) {
    final captured = identical(session.capture?.owner, entry);
    final isHere = entry.sessions.contains(session);
    var local = Offset.zero;
    if (session.position case final position?) {
      local = _map.globalToLocal(entry, position) ?? local;
    }
    return HoverContext(
      now: now,
      global: session.position ?? Offset.zero,
      local: local,
      inside: captured
          ? entry.box.hasSize && entry.box.size.contains(local)
          : isHere,
      covered: isHere && !identical(session.stack.first, entry),
      captured: captured,
      speed: session.speed,
      stillSince: session.stillSince,
      abruptStop: session.abruptStop,
      kind: session.kind,
      device: session.device,
    );
  }

  // ── Clock ──────────────────────────────────────────────────

  void requestTicks() {
    if (_entries.isEmpty) return;
    final ticker = _ticker ??= Ticker(_tick, debugLabel: 'HoverEngine');
    if (!ticker.isActive) ticker.start();
  }

  void _tick(Duration _) {
    final t = now;
    while (_eventTimes.isNotEmpty && t - _eventTimes.first > 1) {
      _eventTimes.removeAt(0);
    }
    for (final session in _sessions.values) {
      session.speed = session.motion.speedAt(t);
    }

    var wants = false;
    _round(() {
      for (final e in List.of(_entries)) {
        final active = e.recognizers.where((r) => r.wantsTicks).toList();
        if (active.isEmpty) continue;
        wants = true;
        final c = _context(e, e.sessions.lastOrNull ?? _last);
        for (final r in active) {
          _call(r, () => r.onTick(c));
        }
      }
    });

    stats.value = HoverStats(
      speed: _last.speed,
      rate: _eventTimes.length,
      abruptStop: _last.abruptStop,
      kind: _last.kind?.name ?? '-',
      signal: _signal,
      targets: [for (final e in _last.stack) e.debugName],
      captured: captured?.debugName,
    );

    if (!wants && t - _lastEventT > 0.3) _ticker?.stop();
  }
}

/// Ends the captures when the user goes to another app or presses Escape. It
/// exists only while there is a capture.
class _CaptureGuard with WidgetsBindingObserver {
  _CaptureGuard(this._engine) : _focus = FocusManager.instance {
    WidgetsBinding.instance.addObserver(this);
    _focus.addEarlyKeyEventHandler(_onKey);
  }

  final HoverEngine _engine;
  final FocusManager _focus;

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.removeEarlyKeyEventHandler(_onKey);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _engine._endAllCaptures(HoverCaptureEnd.focusLost);
    }
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _engine._endAllCaptures(HoverCaptureEnd.escape);
    return KeyEventResult.handled;
  }
}
