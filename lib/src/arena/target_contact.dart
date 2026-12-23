import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../engine/hover_engine.dart';
import '../engine/hover_target_entry.dart';
import '../engine/pointer_session.dart';
import '../engine/target_finder.dart';
import '../output/hover_controller.dart';
import '../output/hover_event.dart';
import '../recognizers/hover_context.dart';
import '../recognizers/hover_recognizer.dart';

/// One pointer on or near one target. The recognizers of the target compete
/// here for this pointer.
class TargetContact {
  TargetContact(this.entry, this.session, this._place);

  final HoverTargetEntry entry;
  final PointerSession session;
  HoverEngine get _engine => HoverEngine.instance;

  /// The pointer is on the target or captured by it.
  bool isOn = false;
  bool _wasOn = false;
  bool _isTop = false;
  double _topSince = 0;
  bool _isPressed = false;
  TargetPlace _place;

  HoverContext get context => _context;
  late HoverContext _context;
  bool _isChanged = true;

  List<HoverRecognizer> _recognizers = const [];
  List<HoverRecognizerState> _states = const [];

  HoverRecognizerState? _owner;
  double _ownedSince = 0;

  /// The capture that ends together with the owner.
  PointerCapture? _capture;

  /// Nobody can start before the next movement of the pointer. The value is the
  /// `PointerSession.rests` of that moment.
  int? _closedAt;

  /// The next time when somebody wants the target.
  double deadline = double.infinity;
  final Map<HoverRecognizerState, (double from, double until)> _waits =
      Map.identity();

  double proximity = 0;

  /// The type of the recognizer that owns the target.
  Type? get owner => _owner?.configuration.runtimeType;
  bool get isTop => _isTop;
  bool get isCaptured => identical(session.capture?.owner, entry);

  /// The value of `HoverController.progress` for a type of recognizer.
  double progressOf(Type recognizer, double now) {
    if (owner == recognizer) return 1;
    var progress = 0.0;
    for (final MapEntry(key: state, value: (from, until)) in _waits.entries) {
      if (state.configuration.runtimeType != recognizer) continue;
      final value = until <= from ? 1.0 : (now - from) / (until - from);
      if (value > progress) progress = value;
    }
    return progress > 1 ? 1 : progress;
  }

  /// Somebody shows the progress of a recognizer that waits.
  bool get isWatched {
    final controller = entry.controller;
    if (controller == null || !controller.hasProgress) return false;
    return _waits.keys.any(
      (state) => controller.watches(state.configuration.runtimeType),
    );
  }

  // ── The engine calls these, in this order ──────────────────

  /// Sets where the pointer is since the engine time [since].
  void place(
    TargetPlace place, {
    required bool isOn,
    required bool isTop,
    required double since,
  }) {
    _wasOn = this.isOn;
    _place = place;
    if (isTop && !_isTop) _topSince = since;
    this.isOn = isOn;
    _isTop = isTop;
    if (!isOn) _isPressed = false;
    _refresh();
  }

  void _refresh() {
    final next = _makeContext();
    if (!_isChanged) _isChanged = !_isSame(_context, next);
    _context = next;
  }

  /// The pointer left the target, but it can still be near.
  void leave(HoverEnd reason) {
    if (!_wasOn || isOn) return;
    _wasOn = false;
    _endOwner(reason);
    if (entry.isEntered && !entry.contacts.any((c) => c.isOn)) {
      entry.isEntered = false;
      emit(HoverExited(_context));
    }
  }

  /// All recognizers get the new situation.
  void update() {
    _updateStates();
    final isChanged = _isChanged;
    _isChanged = false;
    if (_closedAt != session.rests) _closedAt = null;

    if (_owner case final owner? when _capture == null) {
      if (!_ask(owner, () => owner.keeps(_context), false)) {
        _endOwner(_context.inside ? HoverEnd.finished : HoverEnd.exited);
      }
    }
    for (final state in _states) {
      if (!state.configuration.passive) continue;
      final isNear = _senses(state.configuration);
      if (!isNear && state.isActive) {
        _stop(state, HoverEnd.exited);
      } else if (isNear && (isChanged || !state.isActive)) {
        if (!state.isActive) _start(state);
        _call(state, () => state.onUpdate(_context));
      }
    }
    if (isOn && !entry.isEntered) {
      entry.isEntered = true;
      emit(HoverEntered(_context));
    }
    final owner = _owner;
    _compete();
    if (_owner case final now? when isChanged || !identical(owner, now)) {
      _call(now, () => now.onUpdate(_context));
    }
  }

  void button(PointerEvent event) {
    if (event is PointerDownEvent) {
      _isPressed = true;
      // A click is not a rest. A finger is always down, so there it is one.
      if (session.kind != PointerDeviceKind.touch) _close();
    } else {
      _isPressed = false;
    }
    _refresh();
    for (final state in List.of(_states)) {
      if (state.isActive) _call(state, () => state.onButton(event, _context));
    }
  }

  void captureEnded(PointerCapture capture, HoverEnd reason) {
    // The next owner can have its own capture already.
    if (identical(capture, _capture)) {
      _capture = null;
      _endOwner(reason);
    }
    for (final state in List.of(_states)) {
      _call(state, () => state.onCaptureEnd(reason, _context));
    }
  }

  /// The pointer is not near the target any more. This is the last call.
  void end(HoverEnd reason) {
    leave(reason);
    for (final state in _states) {
      if (state.isActive) _stop(state, reason);
      _call(state, state.dispose);
    }
    _states = const [];
    _recognizers = const [];
    _waits.clear();
    deadline = double.infinity;
    entry.contacts.remove(this);
  }

  // ── The app or a recognizer calls these ────────────────────

  HoverRecognizerState? _find(Type recognizer) {
    for (final state in _states) {
      final configuration = state.configuration;
      if (configuration.runtimeType == recognizer && !configuration.passive) {
        return state;
      }
    }
    return null;
  }

  bool canStart(Type recognizer) =>
      isOn && _context.inside && _find(recognizer) != null;

  void start(Type recognizer) {
    final state = _find(recognizer);
    if (state == null || !isOn || !_context.inside) return;
    _closedAt = null;
    if (!identical(state, _owner)) _own(state);
    _isChanged = true;
  }

  void stop() {
    _endOwner(HoverEnd.released);
    _close();
  }

  void finish(HoverRecognizerState state) => _engine.act(this, () {
    if (identical(state, _owner)) _endOwner(HoverEnd.finished);
  });

  void capture(
    HoverRecognizerState state, {
    required bool hold,
    required MouseCursor cursor,
  }) {
    assert(
      identical(state, _owner),
      'Only the recognizer that owns the target can capture the pointer.',
    );
    if (!identical(state, _owner)) return;
    _capture = _engine.capture(
      entry,
      session: session,
      hold: hold,
      cursor: cursor,
    );
  }

  void emit(HoverEvent event) => _engine.send(entry, event);

  void setProximity(double value) {
    if (value == proximity) return;
    proximity = value;
    _engine.act(this, () {});
  }

  // ── The arena ──────────────────────────────────────────────

  /// Gives the target to the recognizer that wants it first, and finds the time
  /// of the next one.
  void _compete() {
    // One after the other can start, for example a link directly after a dwell.
    for (var i = 0; i <= _states.length; i++) {
      final next = _nextOwner();
      if (next == null) return;
      _own(next);
    }
  }

  bool get _isOpen {
    if (_closedAt != null) return false;
    if (session.kind != PointerDeviceKind.touch && _isPressed) return false;
    // A captured pointer has other work, but the owner of the capture can have
    // a recognizer after it.
    return _capture != null || _context.isTop && !_context.isCaptured;
  }

  HoverRecognizerState? _nextOwner() {
    deadline = double.infinity;
    _waits.clear();
    if (!_isOpen) return null;
    final votes = <(HoverRecognizerState, HoverVote)>[];
    for (final state in _states) {
      final recognizer = state.configuration;
      if (recognizer.passive ||
          identical(state, _owner) ||
          recognizer.after != owner) {
        continue;
      }
      final vote = _ask(state, () => state.vote(_context), HoverVote.none);
      if (vote.at != null) votes.add((state, vote));
    }

    // The order is the order in time, also when this look is late.
    HoverRecognizerState? first;
    var firstTime = double.infinity;
    for (final (state, vote) in votes) {
      final rank = state.configuration.rank;
      var time = vote.at!;
      for (final (other, otherVote) in votes) {
        final hold = otherVote.hold;
        if (hold != null && hold > time && other.configuration.rank > rank) {
          time = hold;
        }
      }
      _waits[state] = (vote.from ?? _context.restSince, time);
      if (first == null ||
          time < firstTime ||
          time == firstTime && rank > first.configuration.rank) {
        first = state;
        firstTime = time;
      }
    }
    // Its time can be over when the app was busy. Then maybe the pointer moved
    // before that time, and the event still waits. The timer comes after it.
    const error = HoverEngine.timeError;
    final sureUntil = _engine.sureUntil ?? double.negativeInfinity;
    final isNow = (firstTime - _context.now).abs() <= error;
    if (isNow || firstTime <= sureUntil + error) return first;
    deadline = firstTime;
    return null;
  }

  void _own(HoverRecognizerState state) {
    _endOwner(HoverEnd.replaced);
    _owner = state;
    _ownedSince = _context.now;
    _refresh();
    _start(state);
  }

  void _endOwner(HoverEnd reason) {
    final old = _owner;
    if (old == null) return;
    _owner = null;
    _ownedSince = 0;
    _refresh();
    if (_capture != null) {
      _capture = null;
      _engine.release(entry, session: session, reason: reason);
    }
    // Without this, the same rest starts it again at once.
    if (reason != HoverEnd.replaced && _context.inside) _close();
    _stop(old, reason);
  }

  void _close() {
    _closedAt = session.rests;
    _waits.clear();
    deadline = double.infinity;
  }

  // ── Recognizers ────────────────────────────────────────────

  bool _senses(HoverRecognizer recognizer) =>
      isOn ||
      _place.distance < recognizer.reach ||
      recognizer.inRegion && _place.isInRegion;

  void _start(HoverRecognizerState state) {
    state.setActive(true);
    _call(state, () => state.onStart(_context));
  }

  void _stop(HoverRecognizerState state, HoverEnd reason) {
    state.setActive(false);
    _call(state, () => state.onEnd(reason, _context));
  }

  /// A rebuild of the widget can bring new recognizers. A state stays when there
  /// is still a recognizer with its type.
  void _updateStates() {
    final next = entry.recognizers;
    if (identical(next, _recognizers)) return;
    _recognizers = next;
    _isChanged = true;
    final old = List.of(_states);
    final states = <HoverRecognizerState>[];
    for (final recognizer in next) {
      final index = old.indexWhere(
        (s) => s.configuration.runtimeType == recognizer.runtimeType,
      );
      if (index == -1) {
        states.add(
          _guard(recognizer, recognizer.createState, _NoState())
            ..connect(recognizer, this),
        );
      } else {
        states.add(old.removeAt(index)..configuration = recognizer);
      }
    }
    _states = states;
    for (final state in old) {
      if (identical(state, _owner)) {
        _endOwner(HoverEnd.released);
      } else if (state.isActive) {
        _stop(state, HoverEnd.released);
      }
      _call(state, state.dispose);
    }
  }

  void _call(HoverRecognizerState state, VoidCallback callback) =>
      _guard(state.configuration, callback, null);

  T _ask<T>(HoverRecognizerState state, T Function() question, T fallback) =>
      _guard(state.configuration, question, fallback);

  /// An error in one recognizer stays in that recognizer.
  T _guard<T>(HoverRecognizer recognizer, T Function() callback, T fallback) {
    try {
      return callback();
    } catch (error, stack) {
      _engine.report(error, stack, 'in ${recognizer.runtimeType}');
      return fallback;
    }
  }

  // ── Context ────────────────────────────────────────────────

  HoverContext _makeContext() => HoverContext(
    now: _engine.now,
    global: session.position ?? Offset.zero,
    local: _place.local,
    size: entry.box.hasSize ? entry.box.size : Size.zero,
    distance: _place.distance,
    regionReach: _place.regionReach,
    inside: _place.isOn,
    isTop: _place.isOn && _isTop,
    isCaptured: isCaptured,
    isPressed: _isPressed,
    isFree: session.down == null || session.kind == PointerDeviceKind.touch,
    pressure: isOn ? session.pressure : 0,
    stage: isOn ? session.stage : 0,
    speed: session.speed,
    velocity: session.velocity,
    restSince: _topSince > session.restSince ? _topSince : session.restSince,
    ownedSince: _ownedSince,
    // Not when the target came to a pointer that rests.
    abruptStop: session.abruptStop && _topSince <= session.restSince,
    kind: session.kind,
    device: session.device,
  );

  static bool _isSame(HoverContext a, HoverContext b) =>
      a.global == b.global &&
      a.local == b.local &&
      a.distance == b.distance &&
      a.regionReach == b.regionReach &&
      a.inside == b.inside &&
      a.isTop == b.isTop &&
      a.isCaptured == b.isCaptured &&
      a.isPressed == b.isPressed &&
      a.pressure == b.pressure &&
      a.stage == b.stage &&
      a.speed == b.speed;
}

/// In place of a state that could not be created.
class _NoState extends HoverRecognizerState<HoverRecognizer> {}
