import 'package:flutter_test/flutter_test.dart';
import 'package:vin_hover_engine_example/demo/demo_page.dart';

void main() {
  testWidgets('the demo page opens', (tester) async {
    await tester.pumpWidget(const DemoApp());
    expect(find.text('Hover engine'), findsOneWidget);
    expect(find.text('Run self-test'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
