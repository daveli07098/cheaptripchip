import 'dart:convert';

import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/services/extraction_cache.dart';
import 'package:cheaptripchip/services/ai_service.dart';
import 'package:cheaptripchip/services/geocoding_service.dart';
import 'package:cheaptripchip/services/place_extractor.dart';
import 'package:cheaptripchip/widgets/accessible_emoji.dart';
import 'package:cheaptripchip/widgets/add_find_sheet.dart';
import 'package:cheaptripchip/widgets/place_card.dart';
import 'package:cheaptripchip/services/import_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

PlaceExtractor _extractor(Map<String, Object?> aiJson) => PlaceExtractor(
  ai: AiService(
    apiKey: 'test-key',
    client: MockClient(
      (req) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'choices': [
              {
                'message': {'content': jsonEncode(aiJson)},
              },
            ],
          }),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    ),
  ),
  geocoder: GeocodingService(
    client: MockClient((req) async => http.Response('[]', 200)),
  ),
  metadataFetcher: (uri) async => null,
  cache: MemoryExtractionCache(),
  delay: (d) async {},
);

Future<void> _openSheet(WidgetTester tester, PlaceExtractor extractor) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => AddFindSheet(extractor: extractor),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'a caption');
  await tester.tap(find.text('Save place'));
  await _settle(tester);
}

/// pumpAndSettle can't settle while the sheet's busy spinner animates
/// behind a dialog — pump a bounded number of frames instead.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Map<String, Object?> _spot(String name, double lat, double lng, [double? c]) =>
    {
      'name': name,
      'latitude': lat,
      'longitude': lng,
      'category': 'cafe',
      'areaLabel': 'Testville',
      'confidence': ?c,
    };

void main() {
  setUp(() async {
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    await Future<void>.delayed(Duration.zero);
  });

  testWidgets('multi-place post shows a ticked checklist and saves the '
      'ticked ones', (tester) async {
    final before = PlaceStore.instance.places.value.length;
    await _openSheet(
      tester,
      _extractor({
        'places': [
          _spot('Zeta Cafe', -40.1, 170.1),
          _spot('Eta Cafe', -40.2, 170.2),
          _spot('Theta Cafe', -40.3, 170.3),
        ],
      }),
    );

    expect(find.text('3 places in this post'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(3));
    expect(
      find.descendant(
        of: find.byType(CheckboxListTile),
        matching: find.byType(AccessibleEmoji),
      ),
      findsNWidgets(3),
    );
    await tester.tap(find.text('Eta Cafe'));
    await tester.pump();
    await tester.tap(find.text('Save 2 places'));
    await _settle(tester);

    final names = PlaceStore.instance.places.value.map((p) => p.name);
    expect(names, containsAll(['Zeta Cafe', 'Theta Cafe']));
    expect(names, isNot(contains('Eta Cafe')));
    expect(PlaceStore.instance.places.value.length, before + 2);
    expect(find.text('Saved to'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.byType(PlaceCard), findsNWidgets(2));
  });

  testWidgets('a duplicate offers merge, which notes the post on the '
      'existing place instead of saving a copy', (tester) async {
    final existing = PlaceStore.instance.places.value.first;
    final before = PlaceStore.instance.places.value.length;
    await _openSheet(
      tester,
      _extractor({
        'places': [
          {
            ..._spot(
              existing.name,
              existing.location.latitude,
              existing.location.longitude,
            ),
            'sourceHandle': '@new.source',
          },
          _spot('Brand New Cafe', -41.0, 171.0),
        ],
      }),
    );
    await tester.tap(find.text('Save 2 places'));
    await _settle(tester);

    expect(find.text('Already saved'), findsOneWidget);
    await tester.tap(find.text('Merge'));
    await _settle(tester);

    final store = PlaceStore.instance;
    expect(store.places.value.length, before + 1);
    expect(
      store.byId(existing.id).extraNotes.map((n) => n.text),
      contains('Also saved from a post by @new.source'),
    );
    expect(find.text('Saved to'), findsOneWidget);
    expect(find.text('Merged 1 into saved places.'), findsOneWidget);
  });

  testWidgets('a low-confidence guess asks "Which one?" and is never saved '
      'silently', (tester) async {
    final before = PlaceStore.instance.places.value.length;
    await _openSheet(
      tester,
      _extractor({
        'places': [
          {
            ..._spot('Maybe Cafe', -42.0, 172.0, 0.3),
            'alternatives': [
              {'name': 'Maybe Cafe Annex', 'region': 'Testville'},
            ],
          },
        ],
      }),
    );

    expect(find.text('Which one?'), findsOneWidget);
    expect(find.text('Maybe Cafe Annex'), findsOneWidget);
    await tester.tap(find.text('None of these — skip'));
    await _settle(tester);

    expect(PlaceStore.instance.places.value.length, before);
    expect(find.text('Nothing saved.'), findsOneWidget);
  });

  testWidgets('caption fetch failure offers "Use a screenshot instead"', (
    tester,
  ) async {
    final extractor = _extractor({});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AddFindSheet(
            extractor: extractor,
            initialText: 'https://www.instagram.com/reel/abc/',
            autoExtract: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Use a screenshot instead'), findsOneWidget);
    expect(find.text('Screenshot'), findsOneWidget);
  });

  group('save destination', () {
    Future<void> pumpSheet(
      WidgetTester tester,
      PlaceExtractor extractor, {
      VoidCallback? onImportList,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddFindSheet(
              extractor: extractor,
              onImportList: onImportList,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Map<String, Object?> single(String name) => {
      'places': [_spot(name, -43.0, 173.0)],
    };

    testWidgets('defaults to Inbox: shows "Saved to Inbox", no folder gets '
        'the place', (tester) async {
      BoardStore.instance.bindRepository(LocalBoardRepository());
      await tester.pump();
      await pumpSheet(tester, _extractor(single('Inbox Cafe')));
      expect(find.text('Add a place'), findsOneWidget);
      expect(find.text('Inbox'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'a caption');
      await tester.tap(find.text('Save place'));
      await _settle(tester);

      final place = PlaceStore.instance.places.value.firstWhere(
        (p) => p.name == 'Inbox Cafe',
      );
      expect(BoardStore.instance.boardsContaining(place.id), isEmpty);
      expect(find.text('Saved to'), findsOneWidget);
      expect(find.byType(PlaceCard), findsOneWidget);
      expect(find.text('Add another'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Open details'), findsOneWidget);

      await tester.tap(find.text('Add another'));
      await tester.pump();
      expect(find.text('Save place'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('a chosen folder receives the saved place', (tester) async {
      BoardStore.instance.bindRepository(LocalBoardRepository());
      await tester.pump();
      final folder = await BoardStore.instance.createBoard('Tokyo trip');
      await pumpSheet(tester, _extractor(single('Folder Cafe')));

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tokyo trip'));
      await tester.pumpAndSettle();
      expect(find.text('Tokyo trip'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'a caption');
      await tester.tap(find.text('Save place'));
      await _settle(tester);

      final place = PlaceStore.instance.places.value.firstWhere(
        (p) => p.name == 'Folder Cafe',
      );
      expect(BoardStore.instance.containsPlace(folder.id, place.id), isTrue);
      expect(find.text('Saved to'), findsOneWidget);
      expect(find.text('Tokyo trip'), findsOneWidget);
    });

    testWidgets('the clipboard is read only when Paste is tapped', (
      tester,
    ) async {
      var reads = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') {
            reads++;
            return <String, Object?>{'text': 'https://example.com/post'};
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpSheet(tester, _extractor(single('X')));
      expect(reads, 0);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );

      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'https://example.com/post',
      );
    });

    testWidgets('"Import a list" shows only with a callback, closes the '
        'sheet and calls it', (tester) async {
      await pumpSheet(tester, _extractor(single('X')));
      expect(find.text('Import a list'), findsNothing);

      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => AddFindSheet(
                    extractor: _extractor(single('X')),
                    onImportList: () => opened++,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import a list'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(find.text('Add a place'), findsNothing);
    });

    test('ImportDestination defaults to the Inbox', () {
      expect(ImportDestination.inbox, isA<ImportToInbox>());
    });
  });

  test('ExtractedPlace.needsConfirmation threshold', () {
    const place = Place(
      id: 'x',
      name: 'X',
      areaLabel: '',
      region: '',
      category: PlaceCategory.cafe,
      location: LatLng(0, 0),
      descriptionEn: '',
      originalCaption: '',
      address: '',
      hours: '',
      sourceHandle: '',
      sourcePlatform: SourcePlatform.instagram,
    );
    expect(
      const ExtractedPlace(place: place, confidence: 0.59).needsConfirmation,
      isTrue,
    );
    expect(
      const ExtractedPlace(place: place, confidence: 0.6).needsConfirmation,
      isFalse,
    );
    expect(
      const ExtractedPlace(
        place: place,
        geocodeAmbiguous: true,
      ).needsConfirmation,
      isTrue,
    );
  });
}
