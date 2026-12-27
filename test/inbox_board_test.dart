import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:cheaptripchip/models/board.dart';
import 'package:cheaptripchip/models/inbox.dart';
import 'package:cheaptripchip/models/place.dart';

Place _place(
  String id,
  PlaceCategory category, {
  String region = 'Region',
  String countryCode = '',
}) => Place(
  id: id,
  name: 'Place $id',
  areaLabel: 'Area',
  region: region,
  category: category,
  location: const LatLng(0, 0),
  descriptionEn: '',
  originalCaption: '',
  address: '',
  hours: '',
  sourceHandle: '@handle',
  sourcePlatform: SourcePlatform.instagram,
  countryCode: countryCode,
);

Board _board(String id, String name, List<String> placeIds) => Board(
  id: id,
  name: name,
  emoji: '📌',
  sections: [
    if (placeIds.isNotEmpty) BoardSection(title: 'Food', placeIds: placeIds),
  ],
);

void main() {
  group('inboxBoard', () {
    test('returns null when every place is already referenced', () {
      final places = [
        _place('p1', PlaceCategory.restaurant),
        _place('p2', PlaceCategory.cafe),
      ];
      final boards = [
        const Board(
          id: 'b1',
          name: 'Trip',
          emoji: '🗼',
          sections: [
            BoardSection(title: 'Food', placeIds: ['p1']),
            BoardSection(title: 'Cafés', placeIds: ['p2']),
          ],
        ),
      ];

      expect(inboxBoard(places, boards), isNull);
    });

    test(
      'groups unreferenced places by category into one board with sections',
      () {
        final places = [
          _place('p1', PlaceCategory.restaurant),
          _place('p2', PlaceCategory.cafe),
          _place('p3', PlaceCategory.restaurant),
        ];
        final boards = [
          const Board(
            id: 'b1',
            name: 'Trip',
            emoji: '🗼',
            sections: [
              BoardSection(title: 'Food', placeIds: ['p3']),
            ],
          ),
        ];

        final board = inboxBoard(places, boards);

        expect(board, isNotNull);
        expect(board!.id, inboxBoardId);
        expect(board.name, 'Inbox');
        expect(board.emoji, '📥');
        expect(isInbox(board), isTrue);
        expect(board.sections.length, 2);

        final restaurantSection = board.sections.firstWhere(
          (s) => s.title == PlaceCategory.restaurant.labelEn,
        );
        expect(restaurantSection.placeIds, ['p1']);

        final cafeSection = board.sections.firstWhere(
          (s) => s.title == PlaceCategory.cafe.labelEn,
        );
        expect(cafeSection.placeIds, ['p2']);
      },
    );

    test('keeps the store order (newest saved first)', () {
      final places = [
        _place('newest', PlaceCategory.cafe),
        _place('middle', PlaceCategory.restaurant),
        _place('oldest', PlaceCategory.cafe),
      ];

      final board = inboxBoard(places, const [])!;

      expect(board.sections.first.title, PlaceCategory.cafe.labelEn);
      expect(board.sections.first.placeIds, ['newest', 'oldest']);
      expect(board.sections.last.placeIds, ['middle']);
    });

    test('isInbox is false for a regular board', () {
      expect(isInbox(_board('b1', 'Trip', const ['p1'])), isFalse);
    });
  });

  group('suggestFolder', () {
    final tokyo1 = _place(
      't1',
      PlaceCategory.cafe,
      region: 'Tokyo',
      countryCode: 'JP',
    );
    final tokyo2 = _place(
      't2',
      PlaceCategory.cafe,
      region: 'Tokyo, Japan',
      countryCode: 'JP',
    );
    final osaka1 = _place(
      'o1',
      PlaceCategory.food,
      region: 'Osaka',
      countryCode: 'JP',
    );
    final osaka2 = _place(
      'o2',
      PlaceCategory.food,
      region: 'Osaka',
      countryCode: 'JP',
    );
    final osaka3 = _place(
      'o3',
      PlaceCategory.food,
      region: 'Osaka',
      countryCode: 'JP',
    );
    final paris = _place(
      'p1',
      PlaceCategory.food,
      region: 'Paris',
      countryCode: 'FR',
    );
    final all = [tokyo1, tokyo2, osaka1, osaka2, osaka3, paris];

    test('a city match beats a bigger country-only match', () {
      final newTokyo = _place(
        'new',
        PlaceCategory.cafe,
        region: 'tokyo',
        countryCode: 'jp',
      );
      final boards = [
        _board('osaka', 'Osaka eats', ['o1', 'o2', 'o3']),
        _board('tokyo', 'Tokyo', ['t1']),
      ];

      expect(suggestFolder(newTokyo, boards, all)?.id, 'tokyo');
    });

    test('falls back to the country when no city matches', () {
      final kyoto = _place(
        'new',
        PlaceCategory.cafe,
        region: 'Kyoto',
        countryCode: 'JP',
      );
      final boards = [
        _board('paris', 'Paris', ['p1']),
        _board('osaka', 'Osaka eats', ['o1', 'o2']),
      ];

      expect(suggestFolder(kyoto, boards, all)?.id, 'osaka');
    });

    test('no shared city or country → null', () {
      final lisbon = _place(
        'new',
        PlaceCategory.cafe,
        region: 'Lisbon',
        countryCode: 'PT',
      );
      final boards = [
        _board('tokyo', 'Tokyo', ['t1', 't2']),
        _board('paris', 'Paris', ['p1']),
      ];

      expect(suggestFolder(lisbon, boards, all), isNull);
    });

    test('unknown city and country never match', () {
      final unknown = _place('new', PlaceCategory.cafe, region: 'Unknown');
      final unknownOnBoard = _place('u', PlaceCategory.cafe, region: '');
      final boards = [
        _board('b', 'Misc', ['u']),
      ];

      expect(suggestFolder(unknown, boards, [unknownOnBoard]), isNull);
    });

    test('empty boards and the Inbox are never suggested', () {
      final newTokyo = _place(
        'new',
        PlaceCategory.cafe,
        region: 'Tokyo',
        countryCode: 'JP',
      );
      final inbox = inboxBoard(all, const [])!;
      final boards = [inbox, _board('empty', 'Empty', const [])];

      expect(suggestFolder(newTokyo, boards, all), isNull);
    });

    test('the place itself does not count towards its own board', () {
      final boards = [
        _board('solo', 'Solo', ['t1']),
      ];

      expect(suggestFolder(tokyo1, boards, all), isNull);
    });

    test('ties go to the bigger board, then by name', () {
      final newTokyo = _place(
        'new',
        PlaceCategory.cafe,
        region: 'Tokyo',
        countryCode: 'JP',
      );
      final bigger = [
        _board('a', 'Alpha', ['t1']),
        _board('b', 'Beta', ['t2', 'p1']),
      ];
      expect(suggestFolder(newTokyo, bigger, all)?.id, 'b');

      final sameSize = [
        _board('z', 'zeta', ['t1']),
        _board('a', 'Alpha', ['t2']),
      ];
      expect(suggestFolder(newTokyo, sameSize, all)?.id, 'a');
    });
  });
}
