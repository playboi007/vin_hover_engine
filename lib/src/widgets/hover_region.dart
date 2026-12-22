import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../engine/hover_engine.dart';
import '../engine/hover_target_entry.dart';

/// An area where the targets in it can sense the pointer from everywhere.
///
/// Use it with `Approach.inRegion()`. For example, put it around a card, and
/// the buttons in the card glow when the pointer comes nearer. A target uses the
/// nearest region around it.
class HoverRegion extends StatefulWidget {
  const HoverRegion({super.key, required this.child});

  final Widget child;

  /// The targets of the nearest region.
  static HoverRegionMembers? membersOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RegionScope>()?.members;

  @override
  State<HoverRegion> createState() => _HoverRegionState();
}

class _HoverRegionState extends State<HoverRegion> {
  final _members = HoverRegionMembers();

  @override
  Widget build(BuildContext context) => _RegionBox(
    members: _members,
    child: _RegionScope(members: _members, child: widget.child),
  );
}

class _RegionScope extends InheritedWidget {
  const _RegionScope({required this.members, required super.child});
  final HoverRegionMembers members;

  @override
  bool updateShouldNotify(_RegionScope oldWidget) =>
      oldWidget.members != members;
}

class _RegionBox extends SingleChildRenderObjectWidget {
  const _RegionBox({required this.members, super.child});
  final HoverRegionMembers members;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHoverRegion(members);
}

class _RenderHoverRegion extends RenderProxyBox {
  _RenderHoverRegion(HoverRegionMembers members) {
    _entry = HoverRegionEntry(this, members);
  }

  late final HoverRegionEntry _entry;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    HoverEngine.instance.registerRegion(_entry);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    HoverEngine.instance.markMoved(_entry);
    super.paint(context, offset);
  }

  @override
  void detach() {
    HoverEngine.instance.unregisterRegion(_entry);
    super.detach();
  }
}
