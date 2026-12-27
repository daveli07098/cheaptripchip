// The folder page (a personal board): hero (Plan trip / Show on map /
// Share), row ⋮ Move to… / Remove from folder with UNDO, long-press
// multi-select Move / Remove, and closing itself once the folder is gone.
import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/mock_data.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/screens/boards_screen.dart';
import 'package:cheaptripchip/screens/folder_screen.dart';
import 'package:cheaptripchip/screens/inbox_screen.dart';
import 'package:cheaptripchip/widgets/folder_tile.dart';
import 'package:cheaptripchip/widgets/move_to_folder.dart';
import 'package:cheaptripchip/widgets/place_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _p1 = MockData.placeById('p1');
final _p2 = MockData.placeById('p2');

Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 50),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 5),
);

Finder _inSheet(Finder finder) =>
    find.descendant(of: find.byType(MoveToFolderSheet), matching: finder);

Finder _row(String name) => find.widgetWithText(PlaceCard, name);

void main() {
  late Board osaka;
  late Board kyoto;
  late List<String> shownOnMap;

  setUp(() async {
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    await Future<void>.delayed(Duration.zero);
    // Drop the seeded boards so only these two exist.
    await BoardStore.instance.deleteBoard('b1');
    await BoardStore.instance.deleteBoard('b2');
    kyoto = await BoardStore.instance.createBoard('Kyoto');
    osaka = await BoardStore.instance.createBoard(
      'Osaka',
      sections: [
        BoardSection(title: _p1.category.labelEn, placeIds: [_p1.id]),
        BoardSection(title: _p2.category.labelEn, placeIds: [_p2.id]),
      ],
    );
    await Future<void>.delayed(Duration.zero);
    shownOnMap = [];
  });

  /// Folders grid → Osaka's page.
  Future<void> openOsaka(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BoardsScreen(onShowOnMap: shownOnMap.add)),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(FolderTile),
        matching: find.textContaining('Osaka'),
      ),
    );
    await _settle(tester);
    expect(find.byType(FolderScreen), findsOneWidget);
  }

  Future<void> rowMenu(WidgetTester tester, String placeName) async {
    await tester.tap(
      find.descendant(
        of: _row(placeName),
        matching: find.byTooltip('Place options'),
      ),
    );
    await _settle(tester);
  }

  testWidgets('hero: name, counts and the three buttons', (tester) async {
    await openOsaka(tester);
    expect(find.text('Osaka'), findsOneWidget);
    expect(find.text('2 places · 2 sections'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Plan trip'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Show on map'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Share'), findsOneWidget);
    // Section headers are ≥48dp tap targets.
    final header = find.ancestor(
      of: find.text(_p1.category.labelEn),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(header.first).height, greaterThanOrEqualTo(48));
  });

  testWidgets('Show on map closes the page and reports the folder', (
    tester,
  ) async {
    await openOsaka(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Show on map'));
    await _settle(tester);
    expect(shownOnMap, [osaka.id]);
    expect(find.byType(FolderScreen), findsNothing);
  });

  testWidgets('row ⋮ → Move to… moves the place in one step; Undo puts it '
      'back', (tester) async {
    await openOsaka(tester);
    await rowMenu(tester, _p1.name);
    await tester.tap(find.text('Move to…'));
    await _settle(tester);

    // The source folder is listed as Current and can't be picked.
    final current = tester.widget<ListTile>(
      _inSheet(
        find.ancestor(
          of: find.text('Current'),
          matching: find.byType(ListTile),
        ),
      ),
    );
    expect((current.title! as Text).data, 'Osaka');
    expect(current.enabled, isFalse);

    await tester.tap(_inSheet(find.text('Kyoto')));
    await _settle(tester);

    expect(BoardStore.instance.containsPlace(osaka.id, _p1.id), isFalse);
    expect(BoardStore.instance.containsPlace(kyoto.id, _p1.id), isTrue);
    expect(find.text('Moved ${_p1.name} to Kyoto'), findsOneWidget);
    expect(_row(_p1.name), findsNothing);
    expect(_row(_p2.name), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(BoardStore.instance.containsPlace(kyoto.id, _p1.id), isFalse);
    final restored = BoardStore.instance.byIdOrNull(osaka.id)!;
    expect(restored.sections.map((s) => s.placeIds).toList(), [
      [_p1.id],
      [_p2.id],
    ]);
    expect(_row(_p1.name), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('dismissing Move to… changes nothing', (tester) async {
    await openOsaka(tester);
    await rowMenu(tester, _p1.name);
    await tester.tap(find.text('Move to…'));
    await _settle(tester);
    await tester.tapAt(const Offset(5, 5));
    await _settle(tester);

    expect(BoardStore.instance.containsPlace(osaka.id, _p1.id), isTrue);
    expect(BoardStore.instance.containsPlace(kyoto.id, _p1.id), isFalse);
  });

  testWidgets('long-press → multi-select → Move to… moves both places', (
    tester,
  ) async {
    await openOsaka(tester);
    await tester.longPress(_row(_p1.name));
    await _settle(tester);
    await tester.tap(_row(_p2.name));
    await _settle(tester);
    expect(find.text('2 selected'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, 'Move to…'));
    await _settle(tester);
    expect(find.text('Move 2 places to…'), findsOneWidget);
    await tester.tap(_inSheet(find.text('Kyoto')));
    await _settle(tester);

    expect(BoardStore.instance.byIdOrNull(osaka.id)!.itemCount, 0);
    expect(BoardStore.instance.containsPlace(kyoto.id, _p1.id), isTrue);
    expect(BoardStore.instance.containsPlace(kyoto.id, _p2.id), isTrue);
    expect(find.text('Moved 2 places to Kyoto'), findsOneWidget);
    expect(find.text('No places in this folder yet.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('multi-select Remove drops both; one UNDO restores both', (
    tester,
  ) async {
    await openOsaka(tester);
    await tester.longPress(_row(_p1.name));
    await _settle(tester);
    await tester.tap(find.text('Select all'));
    await _settle(tester);
    expect(find.text('2 selected'), findsWidgets);

    await tester.tap(find.byTooltip('Remove from folder'));
    await _settle(tester);
    expect(BoardStore.instance.byIdOrNull(osaka.id)!.itemCount, 0);
    expect(find.text('Removed 2 places from Osaka'), findsOneWidget);

    await tester.tap(find.text('UNDO'));
    await _settle(tester);
    expect(
      BoardStore.instance
          .byIdOrNull(osaka.id)!
          .sections
          .map((s) => s.placeIds)
          .toList(),
      [
        [_p1.id],
        [_p2.id],
      ],
    );
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('row ⋮ Remove from folder sends it to Inbox; UNDO puts it '
      'back in place', (tester) async {
    await openOsaka(tester);
    bool inInbox(String id) => inboxPlaces(
      PlaceStore.instance.places.value,
      BoardStore.instance.boards.value,
      const [],
    ).any((p) => p.id == id);
    expect(inInbox(_p1.id), isFalse);

    await rowMenu(tester, _p1.name);
    await tester.tap(find.text('Remove from folder'));
    await _settle(tester);
    expect(inInbox(_p1.id), isTrue);
    expect(find.text('Removed from Osaka'), findsOneWidget);

    await tester.tap(find.text('UNDO'));
    await _settle(tester);
    expect(inInbox(_p1.id), isFalse);
    expect(BoardStore.instance.byIdOrNull(osaka.id)!.sections.first.placeIds, [
      _p1.id,
    ]);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('⋮ Delete closes the page; UNDO brings the folder back', (
    tester,
  ) async {
    await openOsaka(tester);
    await tester.tap(find.byTooltip('Folder options'));
    await _settle(tester);
    await tester.tap(find.text('Delete'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await _settle(tester);

    expect(BoardStore.instance.byIdOrNull(osaka.id), isNull);
    expect(find.byType(FolderScreen), findsNothing);
    expect(find.text('Deleted “Osaka”'), findsOneWidget);
    expect(find.textContaining('Osaka'), findsOneWidget); // SnackBar only

    await tester.tap(find.text('UNDO'));
    await _settle(tester);
    expect(BoardStore.instance.byIdOrNull(osaka.id), isNotNull);
    expect(
      find.descendant(
        of: find.byType(FolderTile),
        matching: find.textContaining('Osaka'),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
  });
}
