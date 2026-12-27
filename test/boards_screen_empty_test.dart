// The Folders tab: with nothing at all, "Create your first folder" plus
// "Import a trip" (the shell's import entries); otherwise the Inbox card,
// the folder grid with "New folder", and "All places".
import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/guest_storage.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/data/mock_data.dart';
import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/screens/boards_screen.dart';
import 'package:cheaptripchip/screens/feed_screen.dart';
import 'package:cheaptripchip/widgets/account_button.dart';
import 'package:cheaptripchip/widgets/folder_tile.dart';
import 'package:cheaptripchip/widgets/new_board_dialog.dart';
import 'package:cheaptripchip/widgets/place_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, BoardsScreen screen) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
  await tester.pump();
}

void main() {
  setUp(() async {
    // An empty snapshot skips the mock seed: no places, no boards.
    PlaceStore.instance.bindRepository(
      LocalPlaceRepository(storage: MemorySnapshotStore('[]')),
    );
    BoardStore.instance.bindRepository(
      LocalBoardRepository(storage: MemorySnapshotStore('[]')),
    );
    await Future<void>.delayed(Duration.zero);
  });

  testWidgets('no import callbacks: only "Create your first folder"', (
    tester,
  ) async {
    await _pump(tester, const BoardsScreen());

    expect(find.text('No folders yet'), findsOneWidget);
    expect(find.text('Create your first folder'), findsOneWidget);
    expect(find.text('Import a trip'), findsNothing);
  });

  testWidgets('"Import a trip" offers both import sources', (tester) async {
    final calls = <String>[];
    await _pump(
      tester,
      BoardsScreen(
        onImportTripLink: () => calls.add('link'),
        onImportMyMaps: () => calls.add('myMaps'),
      ),
    );

    await tester.tap(find.text('Import a trip'));
    await tester.pumpAndSettle();
    expect(find.text('From a shared trip link'), findsOneWidget);
    await tester.tap(find.text('From Google My Maps'));
    await tester.pumpAndSettle();

    expect(calls, ['myMaps']);
    expect(find.text('From a shared trip link'), findsNothing);
  });

  testWidgets('with one source, "Import a trip" runs it directly', (
    tester,
  ) async {
    var calls = 0;
    await _pump(tester, BoardsScreen(onImportTripLink: () => calls++));

    await tester.tap(find.text('Import a trip'));
    await tester.pumpAndSettle();

    expect(calls, 1);
  });

  testWidgets('without a shell AppBar it shows its own "Folders" header', (
    tester,
  ) async {
    await _pump(tester, const BoardsScreen());
    expect(find.text('Folders'), findsOneWidget);
    expect(find.byType(AccountButton), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Shell title')),
          body: const BoardsScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Folders'), findsNothing);
    expect(find.byType(AccountButton), findsNothing);
  });

  testWidgets('places but no folders: Inbox card, hint, New folder tile', (
    tester,
  ) async {
    // Real async: the store's repository writes don't run under fake time.
    await tester.runAsync(() async {
      await PlaceStore.instance.add(MockData.places.first);
      await Future<void>.delayed(Duration.zero);
    });
    await _pump(tester, const BoardsScreen());

    expect(find.text('1 new place to sort'), findsOneWidget);
    expect(find.textContaining('Make a folder for a trip'), findsOneWidget);
    expect(find.byType(NewFolderTile), findsOneWidget);
    expect(find.byType(FolderTile), findsNothing);

    await tester.tap(find.byType(NewFolderTile));
    await tester.pumpAndSettle();
    expect(find.byType(NewBoardDialog), findsOneWidget);
    expect(find.text('New folder'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('folder tiles show emoji + name, count and a 2×2 cover; '
      '"All places" opens the searchable list with folder tags', (
    tester,
  ) async {
    final first = MockData.places[0];
    final second = MockData.places[1];
    await tester.runAsync(() async {
      await PlaceStore.instance.add(second);
      await PlaceStore.instance.add(first);
      await BoardStore.instance.createBoard(
        'Solo',
        emoji: '🗼',
        sections: [
          BoardSection(title: 'Food', placeIds: [first.id]),
        ],
      );
      await Future<void>.delayed(Duration.zero);
    });
    await _pump(tester, const BoardsScreen());

    final tile = find.byType(FolderTile);
    expect(tile, findsOneWidget);
    // Screen readers get one labelled, tappable node per tile and card.
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(tile),
      isSemantics(
        label: 'Folder Solo, 1 place',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byType(InboxCard)),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.byType(NewFolderTile)),
      isSemantics(label: 'New folder', isButton: true, hasTapAction: true),
    );
    semantics.dispose();
    expect(
      find.descendant(of: tile, matching: find.text('🗼 Solo')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.text('1 place')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('All places'), 200);
    expect(find.text('All places'), findsOneWidget);
    expect(find.text('2 places'), findsOneWidget);

    await tester.tap(find.text('All places'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedScreen), findsOneWidget);
    expect(find.byTooltip('Share all places'), findsOneWidget);
    // Back, not the Filters drawer's ☰, leads the page.
    expect(find.byType(BackButton), findsOneWidget);
    // Each card carries its folder tag: the folder, or Inbox.
    expect(find.widgetWithText(PlaceCard, 'Solo'), findsOneWidget);
    expect(find.widgetWithText(PlaceCard, 'Inbox'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
