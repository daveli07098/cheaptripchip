import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/mock_data.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/screens/boards_screen.dart';
import 'package:cheaptripchip/screens/feed_screen.dart';
import 'package:cheaptripchip/screens/folder_screen.dart';
import 'package:cheaptripchip/screens/home_shell.dart';
import 'package:cheaptripchip/widgets/folder_tile.dart';
import 'package:cheaptripchip/widgets/place_card.dart';
import 'package:cheaptripchip/widgets/place_preview_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Show on map" for one place — from a folder row's ⋮ menu: switches to the map, opens the place's preview card
/// and flies close to it, clearing filters/search that would hide it.
void main() {
  setUp(() async {
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    await Future<void>.delayed(Duration.zero);
  });

  final total = MockData.places.length;

  int selectedTab(WidgetTester tester) =>
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

  MapCamera camera(WidgetTester tester) =>
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectShown(WidgetTester tester, Place place) {
    expect(selectedTab(tester), 0);
    expect(
      find.descendant(
        of: find.byType(PlacePreviewCard),
        matching: find.text(place.name),
      ),
      findsOneWidget,
    );
    expect(camera(tester).zoom, greaterThanOrEqualTo(16));
    expect(camera(tester).visibleBounds.contains(place.location), isTrue);
  }

  /// Folders → "All places" (the old Saved list, now a page).
  Future<void> openAllPlaces(WidgetTester tester) async {
    await openTab(tester, 'Folders');
    // "All places" sits below the folder grid, outside the lazy viewport.
    final row = find.text('All places');
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find
          .descendant(
            of: find.byType(BoardsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('All places card map button closes the page and flies to the '
      'place', (tester) async {
    final place = MockData.places[1];
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await openAllPlaces(tester);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(PlaceCard, place.name),
        matching: find.byTooltip('Show on map'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FeedScreen), findsNothing);
    expectShown(tester, place);
  });

  testWidgets('place page "Show on map" from All places closes the sheet and '
      'the page and flies there', (tester) async {
    final place = MockData.places.first;
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await openAllPlaces(tester);
    await tester.tap(find.widgetWithText(PlaceCard, place.name));
    await tester.pumpAndSettle();

    final show = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byTooltip('Show on map'),
    );
    await tester.ensureVisible(show);
    await tester.pumpAndSettle();
    await tester.tap(show);
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(FeedScreen), findsNothing);
    expectShown(tester, place);
  });

  testWidgets('place page "Show on map" from a folder page closes both and '
      'keeps the shell', (tester) async {
    final place = MockData.places[2]; // p3, on "Coffee & Quiet"
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await tester.tap(_foldersTab());
    await tester.pumpAndSettle();
    await _openFolder(tester, 'Coffee & Quiet');
    await tester.tap(find.widgetWithText(PlaceCard, place.name).last);
    await tester.pumpAndSettle();

    final show = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byTooltip('Show on map'),
    );
    await tester.ensureVisible(show);
    await tester.pumpAndSettle();
    await tester.tap(show);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(FolderScreen), findsNothing);
    expect(find.byType(BottomAppBar), findsOneWidget);
    expectShown(tester, place);
  });

  testWidgets('a board row ⋮ "Show on map" clears a search that hid it', (
    tester,
  ) async {
    final place = MockData.places[2]; // p3, on "Coffee & Quiet"
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'teamLab');
    await tester.pumpAndSettle();
    expect(find.text('1 place of $total', findRichText: true), findsOneWidget);

    await tester.tap(_foldersTab());
    await tester.pumpAndSettle();
    await _openFolder(tester, 'Coffee & Quiet');
    await tester.tap(
      find
          .descendant(
            of: find.widgetWithText(PlaceCard, place.name).last,
            matching: find.byTooltip('Place options'),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show on map').last);
    await tester.pumpAndSettle();

    // The folder page closed on the way to the map.
    expect(find.byType(FolderScreen), findsNothing);
    expect(find.text('$total places', findRichText: true), findsOneWidget);
    expectShown(tester, place);
  });
}

/// The shell's Folders tab.
Finder _foldersTab() => find.descendant(
  of: find.byType(BottomAppBar),
  matching: find.text('Folders'),
);

/// Taps [name]'s tile in the Folders grid, opening its folder page.
Future<void> _openFolder(WidgetTester tester, String name) async {
  // Tap the tile itself (its centre), scrolled into view: its caption
  // can sit under the navigation bar.
  final tile = find.ancestor(
    of: find.textContaining(name),
    matching: find.byType(FolderTile),
  );
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}
