import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/screens/home_shell.dart';
import 'package:cheaptripchip/widgets/add_find_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  setUp(() async {
    // Bind fresh in-memory repositories per test and let their initial
    // replay settle before the test body runs any mutations (same reasoning
    // as board_store_test.dart).
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    await Future<void>.delayed(Duration.zero);
  });

  Finder tab(String label) => find.descendant(
    of: find.byType(BottomAppBar),
    matching: find.text(label),
  );

  int selectedTab(WidgetTester tester) =>
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

  testWidgets('one centre ＋ FAB on every tab; it opens the add sheet without '
      'switching tabs', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();

    for (final label in ['Map', 'Folders']) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      final fab = find.byType(FloatingActionButton);
      expect(fab, findsOneWidget);
      expect(find.byTooltip('Add a place'), findsOneWidget);
      expect(tester.getSize(fab), const Size(60, 60));
    }

    await tester.tap(find.byTooltip('Add a place'));
    await tester.pumpAndSettle();
    expect(find.byType(AddFindSheet), findsOneWidget);
    expect(selectedTab(tester), 1); // still Folders
  });

  testWidgets('two destinations only: Map and Folders (no Saved / Boards)', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    expect(tab('Map'), findsOneWidget);
    expect(tab('Folders'), findsOneWidget);
    expect(tab('Saved'), findsNothing);
    expect(tab('Boards'), findsNothing);
    expect(selectedTab(tester), 0);
    await tester.tap(tab('Folders'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 1);
  });

  testWidgets('Folders badge counts Inbox places and hides at 0', (
    tester,
  ) async {
    // Unreferenced by any folder → sits in the Inbox.
    const fresh = Place(
      id: 'fresh',
      name: 'Fresh Place',
      areaLabel: 'Shibuya',
      region: 'Tokyo, Japan',
      category: PlaceCategory.cafe,
      location: LatLng(35.66, 139.70),
      descriptionEn: 'Not in any folder yet.',
      originalCaption: 'caption',
      address: 'addr',
      hours: 'hours',
      sourceHandle: '@test',
      sourcePlatform: SourcePlatform.instagram,
    );
    final badge = find.descendant(
      of: find.byType(BottomAppBar),
      matching: find.byType(Badge),
    );

    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    expect(badge, findsNothing);

    await PlaceStore.instance.add(fresh);
    await tester.pumpAndSettle();
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('1')),
      findsOneWidget,
    );

    await BoardStore.instance.addPlaceToBoard(boardId: 'b1', placeId: fresh.id);
    await tester.pumpAndSettle();
    expect(badge, findsNothing);
  });

  testWidgets('the ＋ sheet offers Import (the Boards app bar menu is gone)', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: HomeShell()));
    await tester.pumpAndSettle();
    await tester.tap(tab('Folders'));
    await tester.pumpAndSettle();
    expect(find.text('From a shared trip link'), findsNothing);

    await tester.tap(find.byTooltip('Add a place'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<AddFindSheet>(find.byType(AddFindSheet));
    expect(sheet.onImportList, isNotNull);
    sheet.onImportList!();
    await tester.pumpAndSettle();
    expect(find.text('From a shared trip link'), findsOneWidget);
    expect(find.text('From Google My Maps'), findsOneWidget);
  });
}
