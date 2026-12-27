import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/models/inbox.dart';
import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/screens/inbox_screen.dart';
import 'package:cheaptripchip/utils/folders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

Place _place(String id) => Place(
  id: id,
  name: 'Place $id',
  areaLabel: 'Area',
  region: 'Tokyo, Japan',
  category: PlaceCategory.cafe,
  location: const LatLng(0, 0),
  descriptionEn: '',
  originalCaption: '',
  address: '',
  hours: '',
  sourceHandle: '@h',
  sourcePlatform: SourcePlatform.instagram,
);

Board _board(String id, String name, List<List<String>> sections) => Board(
  id: id,
  name: name,
  emoji: '📌',
  sections: [
    for (var i = 0; i < sections.length; i++)
      BoardSection(title: 'S$i', placeIds: sections[i]),
  ],
);

void main() {
  final places = {
    for (final id in ['a', 'b', 'c', 'd', 'e']) id: _place(id),
  };

  group('folderPlaceIds / folderPlaces', () {
    test('section order, each id once', () {
      final board = _board('b', 'Trip', [
        ['a', 'b'],
        ['b', 'c'],
      ]);
      expect(folderPlaceIds(board), ['a', 'b', 'c']);
    });

    test('skips ids that no longer resolve', () {
      final board = _board('b', 'Trip', [
        ['a', 'gone', 'c'],
      ]);
      expect(folderPlaces(board, places).map((p) => p.id), ['a', 'c']);
    });
  });

  group('folderCover', () {
    test('first four resolvable places', () {
      final board = _board('b', 'Trip', [
        ['gone', 'a', 'b'],
        ['c', 'd', 'e'],
      ]);
      expect(folderCover(board, places).map((p) => p.id), ['a', 'b', 'c', 'd']);
    });

    test('fewer for a small or empty folder', () {
      expect(
        folderCover(
          _board('b', 'Trip', [
            ['a'],
          ]),
          places,
        ).map((p) => p.id),
        ['a'],
      );
      expect(folderCover(_board('b', 'Empty', const []), places), isEmpty);
    });
  });

  group('folderTagFor', () {
    final tokyo = _board('t', 'Tokyo', [
      ['a', 'b'],
    ]);
    final cafes = _board('c', 'Cafés', [
      ['b'],
    ]);

    test('Inbox when in no folder', () {
      final tag = folderTagFor('e', [tokyo, cafes]);
      expect(tag.label, kInboxName);
      expect(tag.isInbox, isTrue);
    });

    test('the folder name when in one', () {
      final tag = folderTagFor('a', [tokyo, cafes]);
      expect(tag.label, 'Tokyo');
      expect(tag.isInbox, isFalse);
    });

    test('"N folders" when in several', () {
      expect(folderTagFor('b', [tokyo, cafes]).label, '2 folders');
    });

    test('shared folders count when passed in (as All places does)', () {
      final shared = _board('s', 'Shared trip', [
        ['e'],
      ]);
      final tag = folderTagFor('e', [tokyo, cafes, shared]);
      expect(tag.label, 'Shared trip');
      expect(tag.isInbox, isFalse);
    });
  });

  group('inboxPlaces', () {
    test('places in no personal or shared folder, in store order', () {
      final list = [
        for (final id in ['e', 'd', 'c', 'b', 'a']) places[id]!,
      ];
      final personal = [
        _board('t', 'Tokyo', [
          ['a'],
        ]),
      ];
      final shared = [
        _board('s', 'Shared', [
          ['c'],
        ]),
      ];
      expect(inboxPlaces(list, personal, shared).map((p) => p.id), [
        'e',
        'd',
        'b',
      ]);
      expect(inboxPlaces(const [], personal, shared), isEmpty);
    });
  });

  group('PlaceSelection', () {
    test('long-press start ticks one; un-ticking the last leaves', () {
      final s = PlaceSelection()..start('a');
      expect(s.active, isTrue);
      expect(s.ids, {'a'});
      s.toggle('b');
      expect(s.count, 2);
      s
        ..toggle('a')
        ..toggle('b');
      expect(s.active, isFalse);
      expect(s.count, 0);
    });

    test('"Select" enters with nothing ticked; Select all; clear', () {
      var notified = 0;
      final s = PlaceSelection()..addListener(() => notified++);
      s.start();
      expect(s.active, isTrue);
      expect(s.count, 0);
      s.selectAll(['a', 'b', 'c']);
      expect(s.ids, {'a', 'b', 'c'});
      s.clear();
      expect(s.active, isFalse);
      expect(s.ids, isEmpty);
      expect(notified, 3);
      // Clearing an idle selection doesn't notify.
      s.clear();
      expect(notified, 3);
    });

    test('retainOnly drops ids that left the list', () {
      final s = PlaceSelection()..selectAll(['a', 'b', 'c']);
      s.retainOnly({'a', 'c'});
      expect(s.ids, {'a', 'c'});
      expect(s.contains('b'), isFalse);
    });
  });
}
