// Widget tests for the place page's folder row: "Move…" to another folder
// and Inbox's "Move to folder". Folder-row moves live in
// folder_screen_test.dart.
import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/mock_data.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/screens/place_detail_sheet.dart';
import 'package:cheaptripchip/widgets/move_to_folder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _p1 = MockData.placeById('p1');
final _p2 = MockData.placeById('p2');

Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 50),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 5),
);

void main() {
  late Board osaka;
  late Board kyoto;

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
  });

  testWidgets('place page opened from a folder offers Move… to another one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaceDetailSheet(
            place: _p1,
            source: PlaceDetailSource.personalBoard(osaka.id),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('In Osaka'), findsOneWidget);
    final move = find.text('Move…');
    await tester.ensureVisible(move);
    await tester.tap(move);
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MoveToFolderSheet),
        matching: find.text('Kyoto'),
      ),
    );
    await _settle(tester);

    expect(BoardStore.instance.containsPlace(osaka.id, _p1.id), isFalse);
    expect(BoardStore.instance.containsPlace(kyoto.id, _p1.id), isTrue);
    expect(find.text('Moved ${_p1.name} to Kyoto'), findsOneWidget);
    expect(find.text('In Kyoto'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a place on no folder shows In Inbox with Move to folder', (
    tester,
  ) async {
    await BoardStore.instance.updateBoardPlaces(
      boardId: osaka.id,
      add: const {},
      remove: {_p1.id},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlaceDetailSheet(place: _p1)),
      ),
    );
    await tester.pump();

    expect(find.text('In Inbox'), findsOneWidget);
    expect(find.text('Move…'), findsNothing);
    final move = find.text('Move to folder');
    expect(move, findsOneWidget);
    await tester.tap(move);
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MoveToFolderSheet),
        matching: find.text('Kyoto'),
      ),
    );
    await _settle(tester);

    expect(BoardStore.instance.containsPlace(kyoto.id, _p1.id), isTrue);
    expect(find.text('In Kyoto'), findsOneWidget);
    expect(find.text('Move to folder'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
