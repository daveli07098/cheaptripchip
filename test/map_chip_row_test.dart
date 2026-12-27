import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/data/mock_data.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/screens/map_screen.dart';
import 'package:cheaptripchip/widgets/ask_suggestions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester) async {
  PlaceStore.instance.places.value = List.of(MockData.places);
  await tester.pumpWidget(MaterialApp(home: MapScreen(onAddFind: () {})));
  await tester.pump();
}

void main() {
  testWidgets('the ✨ Ask chip is always there and focuses the search', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Ask'), findsOneWidget);
    expect(find.byType(AskSuggestions), findsOneWidget);

    await tester.tap(find.text('Ask'));
    await tester.pump();
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);
  });

  testWidgets('a quick category chip filters and becomes a removable chip', (
    tester,
  ) async {
    await _pump(tester);
    final label = PlaceCategory.cafe.labelEn;
    await tester.tap(find.text(label));
    await tester.pump();
    // Now an active chip (with its count) rather than a quick chip.
    expect(find.textContaining('$label · '), findsOneWidget);
    expect(find.text(label), findsNothing);
    expect(find.byKey(const ValueKey('filter-active-dot')), findsOneWidget);
  });
}
