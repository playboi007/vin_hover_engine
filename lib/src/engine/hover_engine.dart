import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../arena/target_contact.dart';
import '../input/clock_offset.dart';
import '../input/motion.dart';
import '../input/native_pressure.dart';
import '../input/pressure_lane.dart';
import '../output/hover_controller.dart';
import '../output/hover_event.dart';
import '../output/hover_state.dart';
import '../recognizers/hover_recognizer.dart';
import '../spatial/space_map.dart';
import 'hover_stats.dart';
import 'hover_target_entry.dart';
import 'pointer_session.dart';
import 'press_path.dart';
import 'target_finder.dart';

/// The hover engine. One instance for the full app.
///
/// It owns:
/// * the input (from `HoverBindingMixin`, or a global route as a fallback),
/// * the targets and the hit test,
/// * one session for each pointer, with its capture,
/// * one clock for all recognizers.
///
/// It looks for the targets at a pointer at each event, and after each frame,
/// because the content can move under a pointer that rests. It never looks
/// during build, layout or paint. While nothing happens it does nothing: it
/// asks for no frames, and it has at most one timer.
class HoverEngine {
  HoverEngine._();

  static final HoverEngine instance = HoverEngine._();
  static final Stopwatch _stopwatch = Stopwatch()..start();

  /// Time source in seconds. A widget test uses the clock of the test, so
  /// `tester.pump(duration)` also moves the time of the engine.
  double Function() clock = _readClock;
  double get now => clock();

  static double _readClock() {
    double? testTime;
    assert(() {
      final clock = GestureBinding.instance.samplingClock;
      if (clock.runtimeType != SamplingClock) {
        testTime = clock.now().microsecondsSinceEpoch / 1e6;
      }
      return true;
    }());
    return testTime ?? _stopwatch.elapsedMicroseconds / 1e6;
  }

  /// Pixels the pointer can drift and still count as a rest.
  double dwellRadius = 6;

  /// When set, the engine ignores all other devices. A self-test in a running
  /// app can use it.
  int? exclusiveDevice;

  /// Values of the last used pointer, for a debug view.
  ValueListenable<HoverStats> get stats => _stats;
  final HoverStatsNotifier _stats = HoverStatsNotifier();

  /// Set by `HoverBindingMixin`. When false, the engine uses a global route.
  @internal
  bool bindingTapActive = false;
  bool _routeInstalled = false;

  final Set<HoverTargetEntry> _entries = Set.identity();
  final TargetFinder _finder = TargetFinder();
  bool _watchesFrames = false;

  /// The hit test of Flutter, without the targets that the engine adds.
  @internal
  set flutterHitTest(
    void Function(HitTestResult result, Offset position, int viewId) value,
  ) => _finder.flutterHitTest = value;

  final Map<SessionKey, PointerSession> _sessions = {};

  /// The session of the last event. It stays here after its end.
  PointerSession _last = PointerSession(_noKey);

  /// One clock for all devices, because Flutter has one.
  final ClockOffset _eventClock = ClockOffset();
  double _lastEventT = -1;

  // ── Registry ───────────────────────────────────────────────

  @internal
  void register(HoverTargetEntry entry) {
    _entries.add(entry);
    _finder.map.add(entry);
    _start();
  }

  @internal
  void registerRegion(HoverRegionEntry region) {
    _finder.map.add(region);
    _start();
  }

  void _start() {
    _finder.positionsAreOld = true;
    if (!_watchesFrames) {
      _watchesFrames = true;
      // This runs after the paint of the frame, because Flutter registered its
      // own callback before.
      SchedulerBinding.instance.addPersistentFrameCallback(_afterPaint);
      listenToNativePressure(
        (time, pressure, stage) =>
            addPressure(pressure, stage: stage, time: time),
      );
    }
    if (!bindingTapActive && !_routeInstalled) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onRoute);
      _routeInstalled = true;
    }
    _forgetLastTest();
  }

  /// Each widget test starts with a new mouse tracker. The pointers of the last
  /// test are gone. A pointer can come before the first target, so each event
  /// needs this too.
  void _forgetLastTest() {
    final tracker = RendererBinding.instance.mouseTracker;
    if (identical(tracker, _mouseTracker)) return;
    _mouseTracker = tracker;
    _sessions.clear();
    _captures.clear();
    _guard?.dispose();
    _guard = null;
    _last = PointerSession(_noKey);
    _eventClock.reset();
    _lastEventT = -1;
    _timer?.cancel();
    _timerAt = double.infinity;
    _pressure.reset();
    _pressureTimer?.cancel();
    _pressureTimer = null;
  }

  MouseTracker? _mouseTracker;

  /// The exit of a hovered target comes after the frame. If the target only
  /// moved to another parent, it is registered again before that.
  @internal
  void unregister(HoverTargetEntry entry) {
    _entries.remove(entry);
    _finder.map.remove(entry);
  }

  @internal
  void unregisterRegion(HoverRegionEntry region) => _finder.map.remove(region);

  /// Each paint of a target calls this. It is the only sign that a target moved
  /// inside its layer.
  @internal
  void markMoved(SpatialTarget target) => _finder.map.markMoved(target);

  void _onRoute(PointerEvent e) {
    if (!bindingTapActive) ingest(e);
  }

  void _afterPaint(Duration _) {
    _finder.positionsAreOld = true;
    if (_sessions.isEmpty) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _round(() => _needsLook.addAll(_sessions.values));
    }, debugLabel: 'HoverEngine.look');
  }

  // ── Capture ────────────────────────────────────────────────

  /// The target of the newest capture.
  @internal
  HoverTargetEntry? get captured => _captures.lastOrNull?.capture!.owner;

  /// The sessions with a capture, the newest one last.
  final List<PointerSession> _captures = [];
  _CaptureGuard? _guard;

  /// See `HoverController.capture`. A recognizer captures its own [session].
  @internal
  PointerCapture capture(
    HoverTargetEntry entry, {
    PointerSession? session,
    bool hold = true,
    MouseCursor cursor = MouseCursor.defer,
  }) {
    for (final old in _captures) {
      if (!identical(old.capture!.owner, entry)) continue;
      if (session != null && !identical(session, old)) continue;
      return old.capture!..hold = hold;
    }
    session ??= entry.contacts.where((c) => c.isOn).lastOrNull?.session;
    session ??= _sessions[_last.key] ?? _sessions.values.lastOrNull;
    if (session == null) {
      session = PointerSession(_noKey)..isAway = true;
      _sessions[_noKey] = session;
    }
    _endCapture(session, HoverEnd.replaced);
    _sessions[session.key] = session;
    final capture = PointerCapture(entry, hold: hold, cursor: cursor);
    session.capture = capture;
    _captures.add(session);
    _guard ??= _CaptureGuard(this);

    // Flutter gave a press to the widgets under it. They lose it now.
    final down = session.down;
    if (down != null && bindingTapActive) {
      _ownCancels.add(down);
      GestureBinding.instance.cancelPointer(down);
    }
    _lookSoon(session);
    return capture;
  }

  @internal
  void release(
    HoverTargetEntry entry, {
    PointerSession? session,
    HoverEnd reason = HoverEnd.released,
  }) {
    for (final old in List.of(_captures)) {
      if (!identical(old.capture!.owner, entry)) continue;
      if (session != null && !identical(session, old)) continue;
      _endCapture(old, reason);
      _lookSoon(old);
    }
  }

  /// Not a real pointer.
  static const SessionKey _noKey = (isTouch: true, id: -1);
  final Set<int> _ownCancels = {};

  /// Ends of captures that the recognizers do not know yet.
  final List<(PointerCapture, HoverEnd, PointerSession)> _ends = [];

  void _endCapture(PointerSession session, HoverEnd reason) {
    final capture = session.capture;
    if (capture == null) return;
    session.capture = null;
    _captures.remove(session);
    _ends.add((capture, reason, session));
    if (session.isAway) {
      _sessions.remove(session.key);
      _needsLook.add(session);
    }
    if (_captures.isEmpty) {
      _guard?.dispose();
      _guard = null;
    }
  }

  void _endAllCaptures(HoverEnd reason) => _round(() {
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
  @internal
  void ingest(PointerEvent e, {HitTestResult? path}) {
    if (exclusiveDevice != null && e.device != exclusiveDevice) return;
    if (_mustNotLook) {
      SchedulerBinding.instance.addPostFrameCallback((_) => ingest(e));
      return;
    }
    _forgetLastTest();
    if (e is PointerSignalEvent ||
        e is PointerPanZoomStartEvent ||
        e is PointerPanZoomUpdateEvent ||
        e is PointerPanZoomEndEvent) {
      _stats.signal = '${e.runtimeType} (${e.kind.name})';
      _round(() {
        // Who scrolls does not rest.
        for (final session in _sessions.values) {
          if (session.kind == PointerDeviceKind.touch) continue;
          session
            ..restSince = now
            ..abruptStop = false;
          _needsUpdate.add(session);
        }
      });
      return;
    }
    if (e is PointerCancelEvent && _ownCancels.remove(e.pointer)) return;
    _round(() => _handle(e, path));
  }

  void _handle(PointerEvent e, HitTestResult? path) {
    if (e is PointerRemovedEvent || e is PointerCancelEvent) {
      final session = _sessionOf(e);
      if (session == null) return;
      if (e is PointerCancelEvent) {
        _sendButton(session, e);
        _endCapture(session, HoverEnd.canceled);
        session.down = null;
        if (session.kind != PointerDeviceKind.touch) {
          _needsLook.add(session);
          return;
        }
        session.isCanceled = true;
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
    _sureUntil = session.movedAt;
    if (e is PointerDownEvent) session.down = e.pointer;
    if (e is PointerUpEvent) session.down = null;
    // The end of a drag is no flick.
    if (isButton) session.abruptStop = false;

    if (session.capture case final capture? when !capture.hold) {
      if (!_isInWindow(e)) _endCapture(session, HoverEnd.pointerLeft);
    }
    _find([session], path);
    _update([session], session.movedAt);
    if (!isButton) return;
    _sendButton(session, e);
    if (e is PointerUpEvent && e.kind == PointerDeviceKind.touch) {
      // A finger that is up is nowhere.
      _leave(session);
    } else {
      _needsUpdate.add(session);
    }
  }

  void _sendButton(PointerSession session, PointerEvent e) {
    for (final contact in List.of(session.contacts.values)) {
      if (contact.isOn) contact.button(e);
    }
  }

  void _leave(PointerSession session) {
    session
      ..down = null
      ..isAway = true
      ..motion = MotionTracker()
      ..speed = 0;
    if (session.capture case final capture?) {
      if (capture.hold) return;
      _endCapture(session, HoverEnd.pointerLeft);
    }
    _sessions.remove(session.key);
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
    final session = _sessions[PointerSession.keyOf(e)];
    if (session != null || e is PointerRemovedEvent) return session;
    for (final waiting in _captures) {
      if (waiting.isAway) return waiting;
    }
    return null;
  }

  bool _isInWindow(PointerEvent e) => RendererBinding.instance.renderViews.any(
    (view) =>
        view.flutterView.viewId == e.viewId && view.size.contains(e.position),
  );

  /// Adds the event to the motion of its session.
  PointerSession _record(PointerEvent e) {
    final arrival = _arrival();
    // The engine time can be earlier than [now] when the event had to wait for
    // a slow frame.
    final time = _eventClock.toEngine(
      e.timeStamp.inMicroseconds / Duration.microsecondsPerSecond,
      arrival,
    );
    final session = _sessionOf(e) ?? PointerSession.of(e);
    final key = PointerSession.keyOf(e);
    if (session.key != key) {
      // A capture waited for the next pointer.
      _sessions.remove(session.key);
      session.key = key;
    }
    _sessions[key] = session;
    final isNew = session.position == null || session.isAway;
    session
      ..isAway = false
      ..kind = e.kind
      ..device = e.device
      ..viewId = e.viewId
      ..position = e.position
      ..movedAt = time;
    session.motion.add(e.position, time);
    if (!session.isMouse) session.readPressure(e);
    if (isNew || (e.position - session.anchor).distance > dwellRadius) {
      session
        ..anchor = e.position
        ..restSince = time
        ..rests += 1
        ..velocity = session.motion.velocityAt(time)
        ..abruptStop = session.motion.abruptStop;
    } else if (session.abruptStop && time - session.restSince <= _settleTime) {
      // The last small steps show that a normal movement got slower. After that
      // time, it is only a hand that shakes.
      session.abruptStop = session.motion.abruptStop;
    }
    _last = session;
    _stats.addEvent(arrival);
    return session;
  }

  /// The time now, for something that arrives now.
  double _arrival() {
    final time = now;
    if (time < _lastEventT) {
      // Only a replaced [clock] can go back.
      _eventClock.reset();
      _pressure.reset();
      for (final session in _sessions.values) {
        session.motion = MotionTracker();
      }
    }
    return _lastEventT = time;
  }

  /// In a simulation, no normal movement of 200 ms or more looks like a sudden
  /// stop with this limit. A larger one misses more stops of a hand that shakes.
  static const _settleTime = .0161;

  // ── Pressure ───────────────────────────────────────────────

  final PressureLane _pressure = PressureLane();
  Timer? _pressureTimer;

  /// Without a button, a pressure that is older than this is over.
  static const _pressureLasts = .1;

  /// Tells how hard the mouse or the trackpad presses now. On macOS, the plugin
  /// calls this. Use it in a test, or for another device that Flutter does not
  /// know.
  ///
  /// See `HoverState.pressure` for the values. The [time] is the timestamp of
  /// the source in seconds. Its clock can start at any value. Without it, the
  /// value is from now.
  void addPressure(double pressure, {required int stage, double? time}) {
    _forgetLastTest();
    final arrival = _arrival();
    _pressure.add(time ?? arrival, arrival, pressure.clamp(0.0, 1.0), stage);
    // Pointer events that wait in the same queue come first, because each of
    // them needs the pressure of its own time.
    _pressureTimer ??= Timer(Duration.zero, () {
      _pressureTimer = null;
      final session = _last.isMouse
          ? _last
          : _sessions.values.where((s) => s.isMouse).lastOrNull;
      if (session != null) _round(() => _needsUpdate.add(session));
    });
  }

  /// Sets the pressure of a mouse at the engine time [time].
  void _readPressure(PointerSession session, double time) {
    _pressure.moveTo(time);
    if (session.down == null &&
        time > _pressure.since + _pressureLasts - timeError) {
      _pressure.clear();
    }
    session
      ..pressure = _pressure.pressure
      ..stage = _pressure.stage;
  }

  // ── Rounds ─────────────────────────────────────────────────

  /// Sessions that need a new hit test.
  final Set<PointerSession> _needsLook = {};

  /// Sessions where only the time or a recognizer changed.
  final Set<PointerSession> _needsUpdate = {};

  /// Targets with a new state, and the events that nobody has yet.
  final Set<HoverTargetEntry> _changed = {};
  final List<(HoverController, HoverEvent)> _events = [];
  bool _inRound = false;

  /// No movement before this time is missing. While the app is busy, events
  /// wait. Each event knows only what happened before it. The timer knows what
  /// happened before it was due, because it waits behind the older events. A
  /// round with another reason, for example a frame, knows nothing: it is null.
  @internal
  double? get sureUntil => _sureUntil;
  double? _sureUntil;

  bool get _hasWork =>
      _needsLook.isNotEmpty ||
      _needsUpdate.isNotEmpty ||
      _ends.isNotEmpty ||
      _changed.isNotEmpty ||
      _events.isNotEmpty;

  /// Runs [action], then everything that follows from it. A recognizer and an
  /// event listener can call the engine again. That starts no second round in
  /// the first one.
  void _round(VoidCallback action) {
    if (_inRound) return action();
    _inRound = true;
    try {
      action();
      for (var i = 0; _hasWork; i++) {
        if (i == 32) {
          _needsLook.clear();
          _needsUpdate.clear();
          _ends.clear();
          _changed.clear();
          _events.clear();
          throw FlutterError(
            'The hover recognizers start and end each other without an end.',
          );
        }
        _sendEnds();
        final looks = List.of(_needsLook);
        final updates = {..._needsUpdate, ...looks};
        _needsLook.clear();
        _needsUpdate.clear();
        _find(looks);
        _update(updates, now);
        // An end that is still open changes the state too.
        if (_ends.isEmpty) _publish();
      }
    } catch (error, stack) {
      report(error, stack, 'while the hover engine handled the pointer');
    } finally {
      _inRound = false;
      _sureUntil = null;
      _stats.update(_last, captured, now);
      updateClock();
    }
  }

  /// First all states, then the events in order. So a listener finds the new
  /// state everywhere.
  void _publish() {
    final changed = List.of(_changed);
    _changed.clear();
    for (final entry in changed) {
      final controller = entry.controller;
      if (controller == null) continue;
      // The controller can belong to another target already.
      final target = controller.entry ?? entry;
      controller.publish(_stateOf(target, controller.state.value));
      if (controller.hasProgress) {
        _publishProgress(target, controller, _sureUntil ?? now);
      }
    }
    final events = List.of(_events);
    _events.clear();
    for (final (controller, event) in events) {
      controller.send(event);
    }
  }

  HoverState _stateOf(HoverTargetEntry entry, HoverState before) {
    final contact = entry.mainContact;
    if (contact == null) {
      // A glow that fades out needs the last position.
      return HoverState(local: before.local, global: before.global);
    }
    final c = contact.context;
    var proximity = 0.0;
    for (final contact in entry.contacts) {
      proximity = math.max(proximity, contact.proximity);
    }
    return HoverState(
      isHovered: contact.isOn,
      isTop: contact.isTop,
      isPressed: c.isPressed,
      pressure: c.pressure,
      stage: c.stage,
      isCaptured: c.isCaptured,
      owner: contact.owner,
      proximity: proximity,
      distance: c.distance,
      local: c.local,
      global: c.global,
      speed: c.speed,
    );
  }

  void _publishProgress(
    HoverTargetEntry entry,
    HoverController controller,
    double time,
  ) => controller.publishProgress((recognizer) {
    var progress = 0.0;
    for (final contact in entry.contacts) {
      progress = math.max(progress, contact.progressOf(recognizer, time));
    }
    return progress;
  });

  /// Runs [action], which can change the owner or the output of this contact.
  @internal
  void act(TargetContact contact, VoidCallback action) => _soon(() {
    _changed.add(contact.entry);
    action();
  });

  @internal
  void send(HoverTargetEntry entry, HoverEvent event) {
    final controller = entry.controller;
    if (controller == null) return;
    _events.add((controller, event));
    if (!_inRound) _soon(() {});
  }

  /// See `HoverController.start`.
  @internal
  bool start(HoverTargetEntry entry, Type recognizer) {
    final contact = entry.contacts
        .where((c) => c.canStart(recognizer))
        .lastOrNull;
    if (contact == null) return false;
    act(contact, () {
      contact.start(recognizer);
      _needsUpdate.add(contact.session);
    });
    return true;
  }

  /// See `HoverController.stop`.
  @internal
  void stop(HoverTargetEntry entry) {
    for (final contact in List.of(entry.contacts)) {
      act(contact, contact.stop);
    }
    release(entry);
  }

  /// Now, or after the frame when Flutter builds or paints one.
  void _soon(VoidCallback action) {
    if (_mustNotLook) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _round(action));
    } else {
      _round(action);
    }
  }

  void _lookSoon(PointerSession session) {
    _needsLook.add(session);
    _soon(() {});
  }

  void _sendEnds() {
    // A callback can add a new end. It waits for the next round, so an endless
    // chain stops there.
    final ends = List.of(_ends);
    _ends.clear();
    for (final (capture, reason, session) in ends) {
      final entry = capture.owner;
      _changed.add(entry);
      var contact = session.contacts[entry];
      if (contact == null) {
        // It ended before its first look, or no pointer came.
        final place = _capturedPlace(session, entry);
        contact = TargetContact(entry, session, place)
          ..place(place, isOn: false, isTop: false, since: now);
      }
      contact.captureEnded(capture, reason);
      contact.emit(CaptureEnded(contact.context, reason));
    }
  }

  @internal
  void report(Object error, StackTrace stack, String where) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'vin_hover_engine',
          context: ErrorDescription(where),
        ),
      );

  // ── Hit test ───────────────────────────────────────────────

  /// True when Flutter alone does not find a target here.
  @internal
  bool needsPressPath(Offset position, int viewId) =>
      !_mustNotLook && _finder.needsPressPath(position, viewId);

  /// Puts the top target in front of the [result], when Flutter does not find
  /// it. [normal] is what Flutter finds.
  @internal
  void addPressPath(
    HitTestResult result,
    Offset position,
    int viewId,
    HitTestResult normal,
  ) {
    final top = _finder.topAt(position, viewId, normal);
    if (top == null || normal.path.any((e) => identical(e.target, top.box))) {
      return;
    }
    addSkippedPath(result, top.box, position, normal);
  }

  /// Between the build and the paint of a frame, nothing has a valid place.
  bool get _mustNotLook =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  /// Finds the targets at these pointers. [path] is what Flutter finds, when the
  /// caller knows it already.
  void _find(List<PointerSession> sessions, [HitTestResult? path]) {
    if (sessions.isEmpty) return;
    for (final session in sessions) {
      final capture = session.capture;
      if (capture == null) continue;
      if (!_entries.contains(capture.owner)) {
        _endCapture(session, HoverEnd.targetRemoved);
      } else if (!capture.owner.enabled) {
        _endCapture(session, HoverEnd.targetDisabled);
      }
    }
    // Before the recognizers of the old owner are gone.
    _sendEnds();
    for (final session in sessions) {
      final position = session.position;
      session.places =
          position == null || session.isAway || session.capture != null
          ? const []
          : _finder.find(position, session.viewId, path);
    }
  }

  /// Tells the targets where the pointers are, and what time it is. [since] is
  /// the engine time of the movement that is the reason.
  void _update(Iterable<PointerSession> sessions, double since) {
    // First the places of all pointers in all targets, then the callbacks. So
    // each callback sees the new situation, and a target with two pointers gets
    // no exit when one of them replaces the other.
    final all = [
      for (final session in sessions)
        if (_place(session, since) case final before?) (session, before),
    ];
    // Out from the inner target to the outer one, in from the outer one to the
    // inner one.
    for (final (session, before) in all) {
      for (final contact in before.values) {
        if (session.contacts.containsKey(contact.entry)) {
          contact.leave(HoverEnd.exited);
        } else {
          contact.end(_reasonToLeave(contact.entry, session));
        }
      }
    }
    for (final (session, _) in all) {
      for (final contact in session.contacts.values.toList().reversed) {
        contact.update();
      }
    }
  }

  HoverEnd _reasonToLeave(HoverTargetEntry entry, PointerSession session) {
    if (!_entries.contains(entry)) return HoverEnd.targetRemoved;
    if (!entry.enabled) return HoverEnd.targetDisabled;
    return session.isCanceled ? HoverEnd.canceled : HoverEnd.exited;
  }

  /// Sets the new contacts of a pointer. Returns the old ones, or null when
  /// there is nothing to do.
  Map<HoverTargetEntry, TargetContact>? _place(
    PointerSession session,
    double since,
  ) {
    var places = session.places;
    if (session.capture case final capture? when session.position != null) {
      places = [_capturedPlace(session, capture.owner)];
    }
    if (session.isMouse) _readPressure(session, since);
    final before = session.contacts;
    if (places.isEmpty && before.isEmpty) return null;
    session.speed = session.motion.speedAt(since);

    final next = Map<HoverTargetEntry, TargetContact>.identity();
    session.contacts = next;
    for (final (i, place) in places.indexed) {
      final entry = place.entry;
      final contact = before[entry] ?? TargetContact(entry, session, place);
      next[entry] = contact;
      final isOn = place.isOn || session.capture != null;
      contact.place(place, isOn: isOn, isTop: isOn && i == 0, since: since);
      entry.contacts
        ..remove(contact)
        ..add(contact);
      _changed.add(entry);
    }
    for (final contact in before.values) {
      final entry = contact.entry;
      if (next.containsKey(entry)) continue;
      final position = session.position ?? Offset.zero;
      final local = _finder.map.globalToLocal(entry, position);
      contact.place(
        TargetPlace(
          entry,
          local ?? contact.context.local,
          double.infinity,
          isOn: false,
        ),
        isOn: false,
        isTop: false,
        since: since,
      );
      _changed.add(entry);
    }
    return before;
  }

  TargetPlace _capturedPlace(PointerSession session, HoverTargetEntry entry) {
    final position = session.position;
    final local = position == null
        ? null
        : _finder.map.globalToLocal(entry, position);
    if (local == null) {
      return TargetPlace(entry, Offset.zero, double.infinity, isOn: false);
    }
    final distance = entry.box.size.contains(local)
        ? 0.0
        : SpaceMap.distanceTo(Offset.zero & entry.box.size, local);
    return TargetPlace(
      entry,
      local,
      distance,
      isOn:
          entry.box.size.contains(local) ||
          entry.reach > 0 && distance <= entry.reach,
    );
  }

  // ── Clock ──────────────────────────────────────────────────

  Timer? _timer;
  double _timerAt = double.infinity;
  double _deadline = double.infinity;
  Ticker? _ticker;

  /// Sets the one timer to the next moment when something can change without an
  /// event. Asks for frames only while somebody watches a progress. A widget can
  /// start to watch during a build, so this must not call a listener.
  @internal
  void updateClock() {
    if (_inRound) return;
    final time = now;
    var next = double.infinity;
    var isWatched = _stats.isWatched && _stats.isRecent(time);
    for (final session
        in _entries.isEmpty ? const <PointerSession>[] : _sessions.values) {
      if (session.isMouse && session.isPressing && session.down == null) {
        next = math.min(next, _pressure.since + _pressureLasts);
      }
      if (session.contacts.isEmpty) continue;
      if (session.speed > 0) {
        next = math.min(next, session.movedAt + MotionTracker.window);
      }
      for (final contact in session.contacts.values) {
        next = math.min(next, contact.deadline);
        isWatched |= contact.isWatched;
      }
    }
    _deadline = next;
    // A timer that is too early only sets the next one. So a moving pointer
    // does not make a new timer for each event.
    if (next < _timerAt || next == double.infinity) {
      _timer?.cancel();
      _timer = null;
      _timerAt = double.infinity;
      if (next != double.infinity) _startTimer(next - time);
    }
    if (isWatched && _entries.isNotEmpty) {
      final ticker = _ticker ??= Ticker(_tick, debugLabel: 'HoverEngine');
      if (!ticker.isActive) ticker.start();
    } else {
      _ticker?.stop();
    }
  }

  void _startTimer(double seconds) {
    // A real timer can be 1 ms too early. Then this waits 1 ms more.
    final wait = math.max(1000, (seconds * 1e6).round());
    final sureUntil = _timerAt = _deadline;
    _timer = Timer(Duration(microseconds: wait), () {
      _timer = null;
      _timerAt = double.infinity;
      if (_deadline > now + timeError) return updateClock();
      _round(() {
        _sureUntil = sureUntil;
        _needsUpdate.addAll(_sessions.values);
      });
    });
  }

  /// Two times that are nearer than this are the same.
  @internal
  static const timeError = 2e-6;

  void _tick(Duration _) {
    final time = now;
    for (final session in _sessions.values) {
      for (final contact in session.contacts.values) {
        if (!contact.isWatched) continue;
        final entry = contact.entry;
        _publishProgress(entry, entry.controller!, time);
      }
    }
    _stats.update(_last, captured, time);
    updateClock();
  }
}

/// Ends the captures when the user goes to another app or presses Escape. It
/// exists only while there is a capture.
class _CaptureGuard with WidgetsBindingObserver {
  _CaptureGuard(this._engine) : _focus = FocusManager.instance {
    WidgetsBinding.instance.addObserver(this);
    _focus.addEarlyKeyEventHandler(_onKey);
    HardwareKeyboard.instance.addHandler(_onKeyWithoutFocus);
  }

  final HoverEngine _engine;
  final FocusManager _focus;

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.removeEarlyKeyEventHandler(_onKey);
    HardwareKeyboard.instance.removeHandler(_onKeyWithoutFocus);
  }

  /// Flutter ignores the early handlers when nothing in the app has the focus.
  bool _onKeyWithoutFocus(KeyEvent event) =>
      _focus.primaryFocus == null && _onKey(event) == KeyEventResult.handled;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _engine._endAllCaptures(HoverEnd.focusLost);
    }
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _engine._endAllCaptures(HoverEnd.escape);
    return KeyEventResult.handled;
  }
}
