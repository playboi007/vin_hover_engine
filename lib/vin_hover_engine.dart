/// A hover engine for Flutter.
///
/// One engine owns the pointer stream, the targets, the hit test and the
/// clock. Widgets only use its output.
library;

export 'src/engine/hover_binding.dart';
export 'src/engine/hover_engine.dart';
export 'src/engine/hover_stats.dart' show HoverStats;
export 'src/output/hover_controller.dart' show HoverController;
export 'src/output/hover_event.dart';
export 'src/output/hover_state.dart';
export 'src/recognizers/approach.dart';
export 'src/recognizers/dwell.dart';
export 'src/recognizers/flick.dart';
export 'src/recognizers/hover_context.dart';
export 'src/recognizers/hover_recognizer.dart' hide HoverRecognizerInternals;
export 'src/recognizers/link.dart';
export 'src/widgets/hover_region.dart';
export 'src/widgets/hover_target.dart';
