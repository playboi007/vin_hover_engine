import 'package:flutter/widgets.dart';

import 'hover_engine.dart';

/// Taps the pointer stream before the hit test. Every event goes to the
/// engine first, then to the normal Flutter pipeline.
class HoverBinding extends WidgetsFlutterBinding {
  static bool _created = false;

  /// Call this before runApp.
  static void ensureInitialized() {
    if (_created) return;
    _created = true;
    HoverBinding();
  }

  @override
  void initInstances() {
    super.initInstances();
    HoverEngine.instance.bindingTapActive = true;
  }

  @override
  void handlePointerEvent(PointerEvent event) {
    HoverEngine.instance.ingest(event);
    super.handlePointerEvent(event);
  }
}
