import '../output/hover_event.dart';
import 'hover_context.dart';
import 'hover_recognizer.dart';

/// The pointer rests on the target for a [time]. It continues until the pointer
/// leaves the target.
class Dwell extends HoverRecognizer {
  const Dwell([this.time = const Duration(milliseconds: 350)]);

  /// A second step: it starts only while a recognizer of the type [owner] owns
  /// the target. The [time] starts with that owner.
  const Dwell.after(Type owner, this.time) : super(after: owner);

  final Duration time;

  @override
  int get rank => 1;
  @override
  HoverRecognizerState createState() => _DwellState();
}

class _DwellState extends HoverRecognizerState<Dwell> {
  @override
  HoverVote vote(HoverContext c) {
    final from = c.restSince > c.ownedSince ? c.restSince : c.ownedSince;
    return HoverVote(
      from + recognizer.time.inMicroseconds / Duration.microsecondsPerSecond,
      from: from,
    );
  }

  @override
  void onStart(HoverContext c) => emit(DwellStarted(c));

  @override
  void onEnd(HoverEnd reason, HoverContext c) => emit(DwellEnded(c, reason));
}
