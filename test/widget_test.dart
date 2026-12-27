import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cheaptripchip/main.dart';

void main() {
  testWidgets('App boots into the map shell with two tabs and a centre add', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const CheapTripChipApp());
    await tester.pump();

    // Two destinations around the centre ＋.
    final bar = find.byType(BottomAppBar);
    expect(
      find.descendant(of: bar, matching: find.text('Map')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bar, matching: find.text('Folders')),
      findsOneWidget,
    );
    expect(find.text('Saved'), findsNothing);
    expect(find.text('Boards'), findsNothing);

    // The primary add action is the centre ＋.
    expect(find.byTooltip('Add a place'), findsOneWidget);

    // The search bar is on the map.
    expect(find.text('Search your places'), findsOneWidget);
  });
}
