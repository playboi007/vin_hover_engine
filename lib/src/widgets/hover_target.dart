import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../engine/hover_engine.dart';

/// Turns hover targets below it on or off. A hidden widget can use this, so
/// its targets do not block the hit test.
class HoverEnabled extends InheritedWidget {
  const HoverEnabled({super.key, required this.enabled, required super.child});

  final bool enabled;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HoverEnabled>()?.enabled ??
      true;

  @override
  bool updateShouldNotify(HoverEnabled oldWidget) =>
      oldWidget.enabled != enabled;
}

/// Registers its child with the [HoverEngine].
///
/// A target with no recognizers still has a function: it covers the targets
/// around it. For example, wrap a button, so a dwell on the button does not
/// start the parent's dwell recognizer.
class HoverTarget extends SingleChildRenderObjectWidget {
  const HoverTarget({
    super.key,
    this.recognizers = const [],
    this.pressReach = 0,
    this.debugName = 'target',
    super.child,
  });

  final List<HoverRecognizer> recognizers;

  /// How far outside its box the target still gets the pointer, in logical
  /// pixels. In this area a press goes to the child, for example a small icon
  /// that is easy to click.
  ///
  /// Another widget that is really under the pointer always wins. This needs
  /// `HoverBinding` or `HoverBindingMixin`.
  final double pressReach;
  final String debugName;

  @override
  RenderHoverTarget createRenderObject(BuildContext context) =>
      RenderHoverTarget(
        recognizers: recognizers,
        pressReach: pressReach,
        debugName: debugName,
        enabled: HoverEnabled.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHoverTarget renderObject,
  ) {
    renderObject
      ..recognizers = recognizers
      ..pressReach = pressReach
      ..debugName = debugName
      ..enabled = HoverEnabled.of(context);
  }
}

class RenderHoverTarget extends RenderProxyBox {
  RenderHoverTarget({
    required List<HoverRecognizer> recognizers,
    required double pressReach,
    required String debugName,
    required bool enabled,
  }) {
    _entry = HoverTargetEntry(this, debugName: debugName)
      ..enabled = enabled
      ..reach = pressReach;
    this.recognizers = recognizers;
  }

  late final HoverTargetEntry _entry;
  HoverTargetEntry get entry => _entry;

  set recognizers(List<HoverRecognizer> value) {
    for (final r in _entry.recognizers) {
      if (r.entry == _entry) r.entry = null;
    }
    _entry.recognizers = List.of(value);
    for (final r in value) {
      r.entry = _entry;
    }
  }

  set pressReach(double value) {
    if (value == _entry.pressReach) return;
    _entry.reach = value;
    HoverEngine.instance.markMoved(_entry);
  }

  set debugName(String value) => _entry.debugName = value;
  set enabled(bool value) => _entry.enabled = value;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    HoverEngine.instance.register(_entry);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    HoverEngine.instance.markMoved(_entry);
    super.paint(context, offset);
  }

  @override
  void detach() {
    HoverEngine.instance.unregister(_entry);
    super.detach();
  }
}
