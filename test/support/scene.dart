import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine/vin_hover_engine.dart';

/// Milliseconds, for pumps.
Duration ms(int value) => Duration(milliseconds: value);

/// The widgets start at the top left corner of the screen.
Widget page(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(alignment: Alignment.topLeft, child: child),
);

/// One target at (100, 100) with the size 100 x 100, in a card at (50, 50) with
/// the size 200 x 200.
Widget cardWithButton({
  required HoverTarget card,
  required HoverTarget button,
}) => page(
  Padding(
    padding: const EdgeInsets.all(50),
    child: SizedBox(
      width: 200,
      height: 200,
      child: HoverTarget(
        recognizers: card.recognizers,
        onEvent: card.onEvent,
        controller: card.controller,
        child: Padding(padding: const EdgeInsets.all(50), child: button),
      ),
    ),
  ),
);

/// Writes the names of all events of a target, without `Hover`.
class EventLog {
  EventLog([this.name]);
  final String? name;
  final List<String> events = [];
  final List<HoverEvent> all = [];

  void call(HoverEvent event) {
    all.add(event);
    final reason = switch (event) {
      DwellEnded(:final reason) ||
      LinkEnded(:final reason) ||
      CaptureEnded(:final reason) => ' ${reason.name}',
      _ => '',
    };
    events.add('${event.runtimeType}$reason');
  }

  /// The events since the last call.
  List<String> take() {
    final result = List.of(events);
    events.clear();
    all.clear();
    return result;
  }
}

/// A mouse that is not on the screen yet.
Future<TestGesture> mouse(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(gesture.removePointer);
  return gesture;
}
