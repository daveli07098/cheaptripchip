// Inbox: one-tap suggested folder (with Undo), "Other folder…", long-press
// multi-select → Move to… / Delete, swipe to delete, Inbox zero.
import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/memory_photo_repository.dart';
import 'package:cheaptripchip/data/photo_store.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/screens/boards_screen.dart';
import 'package:cheaptripchip/screens/inbox_screen.dart';
import 'package:cheaptripchip/widgets/move_to_folder.dart';
import 'package:cheaptripchip/widgets/place_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Unfiled Tokyo places: the seeded "Tokyo Trip 2026" (six Tokyo places)
/// is their suggested folder.
Place _fresh(String id) => Place(
  id: id,
  name: 'Fresh $id',
  areaLabel: 'Shibuya',
  region: 'Tokyo, Japan',
  category: PlaceCategory.cafe,
  location: const LatLng(35.66, 139.70),
  descriptionEn: '',
  originalCaption: '',
  address: '',
  hours: '',
  sourceHandle: '@test',
  sourcePlatform: SourcePlatform.instagram,
);

const _tokyo = 'b1';
const _coffee = 'b2';

Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 50),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 5),
);

Future<void> _pumpInbox(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: InboxScreen()));
  await tester.pump();
}

Finder _row(String name) => find.widgetWithText(PlaceCard, name);

void main() {
  setUp(() async {
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    PhotoStore.instance.bindRepository(MemoryPhotoRepository());
    await Future<void>.delayed(Duration.zero);
    for (final id in ['f1', 'f2', 'f3']) {
      await PlaceStore.instance.add(_fresh(id));
    }
    await Future<void>.delayed(Duration.zero);
  });

  testWidgets('the Folders Inbox card counts unfiled places and opens Inbox', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BoardsScreen())),
    );
    await tester.pump();
    expect(find.text('3 new places to sort'), findsOneWidget);

    await tester.tap(find.text('Sort'));
    await _settle(tester);
    expect(find.byType(InboxScreen), findsOneWidget);
    expect(_row('Fresh f1'), findsOneWidget);
    expect(_row(MockPlaceNames.gogo), findsNothing);
  });

  testWidgets('one tap on the suggestion files the place; Undo restores it', (
    tester,
  ) async {
    await _pumpInbox(tester);
    // Every row suggests the Tokyo folder.
    expect(
      find.widgetWithText(OutlinedButton, 'Tokyo Trip 2026'),
      findsNWidgets(3),
    );

    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Tokyo Trip 2026').first,
    );
    await _settle(tester);

    expect(BoardStore.instance.containsPlace(_tokyo, 'f3'), isTrue);
    expect(_row('Fresh f3'), findsNothing);
    expect(find.text('Moved Fresh f3 to Tokyo Trip 2026'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(BoardStore.instance.containsPlace(_tokyo, 'f3'), isFalse);
    expect(_row('Fresh f3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('"Other folder…" opens Move to… with the suggestion first', (
    tester,
  ) async {
    await _pumpInbox(tester);
    await tester.tap(find.text('Other folder…').first);
    await _settle(tester);

    final sheet = find.byType(MoveToFolderSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Suggested')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('Coffee & Quiet')),
    );
    await _settle(tester);
    expect(BoardStore.instance.containsPlace(_coffee, 'f3'), isTrue);
    expect(_row('Fresh f3'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('long-press → tick another → Move to… moves both at once', (
    tester,
  ) async {
    await _pumpInbox(tester);
    await tester.longPress(_row('Fresh f1'));
    await _settle(tester);
    expect(find.text('1 selected'), findsWidgets);
    // Suggestions hide while selecting.
    expect(find.text('Other folder…'), findsNothing);

    await tester.tap(_row('Fresh f2'));
    await _settle(tester);
    expect(find.text('2 selected'), findsWidgets);

    await tester.tap(find.text('Move to…'));
    await _settle(tester);
    expect(find.text('Move 2 places to…'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(MoveToFolderSheet),
        matching: find.text('Coffee & Quiet'),
      ),
    );
    await _settle(tester);

    expect(BoardStore.instance.containsPlace(_coffee, 'f1'), isTrue);
    expect(BoardStore.instance.containsPlace(_coffee, 'f2'), isTrue);
    expect(BoardStore.instance.containsPlace(_coffee, 'f3'), isFalse);
    expect(find.text('Moved 2 places to Coffee & Quiet'), findsOneWidget);
    // Selection mode is over; the one left keeps its suggestion.
    expect(find.text('Move to…'), findsNothing);
    expect(_row('Fresh f3'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(BoardStore.instance.containsPlace(_coffee, 'f1'), isFalse);
    expect(BoardStore.instance.containsPlace(_coffee, 'f2'), isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Select → Select all → Delete removes all, one UNDO restores', (
    tester,
  ) async {
    await _pumpInbox(tester);
    await tester.tap(find.text('Select'));
    await _settle(tester);
    expect(find.text('0 selected'), findsWidgets);
    await tester.tap(find.text('Select all'));
    await _settle(tester);
    expect(find.text('3 selected'), findsWidgets);

    await tester.tap(find.byTooltip('Delete'));
    await _settle(tester);
    for (final id in ['f1', 'f2', 'f3']) {
      expect(PlaceStore.instance.byIdOrNull(id), isNull);
    }
    expect(find.text('Inbox zero'), findsOneWidget);
    expect(
      find.text('Everything is filed. New places you add will wait here.'),
      findsOneWidget,
    );
    expect(find.text('Deleted 3 places'), findsOneWidget);

    await tester.tap(find.text('UNDO'));
    await _settle(tester);
    for (final id in ['f1', 'f2', 'f3']) {
      expect(PlaceStore.instance.byIdOrNull(id), isNotNull);
    }
    expect(_row('Fresh f1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
  });

  for (final (width, textScale) in [(360.0, 1.0), (320.0, 1.0), (360.0, 1.3)]) {
    testWidgets('selection bar fits a ${width.toInt()}dp phone at '
        '${textScale}x text', (tester) async {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: Size(width, 720),
            textScaler: TextScaler.linear(textScale),
          ),
          child: const MaterialApp(home: InboxScreen()),
        ),
      );
      await tester.pump();
      await tester.longPress(_row('Fresh f1'));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Move to…'), findsOneWidget);
      expect(find.byTooltip('Delete'), findsOneWidget);
    });
  }

  testWidgets('Cancel leaves selection mode without changes', (tester) async {
    await _pumpInbox(tester);
    await tester.longPress(_row('Fresh f1'));
    await _settle(tester);
    await tester.tap(find.byTooltip('Cancel'));
    await _settle(tester);
    expect(find.text('Move to…'), findsNothing);
    expect(find.text('Other folder…'), findsNWidgets(3));
  });

  testWidgets('a row swipes to Delete (the place), with UNDO', (tester) async {
    await _pumpInbox(tester);
    await tester.drag(_row('Fresh f2'), const Offset(-120, 0));
    await tester.pump();
    expect(find.text('Delete'), findsOneWidget);
    await tester.pumpAndSettle();

    await tester.drag(_row('Fresh f2'), const Offset(-600, 0));
    await _settle(tester);
    expect(PlaceStore.instance.byIdOrNull('f2'), isNull);
    expect(find.text('Deleted “Fresh f2”'), findsOneWidget);

    await tester.tap(find.text('UNDO'));
    await _settle(tester);
    expect(PlaceStore.instance.byIdOrNull('f2'), isNotNull);
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('a place with no matching folder offers "Move to folder…"', (
    tester,
  ) async {
    // Only an empty folder exists: nothing to suggest.
    await BoardStore.instance.deleteBoard(_tokyo);
    await BoardStore.instance.deleteBoard(_coffee);
    await BoardStore.instance.createBoard('Empty');
    await _pumpInbox(tester);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('Move to folder…'), findsWidgets);
    await tester.pump(const Duration(seconds: 1));
  });

  test('inboxPlaces ignores places already in a folder', () {
    final board = BoardStore.instance.byIdOrNull(_tokyo)!;
    final ids = inboxPlaces(PlaceStore.instance.places.value, [
      board,
    ], const <Board>[]).map((p) => p.id);
    expect(ids, ['f3', 'f2', 'f1']);
  });
}

abstract final class MockPlaceNames {
  static const gogo = '五感 (Gogo)';
}
