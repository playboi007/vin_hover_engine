import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../output/hover_event.dart';
import 'hover_context.dart';
import 'hover_recognizer.dart';

/// A long rest ties the pointer to the target. The target gets the pointer
/// everywhere, until the next click drops it.
class Link extends HoverRecognizer {
  const Link({
    this.time = const Duration(milliseconds: 900),
    this.delay = Duration.zero,
    this.cursor = SystemMouseCursors.grabbing,
    super.after,
  });

  /// How long the pointer must rest. `progress<Link>()` shows this time.
  final Duration time;

  /// A pause before the [time] starts.
  final Duration delay;

  /// The cursor while the target is linked.
  final MouseCursor cursor;

  @override
  int get rank => 3;
  @override
  HoverRecognizerState createState() => _LinkState();
}

class _LinkState extends HoverRecognizerState<Link> {
  static double _seconds(Duration time) =>
      time.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  HoverVote vote(HoverContext c) {
    final rest = c.restSince > c.ownedSince ? c.restSince : c.ownedSince;
    final from = rest + _seconds(recognizer.delay);
    return HoverVote(from + _seconds(recognizer.time), from: from);
  }

  @override
  void onStart(HoverContext c) {
    capture(cursor: recognizer.cursor);
    emit(LinkStarted(c));
  }

  @override
  void onButton(PointerEvent event, HoverContext c) {
    if (event is PointerUpEvent) finish();
  }

  @override
  void onEnd(HoverEnd reason, HoverContext c) => emit(LinkEnded(c, reason));
}
