import '../output/hover_event.dart';
import 'hover_context.dart';
import 'hover_recognizer.dart';

/// Tells how near the pointer is: `HoverState.proximity` goes from 0 to 1.
///
/// It is passive. So a glow continues while another recognizer owns the target.
class Approach extends HoverRecognizer {
  /// Senses the pointer up to this [distance] from the box of the target.
  const Approach([double this.distance = 120]);

  /// Senses the pointer everywhere in the nearest `HoverRegion`. The proximity
  /// is 0 at the corner that is the farthest away.
  const Approach.inRegion() : distance = null;

  final double? distance;

  @override
  bool get passive => true;
  @override
  double get reach => distance ?? 0;
  @override
  bool get inRegion => distance == null;
  @override
  HoverRecognizerState createState() => _ApproachState();
}

class _ApproachState extends HoverRecognizerState<Approach> {
  @override
  void onStart(HoverContext c) => emit(ApproachStarted(c));

  @override
  void onUpdate(HoverContext c) {
    final reach = recognizer.distance ?? c.regionReach;
    proximity = reach <= 0
        ? (c.distance == 0 ? 1 : 0)
        : (1 - c.distance / reach).clamp(0.0, 1.0);
  }

  @override
  void onEnd(HoverEnd reason, HoverContext c) {
    proximity = 0;
    emit(ApproachEnded(c));
  }
}
