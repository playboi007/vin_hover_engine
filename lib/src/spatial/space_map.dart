import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import 'clip_shape.dart';
import 'rect_index.dart';

/// A box that the engine can find.
class SpatialTarget {
  SpatialTarget(this.box);
  final RenderBox box;

  /// How far from the box a pointer is still on the target, in the coordinates
  /// of the box. After a change, call [SpaceMap.markMoved].
  double reach = 0;

  /// How far from the box the target still senses a pointer that is not on it.
  /// After a change, call [SpaceMap.markMoved].
  double senseReach = 0;
}

/// A target at the pointer, or near it.
class SpatialHit {
  SpatialHit(this.target, this.local, this.distance, {this.isOn = true});
  final SpatialTarget target;

  /// The pointer in the coordinates of the target.
  final Offset local;

  /// Zero inside the box, otherwise the distance to the part of the box that no
  /// clip hides.
  final double distance;

  /// The pointer is in the box or in its `reach`, and no clip is between them.
  /// Otherwise the target only senses the pointer.
  final bool isOn;
}

/// Knows where each target is on the screen, and finds the targets at a point.
///
/// Flutter does not tell anyone that a widget moved, and to ask it for every
/// position is slow. So the targets are divided into *spaces*: a space is a
/// part of the screen that Flutter moves as one piece (a repaint boundary, or
/// the content of a follower layer).
///
/// * A target that moves inside its space must be painted again. Its `paint`
///   calls [markMoved], and only this target is calculated again.
/// * A space that moves does not paint its targets. So the position of each
///   space is calculated again after each frame.
///
/// Each space has an index with the boxes of its targets. The boxes can be too
/// large, or old when a target is not visible. So the index gives candidates,
/// and an exact check with the present state of the tree decides.
class SpaceMap {
  final Map<SpatialTarget, _Target> _targets = Map.identity();
  final Map<RenderObject, _Node> _nodes = Map.identity();
  final Map<_Node, _Space> _spaces = Map.identity();
  final Set<_Target> _dirty = Set.identity();

  /// A subtree can move to another parent together with its finished picture.
  /// Then it is attached again but not painted, so [add] must know that the
  /// target was painted before.
  final Expando<bool> _painted = Expando<bool>();
  int _stamp = 0;
  int debugServed = 0;
  int debugRecomputed = 0;
  int get debugNodes => _nodes.length;
  int get debugSpaces => _spaces.length;

  void add(SpatialTarget target) {
    assert(!_targets.containsKey(target));
    final node = _acquire(target.box);
    final state = _Target(target, node);
    _targets[target] = state;
    if (_painted[target] == true) _dirty.add(state);
  }

  /// The nodes copy the parent chain of the targets. The chain cannot change
  /// while a target is attached: each change goes through detach and attach.
  _Node _acquire(RenderObject object) {
    final old = _nodes[object];
    if (old != null) {
      old.references++;
      return old;
    }
    final parent = object.parent;
    final node = _Node(object, parent == null ? null : _acquire(parent));
    _nodes[object] = node;
    return node;
  }

  void _release(_Node node) {
    if (--node.references != 0) return;
    _nodes.remove(node.object);
    if (node.parent != null) _release(node.parent!);
  }

  void remove(SpatialTarget target) {
    final state = _targets.remove(target);
    if (state == null) return;
    _dirty.remove(state);
    _removeFromSpace(state);
    _release(state.node);
  }

  void markMoved(SpatialTarget target) {
    final state = _targets[target];
    if (state == null) return;
    _painted[target] = true;
    _dirty.add(state);
  }

  void _removeFromSpace(_Target state) {
    final space = state.space;
    if (space == null) return;
    final index = state.id;
    final last = space.targets.removeLast();
    if (!identical(last, state)) {
      space.targets[index] = last;
      last.id = index;
      final rect = last.bounds;
      space.index.setRect(index, rect.left, rect.top, rect.right, rect.bottom);
    }
    space.index.setLength(space.targets.length);
    space.changed = true;
    state.space = null;
    if (space.targets.isEmpty) _spaces.remove(space.root);
  }

  void refresh() {
    _stamp++;
    debugServed += _targets.length - _dirty.length;
    debugRecomputed += _dirty.length;
    for (final state in _dirty) {
      final box = state.target.box;
      if (!box.attached || !box.hasSize) continue;
      var node = state.node;
      while (node.parent != null) {
        final parent = node.parent!;
        if (parent.object is RenderFollowerLayer) break;
        if (parent.object.isRepaintBoundary) {
          node = parent;
          break;
        }
        node = parent;
      }
      if (!identical(state.space?.root, node)) {
        _removeFromSpace(state);
        final space = _spaces.putIfAbsent(node, () => _Space(node));
        state.space = space;
        state.id = space.targets.length;
        space.targets.add(state);
        space.index.setLength(space.targets.length);
      }
      final space = state.space!;
      _local(state.node, node);
      // The margin hides rounding differences. The exact check removes it.
      final target = state.target;
      final reach =
          math.max(0.0, math.max(target.reach, target.senseReach)) + .01;
      final rect = (Offset.zero & box.size).inflate(reach);
      var bounds = Rect.largest;
      if (_is2d(state.node.local)) {
        bounds = MatrixUtils.transformRect(state.node.local, rect);
      }
      // A tilted or broken target has no useful box, so it is always a
      // candidate. That costs one exact check, only for this target.
      if (!bounds.isFinite) bounds = Rect.largest;
      state.bounds = bounds;
      space.index.setRect(
        state.id,
        bounds.left,
        bounds.top,
        bounds.right,
        bounds.bottom,
      );
      space.changed = true;
    }
    _dirty.clear();
    for (final space in _spaces.values) {
      if (space.changed) {
        var bounds = space.targets.first.bounds;
        for (final target in space.targets) {
          bounds = bounds.expandToInclude(target.bounds);
        }
        space.bounds = bounds;
        space.changed = false;
      }
      final world = _world(space.root);
      final values = world.storage;
      final is2d = _is2d(world);
      if (is2d &&
          values[0] == 1 &&
          values[1] == 0 &&
          values[4] == 0 &&
          values[5] == 1) {
        // Almost every space. No inverse matrix is needed.
        final offset = Offset(values[12], values[13]);
        space.offset = offset;
        space.globalBounds = space.bounds.shift(offset);
      } else {
        space.offset = null;
        space.inverse = _inverse(world);
        space.globalBounds = is2d
            ? MatrixUtils.transformRect(world, space.bounds)
            : Rect.largest;
      }
    }
  }

  void _local(_Node node, _Node root) {
    if (identical(node.localRoot, root) && node.localStamp == _stamp) return;
    node.localStamp = _stamp;
    node.localRoot = root;
    if (identical(node, root)) {
      node.local.setIdentity();
    } else {
      final parent = node.parent!;
      _local(parent, root);
      node.local.setFrom(parent.local);
      if (parent.parent != null) {
        parent.object.applyPaintTransform(node.object, node.local);
      }
    }
  }

  /// The same as `getTransformTo(null)`, but all targets share the work.
  Matrix4 _world(_Node node) {
    if (node.worldStamp == _stamp) return node.world;
    node.worldStamp = _stamp;
    final parent = node.parent;
    if (parent == null) {
      node.world.setIdentity();
    } else {
      node.world.setFrom(_world(parent));
      if (parent.parent != null) {
        parent.object.applyPaintTransform(node.object, node.world);
      }
    }
    return node.world;
  }

  /// Global to local, in the same way as the hit test of Flutter.
  Matrix4? _inverse(Matrix4 transform) =>
      Matrix4.tryInvert(PointerEvent.removePerspectiveTransform(transform));

  bool _is2d(Matrix4 m) {
    final s = m.storage;
    return s[2] == 0 &&
        s[3] == 0 &&
        s[6] == 0 &&
        s[7] == 0 &&
        s[8] == 0 &&
        s[9] == 0 &&
        s[10] == 1 &&
        s[11] == 0 &&
        s[14] == 0 &&
        s[15] == 1;
  }

  Offset? globalToLocal(SpatialTarget target, Offset global) {
    final state = _targets[target];
    if (state?.space == null || !target.box.attached || !target.box.hasSize) {
      return null;
    }
    return _point(state!, global);
  }

  /// True when the point is in the box of each parent. Flutter looks for a child
  /// only there.
  bool isInsideParents(SpatialTarget target, Offset global) {
    for (var node = _targets[target]?.node.parent; node != null;) {
      final box = node.object;
      if (box is RenderBox && box.hasSize) {
        final world = _world(node);
        final values = world.storage;
        final Offset local;
        if (_is2d(world) && values[1] == 0 && values[4] == 0) {
          local = Offset(
            (global.dx - values[12]) / values[0],
            (global.dy - values[13]) / values[5],
          );
        } else {
          final inverse = _inverse(world);
          if (inverse == null) return false;
          local = MatrixUtils.transformPoint(inverse, global);
        }
        if (!box.size.contains(local)) return false;
      }
      node = node.parent;
    }
    return true;
  }

  Offset? _point(_Target state, Offset global) {
    final inverse = _inverse(_world(state.node));
    if (inverse == null) return null;
    final point = MatrixUtils.transformPoint(inverse, global);
    return point.isFinite ? point : null;
  }

  bool _visible(_Node node) {
    while (node.parent != null) {
      final parent = node.parent!.object;
      final child = node.object;
      if (parent is RenderIgnorePointer && parent.ignoring ||
          parent is RenderAbsorbPointer && parent.absorbing ||
          parent is RenderSliverIgnorePointer && parent.ignoring ||
          parent is RenderFollowerLayer &&
              !parent.showWhenUnlinked &&
              parent.link.leader == null) {
        return false;
      }
      if (parent is RenderIndexedStack) {
        var selected = parent.firstChild;
        final index = parent.index;
        if (index == null) return false;
        for (var i = 0; i < index && selected != null; i++) {
          selected = parent.childAfter(selected);
        }
        if (!identical(selected, child)) return false;
      }
      if (!parent.paintsChild(child)) return false;
      node = node.parent!;
    }
    return true;
  }

  /// Calls [visit] for each target of the view that is at this point or senses
  /// it, in any order. It uses the positions of the last [refresh].
  ///
  /// With [onlyOn], targets that only sense the point do not count.
  void hitTest(
    Offset global,
    int viewId,
    void Function(SpatialHit hit) visit, {
    bool onlyOn = false,
  }) {
    for (final space in _spaces.values) {
      final bounds = space.globalBounds;
      if (global.dx < bounds.left ||
          global.dx > bounds.right ||
          global.dy < bounds.top ||
          global.dy > bounds.bottom ||
          space.view?.flutterView.viewId != viewId) {
        continue;
      }
      final Offset point;
      if (space.offset case final offset?) {
        point = global - offset;
      } else if (space.inverse case final inverse?) {
        point = MatrixUtils.transformPoint(inverse, global);
      } else {
        continue; // Flat, so nothing in it is visible.
      }
      space.index.query(point.dx, point.dy, (id) {
        final hit = _exactHit(space.targets[id], global, onlyOn);
        if (hit != null) visit(hit);
      });
    }
  }

  SpatialHit? _exactHit(_Target state, Offset global, bool onlyOn) {
    final target = state.target;
    final box = target.box;
    if (!box.attached || !box.hasSize) return null;
    final local = _point(state, global);
    if (local == null) return null;
    final distance = box.size.contains(local)
        ? 0.0
        : distanceTo(Offset.zero & box.size, local);
    final isOn =
        distance == 0 && box.size.contains(local) ||
        target.reach > 0 && distance <= target.reach;
    final reach = onlyOn ? 0.0 : target.senseReach;
    if (!isOn && distance >= reach || !_visible(state.node)) {
      return null;
    }
    if (isOn && _insideClips(state.node, local, global)) {
      return SpatialHit(target, local, distance);
    }
    if (reach <= 0) return null;
    final part = _visiblePart(state.node, box.size);
    if (part == null) return null;
    final visible = distanceTo(part, local);
    if (visible >= reach) return null;
    return SpatialHit(target, local, visible, isOn: false);
  }

  /// A target at any distance. Null when it is not visible.
  SpatialHit? locate(SpatialTarget target, Offset global) {
    final state = _targets[target];
    final box = target.box;
    if (state?.space == null || !box.attached || !box.hasSize) return null;
    final local = _point(state!, global);
    if (local == null || !_visible(state.node)) return null;
    final part = _visiblePart(state.node, box.size);
    if (part == null) return null;
    return SpatialHit(target, local, distanceTo(part, local), isOn: false);
  }

  /// The place on the screen of the visible point of [target] that is nearest
  /// to [local].
  Offset nearestPoint(SpatialTarget target, Offset local) {
    final node = _targets[target]!.node;
    final part =
        _visiblePart(node, target.box.size) ?? Offset.zero & target.box.size;
    // The right and the bottom edge do not belong to a box.
    final point = Offset(
      math.max(part.left, math.min(local.dx, part.right - .001)),
      math.max(part.top, math.min(local.dy, part.bottom - .001)),
    );
    return MatrixUtils.transformPoint(_world(node), point);
  }

  /// The largest distance to [target] that a point in [area] can have, in the
  /// coordinates of the target.
  double largestDistance(SpatialTarget area, SpatialTarget target) {
    final from = _targets[area];
    final to = _targets[target];
    if (from == null || to == null) return 0;
    final inverse = _inverse(_world(to.node));
    if (inverse == null) return 0;
    final world = _world(from.node);
    final box = Offset.zero & target.box.size;
    final size = area.box.size;
    var largest = 0.0;
    for (final corner in [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ]) {
      final point = MatrixUtils.transformPoint(
        inverse,
        MatrixUtils.transformPoint(world, corner),
      );
      largest = math.max(largest, distanceTo(box, point));
    }
    return largest;
  }

  static double distanceTo(Rect rect, Offset point) {
    final dx = math.max(
      0.0,
      math.max(rect.left - point.dx, point.dx - rect.right),
    );
    final dy = math.max(
      0.0,
      math.max(rect.top - point.dy, point.dy - rect.bottom),
    );
    return math.sqrt(dx * dx + dy * dy);
  }

  /// The part of the target that no clip hides, in its own coordinates. Null
  /// when a clip hides all of it. The corners of a round clip and the edges of
  /// a rotated one count as visible.
  Rect? _visiblePart(_Node target, Size size) {
    var part = Offset.zero & size;
    Matrix4? inverse;
    for (var node = target; node.parent != null; node = node.parent!) {
      final parent = node.parent!;
      final clip = parent.object.describeApproximatePaintClip(node.object);
      if (clip == null) continue;
      inverse ??= _inverse(_world(target));
      if (inverse == null) return null;
      final hole = MatrixUtils.transformRect(inverse * _world(parent), clip);
      part = part.intersect(hole);
      if (part.width <= 0 || part.height <= 0) return null;
    }
    return part;
  }

  bool _insideClips(_Node target, Offset local, Offset global) {
    for (var node = target; node.parent != null; node = node.parent!) {
      final parent = node.parent!;
      final clip = parent.object.describeApproximatePaintClip(node.object);
      if (clip == null) continue;
      final world = _world(parent);
      final Offset point;
      if (_is2d(world) && _is2d(_world(target))) {
        final inverse = _inverse(world);
        if (inverse == null) return false;
        point = MatrixUtils.transformPoint(inverse, global);
      } else {
        // A tilted target leaves the plane of its parent, so go up from the
        // target and not down from the screen.
        point = MatrixUtils.transformPoint(
          target.object.getTransformTo(parent.object),
          local,
        );
      }
      if (!clipContains(parent.object, clip, point)) return false;
    }
    return true;
  }
}

/// One render object in the parent chain of a target.
class _Node {
  _Node(this.object, this.parent);
  final RenderObject object;
  final _Node? parent;
  int references = 1;

  /// To the root of the space.
  late final Matrix4 local = Matrix4.identity();
  _Node? localRoot;
  int localStamp = -1;

  /// To the screen.
  late final Matrix4 world = Matrix4.identity();
  int worldStamp = -1;
}

class _Target {
  _Target(this.target, this.node);
  final SpatialTarget target;
  final _Node node;
  _Space? space;
  int id = 0;

  /// The box with its reach, in the coordinates of the space.
  Rect bounds = Rect.zero;
}

class _Space {
  _Space(this.root) {
    for (_Node? node = root; node != null; node = node.parent) {
      if (node.object case final RenderView found) view = found;
    }
  }
  final _Node root;
  RenderView? view;
  final RectIndex index = RectIndex();
  final List<_Target> targets = [];

  /// Around all targets, in the coordinates of the space and of the screen.
  Rect bounds = Rect.zero;
  Rect globalBounds = Rect.zero;
  bool changed = true;

  /// The place on the screen, when the space is only moved.
  Offset? offset;

  /// Global to local for all other spaces. Null when the space is flat.
  Matrix4? inverse;
}
