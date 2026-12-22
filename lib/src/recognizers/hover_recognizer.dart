import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../arena/target_contact.dart';
import '../output/hover_event.dart';
import 'hover_context.dart';

/// Why something ended: the time of a recognizer as the owner, or a capture.
enum HoverEnd {
  /// The pointer left the target.
  exited,

  /// The recognizer is done, for example a link after its drop.
  finished,

  /// Another recognizer or another target took over.
  replaced,

  /// The app called `stop` or `release`.
  released,

  /// The system or Flutter cancelled the pointer.
  canceled,

  /// The pointer left the window, and the capture did not hold it.
  pointerLeft,

  /// The target is not in the tree any more.
  targetRemoved,

  /// The target was disabled.
  targetDisabled,

  /// The app is not in front any more.
  focusLost,

  /// The user pressed the Escape key.
  escape,
}

/// Finds one kind of pointer behaviour on a target, for example a rest.
///
/// This class is only the configuration, so it can be `const`. The engine makes
/// one [HoverRecognizerState] from it for each pointer.
///
/// The recognizers of a target compete:
///
/// * Only the target on top can start something. So a button protects its card.
/// * A recognizer votes for a time when it wants the target. The earliest one
///   gets it. At the same time, the higher [rank] wins.
/// * The winner is the owner until it ends. Only a recognizer with [after] can
///   follow it. When the owner ends and the pointer is still on the target,
///   nobody starts again before the pointer moves.
/// * A click also closes the target for all of them, until the pointer moves.
/// * A [passive] recognizer only gives output. It does not compete.
@immutable
abstract class HoverRecognizer {
  const HoverRecognizer({this.after});

  /// This recognizer can start only while the owner of the target has this
  /// type. For example a link that follows a dwell: `Link(after: Dwell)`.
  final Type? after;

  /// The higher rank wins when two recognizers want the target at the same
  /// time.
  int get rank => 0;

  /// It never owns the target. It is active while the pointer is in its reach.
  bool get passive => false;

  /// How far from the box of the target it senses the pointer. Only for
  /// [passive] recognizers.
  double get reach => 0;

  /// It senses the pointer everywhere in the nearest `HoverRegion`.
  bool get inRegion => false;

  HoverRecognizerState createState();
}

/// When a recognizer wants the target.
class HoverVote {
  /// Wants the target at the engine time [at]. With a time in the past it gets
  /// the target at once, but an earlier time of another recognizer goes first.
  ///
  /// The progress goes from 0 to 1 between [from] and [at]. Until [hold],
  /// recognizers with a lower rank must wait.
  const HoverVote(double this.at, {this.from, this.hold});

  /// Does not want the target.
  static const none = HoverVote._();

  const HoverVote._() : at = null, from = null, hold = null;

  final double? at;
  final double? from;
  final double? hold;
}

/// The work of a [HoverRecognizer] for one pointer on one target.
///
/// It exists while the pointer is near or on the target. The engine calls it
/// between frames, never during a build. An error in one of these methods is
/// reported to Flutter, and all other recognizers continue.
abstract class HoverRecognizerState<T extends HoverRecognizer> {
  /// The present configuration. It can change with a rebuild of the widget.
  T get recognizer => _recognizer as T;
  late HoverRecognizer _recognizer;
  late TargetContact _contact;

  /// It owns the target, or it is passive and in reach.
  bool get isActive => _isActive;
  bool _isActive = false;

  /// Votes for the target. The engine asks again at each movement, after each
  /// frame, and at the time of the vote.
  HoverVote vote(HoverContext c) => HoverVote.none;

  /// The owner continues while this is true.
  bool keeps(HoverContext c) => c.inside;

  /// It is the owner now, or the pointer comes into its reach.
  void onStart(HoverContext c) {}

  /// Something changed while it is active. This also comes after [onStart].
  void onUpdate(HoverContext c) {}

  /// A `PointerDownEvent`, `PointerUpEvent` or `PointerCancelEvent` while it is
  /// active.
  void onButton(PointerEvent event, HoverContext c) {}

  /// The end of what [onStart] started. This always comes.
  void onEnd(HoverEnd reason, HoverContext c) {}

  /// A capture of the target ended.
  void onCaptureEnd(HoverEnd reason, HoverContext c) {}

  void dispose() {}

  /// Sends an event to the listeners of the target.
  @protected
  void emit(HoverEvent event) => _contact.emit(event);

  /// Sets `HoverState.proximity`.
  @protected
  set proximity(double value) => _contact.setProximity(value);

  /// Gives the target back.
  @protected
  void finish() => _contact.finish(this);

  /// Keeps the pointer until the end of this owner. See
  /// `HoverController.capture`.
  @protected
  void capture({bool hold = true, MouseCursor cursor = MouseCursor.defer}) =>
      _contact.capture(this, hold: hold, cursor: cursor);
}

/// The part of a state that only the engine uses.
@internal
extension HoverRecognizerInternals on HoverRecognizerState {
  void connect(HoverRecognizer recognizer, TargetContact contact) {
    _recognizer = recognizer;
    _contact = contact;
  }

  HoverRecognizer get configuration => _recognizer;
  set configuration(HoverRecognizer value) => _recognizer = value;
  void setActive(bool value) => _isActive = value;
}
