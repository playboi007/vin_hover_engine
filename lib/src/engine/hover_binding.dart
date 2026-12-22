import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'hover_engine.dart';

/// Connects the [HoverEngine] to the pointer events of the app.
///
/// If your app has its own binding, add this mixin to it as the last one:
///
/// ```dart
/// class MyBinding extends WidgetsFlutterBinding with HoverBindingMixin {}
/// ```
///
/// The engine handles each event before the widgets get it. A target that
/// Flutter cannot reach, because the pointer is outside the box of its parent
/// or only near the target, is added to the hit test of Flutter. So normal
/// gestures work there too.
mixin HoverBindingMixin on WidgetsBinding {
  HoverEngine get _engine => HoverEngine.instance;

  /// The event that the engine did not handle yet.
  PointerEvent? _event;

  /// The last hit test, and what Flutter alone found in it.
  HitTestResult? _result;
  HitTestResult? _normal;

  @override
  void initInstances() {
    super.initInstances();
    _engine
      ..bindingTapActive = true
      ..flutterHitTest = super.hitTestInView;
  }

  @override
  void handlePointerEvent(PointerEvent event) {
    final outer = _event;
    _event = event;
    try {
      super.handlePointerEvent(event);
      if (identical(_event, event)) {
        // Flutter did not dispatch it.
        _event = null;
        if (!resamplingEnabled || !_engine.comesLater(event)) {
          _engine.ingest(event);
        }
      }
    } finally {
      _event = outer;
    }
  }

  @override
  void hitTestInView(HitTestResult result, Offset position, int viewId) {
    final event = _event;
    var normal = result;
    if (event is PointerSignalEvent || event is PointerPanZoomStartEvent) {
      // A scroll goes to what is really under the pointer.
    } else if (_engine.captureAt(event, position, viewId) case final capture?) {
      result
        ..add(HitTestEntry<HitTestTarget>(capture))
        ..add(HitTestEntry<HitTestTarget>(this));
      return;
    } else if (_engine.needsPressPath(position, viewId)) {
      normal = HitTestResult();
      super.hitTestInView(normal, position, viewId);
      _engine.addPressPath(result, position, viewId, normal);
    }
    super.hitTestInView(result, position, viewId);
    _result = result;
    _normal = normal;
  }

  @override
  void dispatchEvent(PointerEvent event, HitTestResult? hitTestResult) {
    if (identical(_event, event)) _event = null;
    final path = identical(hitTestResult, _result) ? _normal : null;
    _result = _normal = null;
    _engine.ingest(event, path: path);
    super.dispatchEvent(event, hitTestResult);
  }
}

/// The binding for an app that has no other one.
class HoverBinding extends WidgetsFlutterBinding with HoverBindingMixin {
  static bool _created = false;

  /// Call this before `runApp`.
  static void ensureInitialized() {
    if (_created) return;
    _created = true;
    HoverBinding();
  }
}
