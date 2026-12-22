import 'package:flutter/rendering.dart';

/// True when [a] is painted after (above) [b]. A descendant is above its
/// ancestor.
///
/// The order is the order of the children at the common ancestor. Not covered:
/// render objects that paint in another order than `visitChildren` and do not
/// tell it, for example `RenderFlow`.
bool isAbove(RenderObject a, RenderObject b) {
  var x = a;
  var y = b;
  while (x.depth > y.depth) {
    x = x.parent!;
  }
  while (y.depth > x.depth) {
    y = y.parent!;
  }
  if (identical(x, y)) return a.depth > b.depth;
  while (!identical(x.parent, y.parent)) {
    final xParent = x.parent;
    final yParent = y.parent;
    if (xParent == null || yParent == null) return false;
    x = xParent;
    y = yParent;
  }
  final parent = x.parent;
  if (parent == null) return false; // Two views.
  final later = _isLater(parent, x, y);
  // The first sliver is painted last, so a pinned header is above the list.
  final firstIsTop =
      parent is RenderViewportBase &&
      parent.paintOrder == SliverPaintOrder.firstIsTop;
  return firstIsTop ? !later : later;
}

/// True when [x] comes after [y] in the children of [parent].
bool _isLater(RenderObject parent, RenderObject x, RenderObject y) {
  if (parent
      is ContainerRenderObjectMixin<
        RenderObject,
        ContainerParentDataMixin<RenderObject>
      >) {
    // Go forward from both children at the same time, because in a long list
    // they are usually near each other.
    RenderObject? afterX = x;
    RenderObject? afterY = y;
    while (afterX != null || afterY != null) {
      if (afterX != null) afterX = parent.childAfter(afterX);
      if (identical(afterX, y)) return false;
      if (afterY != null) afterY = parent.childAfter(afterY);
      if (identical(afterY, x)) return true;
    }
    // An overlay also has children that are not in this list.
  }
  var seenY = false;
  var later = false;
  parent.visitChildren((child) {
    if (identical(child, y)) seenY = true;
    if (identical(child, x)) later = seenY;
  });
  return later;
}

/// True when something in the hit [path] of Flutter covers [target] here.
///
/// [direct] is true when the pointer is inside the box of the target. When it
/// is only in the extended area, everything that reacts to a press goes first,
/// because a direct hit always wins against an extended hit.
/// [isTarget] tells which render objects are hover targets.
bool isBlocked(
  RenderObject target,
  HitTestResult path, {
  required bool direct,
  required bool Function(RenderObject) isTarget,
}) {
  for (final entry in path.path) {
    final other = entry.target;
    if (other is! RenderObject ||
        _isAncestor(other, target) ||
        _isAncestor(target, other)) {
      continue;
    }
    if (!direct &&
        (isTarget(other) ||
            (other is RenderPointerListener && other.onPointerDown != null))) {
      return true;
    }
    if (other is RenderProxyBoxWithHitTestBehavior &&
        other.behavior == HitTestBehavior.translucent) {
      continue;
    }
    if (isAbove(other, target)) return true;
  }
  return false;
}

bool _isAncestor(RenderObject ancestor, RenderObject node) {
  RenderObject? current = node;
  while (current != null && current.depth >= ancestor.depth) {
    if (identical(current, ancestor)) return true;
    current = current.parent;
  }
  return false;
}
