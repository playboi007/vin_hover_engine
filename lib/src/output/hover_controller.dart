import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../engine/hover_engine.dart';
import '../engine/hover_target_entry.dart';
import '../recognizers/hover_recognizer.dart';
import 'hover_event.dart';
import 'hover_state.dart';

/// The output of one `HoverTarget`, and the way to control it.
///
/// Use [state] to paint and [events] to act. A widget can repaint from [state]
/// with no rebuild:
///
/// ```dart
/// CustomPaint(painter: GlowPainter(hover.state)) // super(repaint: state)
/// ```
///
/// A target makes its own controller for its `builder`. Make one yourself when
/// you need it in another place, and [dispose] it. Give it to only one target.
class HoverController {
  final ValueNotifier<HoverState> _state = ValueNotifier(HoverState.idle);
  final StreamController<HoverEvent> _events = StreamController.broadcast(
    sync: true,
  );
  final Map<Type, HoverProgress> _progress = {};
  HoverTargetEntry? _entry;
  bool _isDisposed = false;

  /// The newest values.
  ValueListenable<HoverState> get state => _state;

  /// Everything that happens, in order. [state] is already new when an event
  /// comes.
  Stream<HoverEvent> get events => _events.stream;

  /// How far the wait of the recognizer [T] is, from 0 to 1. It is 1 while this
  /// recognizer owns the target.
  ///
  /// The engine makes frames for it only while it has a listener and the
  /// recognizer waits.
  ValueListenable<double> progress<T extends HoverRecognizer>() =>
      _progress[T] ??= HoverProgress._();

  /// Starts the recognizer [T] now, as if it had won the target. A pointer must
  /// be on the target. Returns false when this is not possible.
  bool start<T extends HoverRecognizer>() {
    final entry = _entry;
    return entry != null && HoverEngine.instance.start(entry, T);
  }

  /// Ends the owner of the target and its capture. Nothing starts again before
  /// the pointer moves.
  void stop() {
    if (_entry case final entry?) HoverEngine.instance.stop(entry);
  }

  /// Gives one pointer to the target, wherever the pointer goes. Until
  /// [release] it is the only target of this pointer, and Flutter widgets do
  /// not get the pointer.
  ///
  /// It takes the pointer that is on the target, or else the last used one.
  /// When there is no pointer, it waits for the next one. The mouse shows the
  /// [cursor].
  ///
  /// With [hold], the capture waits when the pointer leaves the window. Without
  /// it, the capture ends there. The Escape key, a removed or disabled target,
  /// a cancelled pointer and an app that goes to the back always end it. Then
  /// you get a [CaptureEnded].
  void capture({bool hold = true, MouseCursor cursor = MouseCursor.defer}) {
    if (_entry case final entry?) {
      HoverEngine.instance.capture(entry, hold: hold, cursor: cursor);
    }
  }

  void release() {
    if (_entry case final entry?) HoverEngine.instance.release(entry);
  }

  void dispose() {
    _isDisposed = true;
    _events.close();
    _state.dispose();
    for (final progress in _progress.values) {
      progress.dispose();
    }
  }
}

/// The value of one waiting recognizer.
class HoverProgress extends ChangeNotifier implements ValueListenable<double> {
  HoverProgress._();

  double _value = 0;
  @override
  double get value => _value;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    HoverEngine.instance.updateClock();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    HoverEngine.instance.updateClock();
  }

  bool get _isWatched => hasListeners;

  void _set(double value) {
    if (value == _value) return;
    _value = value;
    notifyListeners();
  }
}

/// The part that only the engine uses.
@internal
extension HoverControllerInternals on HoverController {
  HoverTargetEntry? get entry => _entry;

  /// It can move to another target. The old one keeps it until its exit, which
  /// comes after the frame.
  void attach(HoverTargetEntry entry) {
    _entry = entry;
    entry.controller = this;
  }

  /// The target got another controller.
  void detach(HoverTargetEntry entry) {
    if (!identical(_entry, entry)) return;
    _entry = null;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_entry != null) return;
      publish(HoverState.idle);
      publishProgress((_) => 0);
    });
  }

  void publish(HoverState state) {
    if (!_isDisposed) _state.value = state;
  }

  void send(HoverEvent event) {
    if (!_isDisposed) _events.add(event);
  }

  bool get hasProgress => _progress.isNotEmpty;

  /// Somebody shows the progress of this recognizer.
  bool watches(Type recognizer) => _progress[recognizer]?._isWatched ?? false;

  void publishProgress(double Function(Type recognizer) valueOf) {
    for (final MapEntry(:key, :value) in _progress.entries.toList()) {
      if (_isDisposed) return;
      value._set(valueOf(key));
    }
  }
}
