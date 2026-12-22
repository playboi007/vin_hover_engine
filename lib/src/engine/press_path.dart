import 'dart:math' as math;

import 'package:flutter/rendering.dart';

/// Adds what Flutter skipped to [result]: the content of [target], and its
/// parents up to the first one in the [normal] path.
///
/// Flutter stops at the bounds of a parent. The skipped parents must be in the
/// path, so a drag that starts on the target can still move its parent.
void addSkippedPath(
  HitTestResult result,
  RenderBox target,
  Offset position,
  HitTestResult normal,
) {
  final boxes = BoxHitTestResult.wrap(result);
  _add(boxes, target, position, (result, local) {
    // The content must react as if the pointer is on it. The transform of each
    // entry is still the real one, so a widget gets the real position.
    for (final point in [
      _nearest(target.size, local),
      target.size.center(Offset.zero),
    ]) {
      if (target.hitTest(BoxHitTestResult(), position: point)) {
        target.hitTest(result, position: point);
        return;
      }
    }
  });

  final found = Set.identity()..addAll(normal.path.map((e) => e.target));
  for (
    var node = target.parent;
    node != null && !found.contains(node);
    node = node.parent
  ) {
    if (node case final RenderBox box when box.hasSize) {
      _add(
        boxes,
        box,
        position,
        (result, local) => result.add(BoxHitTestEntry(box, local)),
      );
    }
  }
}

void _add(
  BoxHitTestResult result,
  RenderBox box,
  Offset position,
  void Function(BoxHitTestResult result, Offset local) add,
) {
  final transform = Matrix4.tryInvert(
    PointerEvent.removePerspectiveTransform(box.getTransformTo(null)),
  );
  if (transform == null) return;
  result.addWithRawTransform(
    transform: transform,
    position: position,
    hitTest: (result, local) {
      add(result, local);
      return true;
    },
  );
}

/// The right and the bottom edge do not belong to a box.
Offset _nearest(Size size, Offset point) => Offset(
  math.max(0, math.min(point.dx, size.width - .001)),
  math.max(0, math.min(point.dy, size.height - .001)),
);
