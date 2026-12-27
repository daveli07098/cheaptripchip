// PlaceCard touch target and fixed (uniform-height) name line.
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/theme/app_theme.dart';
import 'package:cheaptripchip/widgets/place_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _place = Place(
  id: 'card-1',
  name: 'A very long place name that will not fit on a single card line',
  areaLabel: 'Shibuya',
  region: 'Tokyo, Japan',
  category: PlaceCategory.cafe,
  location: LatLng(35.6, 139.7),
  descriptionEn: 'Somewhere.',
  originalCaption: '',
  address: '',
  hours: '',
  sourceHandle: '@x',
  sourcePlatform: SourcePlatform.instagram,
);

Future<void> _pump(WidgetTester tester, {double scale = 1}) =>
    tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: ListView(
              children: [
                PlaceCard(place: _place, onTap: () {}, onShowOnMap: () {}),
              ],
            ),
          ),
        ),
      ),
    );

int? _nameMaxLines(WidgetTester tester) =>
    tester.widget<Text>(find.text(_place.name)).maxLines;

void main() {
  testWidgets('"Show on map" has a ≥48×48 hit area, icon stays small', (
    tester,
  ) async {
    await _pump(tester);
    final size = tester.getSize(find.byTooltip('Show on map'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(tester.getSize(find.byIcon(Icons.map_outlined)), const Size(20, 20));
  });

  testWidgets('name stays one line at any text scale (uniform rows)', (
    tester,
  ) async {
    await _pump(tester);
    expect(_nameMaxLines(tester), 1);

    await _pump(tester, scale: 1.3);
    expect(_nameMaxLines(tester), 1);
    expect(tester.takeException(), isNull);
  });

  Future<void> pumpCards(WidgetTester tester, List<Widget> cards) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: ListView(children: cards)),
        ),
      );

  testWidgets('meta line: area · rating · folder tag; Inbox styling', (
    tester,
  ) async {
    final rated = _place.copyWith(rating: 4.6);
    await pumpCards(tester, [
      PlaceCard(place: rated, folderLabel: 'Tokyo trip'),
      PlaceCard(place: _place, folderLabel: 'Inbox', folderIsInbox: true),
    ]);

    expect(find.text('Shibuya'), findsNWidgets(2));
    expect(find.text('★ 4.6'), findsOneWidget);
    expect(find.text('Tokyo trip'), findsOneWidget);
    expect(find.text('📥'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
    expect(
      find.bySemanticsLabel(
        RegExp(
          '^${RegExp.escape(_place.name)}, Cafe, Shibuya, rated 4.6, '
          'in folder Tokyo trip',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('selection mode shows a check; tap and long-press fire', (
    tester,
  ) async {
    var taps = 0;
    var longPresses = 0;
    await pumpCards(tester, [
      PlaceCard(
        place: _place,
        selectionMode: true,
        selected: true,
        onTap: () => taps++,
        onLongPress: () => longPresses++,
      ),
    ]);

    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.text(_place.name));
    await tester.longPress(find.text(_place.name));
    expect(taps, 1);
    expect(longPresses, 1);

    await pumpCards(tester, [
      PlaceCard(place: _place, selectionMode: true, onTap: () {}),
    ]);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('every row has the same height, whatever the data', (
    tester,
  ) async {
    final variants = [
      _place,
      _place.copyWith(rating: 4.2, locationConfirmed: false),
      _place.copyWith(areaLabel: '', region: ''),
    ];
    for (final density in PlaceCardDensity.values) {
      await pumpCards(tester, [
        for (final (i, place) in variants.indexed)
          PlaceCard(key: ValueKey(i), place: place, density: density),
      ]);
      final heights = {
        for (var i = 0; i < variants.length; i++)
          tester.getSize(find.byKey(ValueKey(i))).height,
      };
      expect(heights, hasLength(1), reason: '$density');
      expect(heights.single, greaterThanOrEqualTo(density.minHeight));
    }
  });
}
