import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../engine/hover_engine.dart';
import '../engine/hover_target_entry.dart';
import '../output/hover_controller.dart';
import '../output/hover_event.dart';
import '../recognizers/hover_recognizer.dart';
import 'hover_region.dart';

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

/// Builds the content of a target. It runs only for a normal rebuild, not when
/// the pointer moves. Use the listenables of [hover] for this.
typedef HoverWidgetBuilder =
    Widget Function(BuildContext context, HoverController hover, Widget? child);

/// Registers its child with the [HoverEngine].
///
/// ```dart
/// HoverTarget(
///   recognizers: const [Approach(120), Dwell()],
///   onEvent: (event) {
///     if (event is DwellStarted) openPreview();
///   },
///   builder: (context, hover, child) => CustomPaint(
///     painter: GlowPainter(hover.state), // super(repaint: state)
///     child: child,
///   ),
///   child: const Text('Open'),
/// )
/// ```
///
/// A target with no recognizers still has a function: it covers the targets
/// around it. For example, wrap a button, so a dwell on the button does not
/// start the dwell of the card.
class HoverTarget extends StatefulWidget {
  const HoverTarget({
    super.key,
    this.recognizers = const [],
    this.onEvent,
    this.controller,
    this.pressReach = 0,
    this.debugName = 'target',
    this.builder,
    this.child,
  });

  /// They compete for the target. See [HoverRecognizer].
  final List<HoverRecognizer> recognizers;

  /// The same as listening to `HoverController.events`, but only until the
  /// widget is removed.
  final ValueChanged<HoverEvent>? onEvent;

  /// Only necessary when you use the output in another place. You must dispose
  /// it.
  final HoverController? controller;

  /// How far outside its box the target still gets the pointer, in logical
  /// pixels. In this area a press goes to the child, for example a small icon
  /// that is easy to click.
  ///
  /// Another widget that is really under the pointer always wins. This needs
  /// `HoverBinding` or `HoverBindingMixin`.
  final double pressReach;
  final String debugName;
  final HoverWidgetBuilder? builder;

  /// The content, or the `child` of the [builder].
  final Widget? child;

  @override
  State<HoverTarget> createState() => _HoverTargetState();
}

class _HoverTargetState extends State<HoverTarget> {
  HoverController? _own;
  StreamSubscription<HoverEvent>? _events;

  /// Many targets only cover something. They need no controller.
  HoverController? get _controller =>
      widget.controller ??
      _own ??
      (widget.builder == null && widget.onEvent == null
          ? null
          : _own = HoverController());

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(HoverTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        (oldWidget.onEvent == null) != (widget.onEvent == null)) {
      _events?.cancel();
      _listen();
    }
  }

  void _listen() => _events = widget.onEvent == null
      ? null
      : _controller!.events.listen((event) {
          if (mounted) widget.onEvent?.call(event);
        });

  @override
  void dispose() {
    _events?.cancel();
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _TargetBox(
    recognizers: widget.recognizers,
    controller: _controller,
    pressReach: widget.pressReach,
    debugName: widget.debugName,
    child: widget.builder == null
        ? widget.child
        : widget.builder!(context, _controller!, widget.child),
  );
}

class _TargetBox extends SingleChildRenderObjectWidget {
  const _TargetBox({
    required this.recognizers,
    required this.controller,
    required this.pressReach,
    required this.debugName,
    super.child,
  });

  final List<HoverRecognizer> recognizers;
  final HoverController? controller;
  final double pressReach;
  final String debugName;

  @override
  RenderHoverTarget createRenderObject(BuildContext context) =>
      RenderHoverTarget().._update(context, this);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHoverTarget renderObject,
  ) => renderObject._update(context, this);
}

/// The box of a [HoverTarget].
class RenderHoverTarget extends RenderProxyBox {
  @internal
  late final HoverTargetEntry entry = HoverTargetEntry(this);
  HoverController? _controller;

  void _update(BuildContext context, _TargetBox widget) {
    entry
      ..debugName = widget.debugName
      ..enabled = HoverEnabled.of(context);

    final oldReach = (entry.reach, entry.senseReach);
    entry.reach = widget.pressReach;
    if (!listEquals(entry.recognizers, widget.recognizers)) {
      entry.recognizers = widget.recognizers;
    }
    if (oldReach != (entry.reach, entry.senseReach)) {
      HoverEngine.instance.markMoved(entry);
    }

    if (!identical(_controller, widget.controller)) {
      _controller?.detach(entry);
      entry.controller = null;
      _controller = widget.controller;
      if (attached) _controller?.attach(entry);
    }

    final region = HoverRegion.membersOf(context);
    if (!identical(entry.region, region)) {
      entry.region?.targets.remove(entry);
      entry.region = region;
      if (attached) region?.targets.add(entry);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller?.attach(entry);
    entry.region?.targets.add(entry);
    HoverEngine.instance.register(entry);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    HoverEngine.instance.markMoved(entry);
    super.paint(context, offset);
  }

  @override
  void detach() {
    // The controller stays here until the exit, which comes after the frame.
    entry.region?.targets.remove(entry);
    HoverEngine.instance.unregister(entry);
    super.detach();
  }
}
