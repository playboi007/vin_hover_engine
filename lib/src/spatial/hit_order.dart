import 'package:flutter/rendering.dart';

/// True when [a] is painted after (above) [b]. A descendant is above its
/// ancestor.
///
/// The order is the order of the children at the common ancestor. Not covered:
/// render objects that paint in another order than `visitChildren`. The only
/// one in Flutter is `RenderFlow`, and [isBlocked] has its own rule for it.
bool isAbove(RenderObject a, RenderObject b) {
  final split = _Split.of(a, b);
  if (split == null) return false;
  return split.isNested ? a.depth > b.depth : split.isAAbove;
}

/// True when something in the hit [path] of Flutter covers [target] here.
///
/// [direct] is true when the pointer is inside the box of the target. When it
/// is only in the extended area, everything that reacts to a press goes first,
/// because a direct hit always wins against an extended hit.
bool isBlocked(
  RenderObject target,
  HitTestResult path, {
  required bool direct,
}) {
  var hasLink = false;
  for (final entry in path.path) {
    final other = entry.target;
    if (other is! RenderObject) {
      // The next entry is the paragraph with this text.
      hasLink = other is TextSpan && other.recognizer != null;
      continue;
    }
    final isLink = hasLink;
    hasLink = false;
    final split = _Split.of(other, target);
    if (split == null) continue;
    if (split.isNested) {
      // The path goes from the top down. So from here on, everything is below
      // the target or contains it.
      if (direct) return false;
      continue;
    }
    if (!direct && (isLink || _reactsToPress(other))) return true;
    if (other is RenderProxyBoxWithHitTestBehavior &&
        other.behavior == HitTestBehavior.translucent) {
      continue;
    }
    if (_isInSeeThroughRegion(other, split)) continue;
    // A flow paints in its own order. Flutter asks its top child first and
    // stops there, so what is in the path is the top one.
    if (split.parent is! RenderFlow && !split.isAAbove) continue;
    // A custom render object can let the pointer go through to what is below.
    return !path.path.any((e) => isInside(e.target, target));
  }
  return false;
}

bool _reactsToPress(RenderObject object) => switch (object) {
  RenderPointerListener() => object.onPointerDown != null,
  // Some widgets, for example a slider, handle the press in their own render
  // object. They always show a special cursor.
  RenderMouseRegion(:final cursor) =>
    cursor != MouseCursor.defer && cursor != SystemMouseCursors.basic,
  _ => false,
};

/// `MouseRegion(opaque: false)` lets the pointer go through, together with
/// everything in it.
bool _isInSeeThroughRegion(RenderObject object, _Split split) {
  for (
    RenderObject? node = object;
    node != null && !identical(node, split.parent);
    node = node.parent
  ) {
    if (node is RenderMouseRegion && !node.opaque) return true;
  }
  return false;
}

/// The nearest common ancestor of two render objects, and its two children
/// that contain them.
class _Split {
  _Split(this.parent, this.a, this.b);
  final RenderObject parent;
  final RenderObject a;
  final RenderObject b;

  /// Null when they are in two views.
  static _Split? of(RenderObject a, RenderObject b) {
    var x = a;
    var y = b;
    var childX = a;
    var childY = b;
    // A child is always deeper than its parent, but not always by one. So only
    // the deeper of the two can go up.
    while (!identical(x, y)) {
      final xDepth = x.depth;
      final yDepth = y.depth;
      if (xDepth >= yDepth) {
        final parent = x.parent;
        if (parent == null) return null;
        childX = x;
        x = parent;
      }
      if (yDepth >= xDepth) {
        final parent = y.parent;
        if (parent == null) return null;
        childY = y;
        y = parent;
      }
    }
    return _Split(x, childX, childY);
  }

  /// One of the two contains the other, or they are the same.
  bool get isNested => identical(parent, a) || identical(parent, b);

  bool get isAAbove {
    final parent = this.parent;
    final later = _isLater(parent, a, b);
    // The first sliver is painted last, so a pinned header is above the list.
    final firstIsTop =
        parent is RenderViewportBase &&
        parent.paintOrder == SliverPaintOrder.firstIsTop;
    return firstIsTop ? !later : later;
  }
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

/// True when [object] is [ancestor] or in it.
bool isInside(Object object, RenderObject ancestor) {
  if (object is! RenderObject || object.depth < ancestor.depth) return false;
  RenderObject? node = object;
  while (node != null && node.depth > ancestor.depth) {
    node = node.parent;
  }
  return identical(node, ancestor);
}
