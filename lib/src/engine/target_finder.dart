import 'package:flutter/rendering.dart';

import '../spatial/hit_order.dart';
import '../spatial/space_map.dart';
import 'hover_target_entry.dart';

/// Where a pointer is, seen from one target.
class TargetPlace {
  TargetPlace(this.entry, this.local, this.distance, {required this.isOn});
  final HoverTargetEntry entry;
  final Offset local;
  final double distance;

  /// The pointer is on the target. Otherwise it is only near it.
  final bool isOn;

  /// See `HoverContext.regionReach`.
  double regionReach = 0;

  /// The pointer is in the region of the target.
  bool isInRegion = false;
}

/// Finds the targets at a point, and the ones that sense it from a distance.
class TargetFinder {
  final SpaceMap map = SpaceMap();

  /// A frame was painted after the last search, so targets can have moved.
  bool positionsAreOld = true;

  /// The hit test of Flutter, without the targets that the engine adds.
  void Function(HitTestResult result, Offset position, int viewId)?
  flutterHitTest;

  /// First the targets that the pointer is on, the top one first. Then the ones
  /// that only sense it.
  ///
  /// [path] is what Flutter finds here, when the caller knows it already.
  List<TargetPlace> find(Offset position, int viewId, HitTestResult? path) {
    final hits = _hitsAt(position, viewId);
    if (hits.isEmpty) return const [];
    path ??= _flutterPath(position, viewId);

    final places = [
      for (final hit in _resolve(hits, path))
        TargetPlace(
          hit.target as HoverTargetEntry,
          hit.local,
          hit.distance,
          isOn: true,
        ),
    ];
    final onCount = places.length;
    bool isKnown(HoverTargetEntry entry) {
      for (var i = 0; i < onCount; i++) {
        if (identical(places[i].entry, entry)) return true;
      }
      return false;
    }

    for (final hit in hits) {
      final entry = hit.target;
      if (entry is! HoverTargetEntry ||
          // Something covers it here.
          hit.distance == 0 ||
          hit.distance >= entry.senseReach ||
          isKnown(entry) ||
          _isHidden(hit, path, viewId)) {
        continue;
      }
      places.add(TargetPlace(entry, hit.local, hit.distance, isOn: false));
    }

    for (final hit in hits) {
      final region = hit.target;
      if (region is! HoverRegionEntry ||
          isBlocked(region.box, path, direct: true)) {
        continue;
      }
      for (final entry in region.members.targets) {
        if (!entry.sensesRegion || !entry.enabled) continue;
        var place = places.where((p) => identical(p.entry, entry)).firstOrNull;
        if (place == null) {
          final hit = map.locate(entry, position);
          if (hit == null) continue;
          place = TargetPlace(entry, hit.local, hit.distance, isOn: false);
          places.add(place);
        }
        place
          ..isInRegion = true
          ..regionReach = map.largestDistance(region, entry);
      }
    }
    return places;
  }

  /// True when a target here is out of reach for Flutter: the pointer is only
  /// in its extended area, or outside one of its parents.
  bool needsPressPath(Offset position, int viewId) {
    for (final hit in _hitsAt(position, viewId, onlyOn: true)) {
      if (hit.target is! HoverTargetEntry) continue;
      if (hit.distance > 0 || !map.isInsideParents(hit.target, position)) {
        return true;
      }
    }
    return false;
  }

  /// The top target at this point. [normal] is what Flutter finds.
  HoverTargetEntry? topAt(Offset position, int viewId, HitTestResult normal) =>
      _resolve(
            _hitsAt(position, viewId, onlyOn: true),
            normal,
          ).firstOrNull?.target
          as HoverTargetEntry?;

  List<SpatialHit> _hitsAt(Offset position, int viewId, {bool onlyOn = false}) {
    if (positionsAreOld) {
      positionsAreOld = false;
      map.refresh();
    }
    final hits = <SpatialHit>[];
    map.hitTest(position, viewId, (hit) {
      final target = hit.target;
      if (target is! HoverTargetEntry || target.enabled) hits.add(hit);
    }, onlyOn: onlyOn);
    return hits;
  }

  HitTestResult _flutterPath(Offset position, int viewId) {
    final result = HitTestResult();
    final hitTest = flutterHitTest ?? RendererBinding.instance.hitTestInView;
    hitTest(result, position, viewId);
    return result;
  }

  /// The targets that get the pointer, the top one first. [path] is what
  /// Flutter finds here: it knows what is really on top, for example a dialog.
  List<SpatialHit> _resolve(List<SpatialHit> hits, HitTestResult path) {
    final direct = <SpatialHit>[];
    final near = <SpatialHit>[];
    for (final hit in hits) {
      if (!hit.isOn || hit.target is! HoverTargetEntry) continue;
      if (isBlocked(hit.target.box, path, direct: hit.distance == 0)) continue;
      (hit.distance == 0 ? direct : near).add(hit);
    }
    direct.sort((a, b) {
      if (identical(a, b)) return 0;
      return isAbove(a.target.box, b.target.box) ? -1 : 1;
    });

    // A direct hit wins against an extended one, but an icon in a card wins
    // against the card. The same is true for an icon in a group.
    final stack = direct;
    while (near.isNotEmpty) {
      final top = stack.firstOrNull;
      SpatialHit? next;
      for (final hit in near) {
        if (identical(hit, top) ||
            top != null && !isInside(hit.target.box, top.target.box)) {
          continue;
        }
        if (next == null ||
            hit.distance < next.distance ||
            hit.distance == next.distance &&
                isAbove(hit.target.box, next.target.box)) {
          next = hit;
        }
      }
      if (next == null) break;
      stack.insert(0, next);
    }
    return stack;
  }

  /// A dialog hides the targets behind it. A button beside the target does not
  /// hide it: the pointer is on the button, but the nearest point of the target
  /// is still visible.
  bool _isHidden(SpatialHit hit, HitTestResult path, int viewId) {
    final box = hit.target.box;
    if (!isBlocked(box, path, direct: true)) return false;
    final nearest = map.nearestPoint(hit.target, hit.local);
    return isBlocked(box, _flutterPath(nearest, viewId), direct: true);
  }
}
