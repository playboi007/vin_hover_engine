import 'package:flutter/rendering.dart';

/// True when [point] is inside the part of [parent] that it does not cut off.
///
/// [box] is what `describeApproximatePaintClip` gives. For a round clip it is
/// larger than the real shape.
bool clipContains(RenderObject parent, Rect box, Offset point) {
  switch (parent) {
    case RenderClipOval():
      final oval = parent.clipper?.getClip(parent.size) ?? _all(parent);
      final x = (point.dx - oval.center.dx) / oval.width;
      final y = (point.dy - oval.center.dy) / oval.height;
      return x * x + y * y <= .25;
    case RenderClipRRect():
      final shape =
          parent.clipper?.getClip(parent.size) ??
          parent.borderRadius
              .resolve(parent.textDirection)
              .toRRect(_all(parent));
      return shape.contains(point);
    case RenderClipRSuperellipse():
      final shape =
          parent.clipper?.getClip(parent.size) ??
          parent.borderRadius
              .resolve(parent.textDirection)
              .toRSuperellipse(_all(parent));
      return shape.contains(point);
    case RenderClipPath(:final clipper?):
      return clipper.getClip(parent.size).contains(point);
    case RenderPhysicalShape(:final clipper?):
      return clipper.getClip(parent.size).contains(point);
    case RenderPhysicalModel():
      final radius = parent.shape == BoxShape.circle
          ? BorderRadius.all(
              Radius.elliptical(parent.size.width / 2, parent.size.height / 2),
            )
          : parent.borderRadius ?? BorderRadius.zero;
      return radius.toRRect(_all(parent)).contains(point);
    default:
      return box.contains(point);
  }
}

Rect _all(RenderBox box) => Offset.zero & box.size;
