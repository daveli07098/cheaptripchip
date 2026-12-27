import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/mock_data.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/screens/folder_screen.dart';
import 'package:cheaptripchip/screens/home_shell.dart';
import 'package:cheaptripchip/widgets/folder_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Folders tab — still labelled "Boards" until the shell is renamed.
Finder _foldersTab() {
  final folders = find.widgetWithText(NavigationDestination, 'Folders');
  return folders.evaluate().isNotEmpty
      ? folders
      : find.widgetWithText(NavigationDestination, 'Boards');
}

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

/// Guest repositories seed MockData: "Tokyo Trip 2026" holds all six
/// places, "Coffee & Quiet" two of them.
void main() {
  setUp(() async {
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    await Future<void>.delayed(Duration.zero);
  });

  final total = MockData.places.length;

  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  Future<void> openBoards(WidgetTester tester) async {
    await tester.tap(_foldersTab());
    await tester.pumpAndSettle();
  }

  /// Opens [board]'s folder page and taps its hero "Show on map".
  Future<void> showOnMap(WidgetTester tester, String board) async {
    await _openFolder(tester, board);
    await tester.tap(find.widgetWithText(FilledButton, 'Show on map'));
    await tester.pumpAndSettle();
    // The folder page closed on the way to the map.
    expect(find.byType(FolderScreen), findsNothing);
  }

  testWidgets('"Show on map" switches to the map with only that board, '
      'replacing the search', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'no such place');
    await tester.pumpAndSettle();
    expect(find.text('0 of $total places'), findsOneWidget);

    await openBoards(tester);
    await showOnMap(tester, 'Coffee & Quiet');

    expect(selectedTab(tester), 0);
    expect(find.text('Coffee & Quiet · 2'), findsOneWidget);
    expect(find.text('2 of $total places'), findsOneWidget);
  });

  testWidgets('a whole board shows every place; an empty board says so', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await openBoards(tester);

    await showOnMap(tester, 'Tokyo Trip 2026');
    expect(selectedTab(tester), 0);
    expect(find.text('Tokyo Trip 2026 · $total'), findsOneWidget);
    expect(find.text('$total of $total places'), findsOneWidget);

    await BoardStore.instance.createBoard('Empty plans');
    await openBoards(tester);
    await showOnMap(tester, 'Empty plans');
    expect(selectedTab(tester), 0);
    expect(
      find.text('None of “Empty plans”’s places are on your map'),
      findsOneWidget,
    );
  });

  testWidgets('a one-place board flies the camera close to that place', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    MapCamera camera() => tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .camera;
    final startZoom = camera().zoom;

    final solo = MockData.places.last;
    await BoardStore.instance.createBoard(
      'Solo',
      sections: [
        BoardSection(title: 'Stay', placeIds: [solo.id]),
      ],
    );
    await openBoards(tester);
    await showOnMap(tester, 'Solo');

    expect(selectedTab(tester), 0);
    expect(find.text('1 of $total places'), findsOneWidget);
    expect(camera().zoom, greaterThan(startZoom + 1));
    expect(camera().visibleBounds.contains(solo.location), isTrue);
    expect(camera().center.latitude.isFinite, isTrue);
  });
}
