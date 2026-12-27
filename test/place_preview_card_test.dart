import 'package:cheaptripchip/data/map_filter.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/widgets/move_to_folder.dart';
import 'package:cheaptripchip/widgets/place_preview_card.dart';
import 'package:cheaptripchip/widgets/score_stars.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _place = Place(
  id: 'preview-place',
  name: 'Preview Cafe',
  areaLabel: 'Shibuya',
  region: 'Tokyo, Japan',
  category: PlaceCategory.cafe,
  location: LatLng(35.66, 139.7),
  descriptionEn: '',
  originalCaption: '',
  address: '',
  hours: '',
  sourceHandle: '@test',
  sourcePlatform: SourcePlatform.instagram,
  myScore: 8,
);

Widget _host(
  Place place,
  VoidCallback onOpenDetails, {
  List<BoardRef>? boards,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: PlacePreviewCard(
        place: place,
        onOpenDetails: onOpenDetails,
        boards: boards,
      ),
    ),
  ),
);

void main() {
  testWidgets('shows name, area, score and the three actions', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_host(_place, () => opened++));
    await tester.pump();

    expect(find.text('Preview Cafe'), findsOneWidget);
    expect(find.text('Shibuya'), findsOneWidget);
    expect(find.byType(ScoreBadge), findsOneWidget);
    // The category emoji carries a Semantics label (merged into the card's
    // tap target, so check the widget rather than the semantics tree).
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Cafe',
      ),
      findsWidgets,
    );
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('Directions'), findsOneWidget);
    expect(find.text('Move to…'), findsOneWidget);

    await tester.tap(find.text('Details'));
    await tester.tap(find.text('Preview Cafe'));
    expect(opened, 2, reason: 'Details and the card body both open details');
  });

  testWidgets('Move to… opens the folder picker', (tester) async {
    await tester.pumpWidget(_host(_place, () {}));
    await tester.pump();
    await tester.tap(find.text('Move to…'));
    await tester.pumpAndSettle();
    expect(find.byType(MoveToFolderSheet), findsOneWidget);
  });

  group('boards line', () {
    const trip = BoardRef(key: 'b1', id: 'b1', name: 'Tokyo trip', emoji: '🗼');
    const food = BoardRef(
      key: 'shared/b2',
      id: 'b2',
      name: 'Food list',
      emoji: '🍜',
      shared: true,
    );
    const auto = BoardRef(
      key: 'new-finds',
      id: 'new-finds',
      name: 'Inbox',
      emoji: '📌',
    );

    testWidgets('lists every board the place is on', (tester) async {
      await tester.pumpWidget(_host(_place, () {}, boards: [trip, food]));
      await tester.pump();
      expect(find.text('Tokyo trip · Food list'), findsOneWidget);
      expect(find.text('📥'), findsNothing);
    });

    testWidgets('the Inbox tag when only on the auto board', (tester) async {
      await tester.pumpWidget(_host(_place, () {}, boards: [auto]));
      await tester.pump();
      expect(find.text('Inbox'), findsOneWidget);
      expect(find.text('📥'), findsOneWidget);
    });

    testWidgets('no folder tag without board data', (tester) async {
      await tester.pumpWidget(_host(_place, () {}));
      await tester.pump();
      expect(find.text('Inbox'), findsNothing);
      expect(find.text('📥'), findsNothing);
    });
  });
}
