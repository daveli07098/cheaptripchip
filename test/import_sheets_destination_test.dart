import 'dart:io';

import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/services/import_service.dart';
import 'package:cheaptripchip/services/my_maps_import.dart';
import 'package:cheaptripchip/services/trip_share.dart';
import 'package:cheaptripchip/widgets/import_sheet.dart';
import 'package:cheaptripchip/widgets/my_maps_import_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final map = parseMyMapsKml(
    File('test/fixtures/my_maps_sample.kml').readAsStringSync(),
  );

  setUp(() async {
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    await Future<void>.delayed(Duration.zero);
  });

  testWidgets('My Maps preview saves to Inbox by default and offers a new '
      'folder named after the map (never "temp")', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<ImportResult>(
                context: context,
                isScrollControlled: true,
                builder: (_) =>
                    MyMapsImportSheet(mid: 'x', loader: (_) async => map),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Save to'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.text('Folder name'), findsNothing);

    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.textContaining('New folder “'), findsOneWidget);
    await tester.tap(find.textContaining('New folder “'));
    await tester.pumpAndSettle();

    expect(find.text('Folder name'), findsOneWidget);
    final name = tester
        .widget<TextField>(find.widgetWithText(TextField, 'Folder name'))
        .controller!
        .text;
    expect(name, ImportService.myMapsFolderName(map));
    expect(name, isNot('temp'));
  });

  testWidgets('shared trip preview imports into the Inbox by default', (
    tester,
  ) async {
    final boardsBefore = BoardStore.instance.boards.value.length;
    ImportResult? result;
    final bundle = TripBundle(
      title: 'Friend trip',
      places: PlaceStore.instance.places.value.take(1).toList(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await ImportSheet.show(context, bundle),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Save to'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);

    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(result?.toInbox, isTrue);
    expect(BoardStore.instance.boards.value.length, boardsBefore);
  });
}
