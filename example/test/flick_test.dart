import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vin_hover_engine_example/demo/flick_cards.dart';

void main() {
  testWidgets('a card turns over, and the next one catches the pointer', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: SizedBox(width: 380, child: FlickCards())),
      ),
    );
    final cards = find.byType(FlickCard);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    // From far left, across the first card, to the middle of the second one.
    final end = tester.getCenter(cards.at(1));
    var time = 1000;
    for (var x = 10.0; x < end.dx; x += 16) {
      await mouse.moveTo(
        Offset(x, end.dy),
        timeStamp: Duration(milliseconds: time += 8),
      );
      await tester.pump(const Duration(milliseconds: 8));
    }
    Finder label(int card, String text) =>
        find.descendant(of: cards.at(card), matching: find.text(text));
    expect(label(0, 'Across'), findsOneWidget);
    expect(label(1, 'Flick'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(label(1, 'Caught'), findsOneWidget);
    expect(label(2, 'Flick'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
