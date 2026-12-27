import 'package:latlong2/latlong.dart';

import '../data/board_store.dart';
import '../data/place_store.dart';
import '../models/board.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import 'my_maps_import.dart';
import 'trip_share.dart';

/// Where an import lands. Everything defaults to the [inbox] (places in no
/// folder); the preview sheets let the user pick a folder instead.
sealed class ImportDestination {
  const ImportDestination();

  /// Places are only added to the PlaceStore — no folder is touched.
  static const ImportDestination inbox = ImportToInbox();
}

/// Flat import: no folder is created, the list's sections are dropped.
class ImportToInbox extends ImportDestination {
  const ImportToInbox();
}

/// Merges the import (sections kept) into the existing folder [boardId].
class ImportToFolder extends ImportDestination {
  const ImportToFolder(this.boardId);

  final String boardId;
}

/// Creates a new folder [name] (blank = the list's own name) that keeps the
/// list's sections; [emoji] overrides the importer's default.
class ImportToNewFolder extends ImportDestination {
  const ImportToNewFolder(this.name, {this.emoji});

  final String name;
  final String? emoji;
}

/// Outcome of [ImportService.importBundle].
class ImportResult {
  const ImportResult({
    required this.board,
    required this.added,
    required this.alreadySaved,
  });

  /// The folder that now holds the imported places: the new or existing
  /// folder, or — for an Inbox import — an unstored placeholder carrying the
  /// Inbox name/emoji (`isInbox(board)`), so `board.name` is always the
  /// destination to show the user.
  final Board board;

  /// Whether the import went to the Inbox (no folder involved).
  bool get toInbox => isInbox(board);

  /// Places newly saved to the [PlaceStore].
  final int added;

  /// Bundle places that matched an existing saved place and were reused.
  final int alreadySaved;
}

/// Imports a shared [TripBundle] into the stores. Pure logic — no widgets —
/// so it can be unit-tested against injected local repositories.
class ImportService {
  ImportService._();

  /// Two places closer than this (and with the same name) are duplicates.
  static const duplicateRadiusMeters = 50.0;

  static const importedBoardEmoji = '🔗';
  static const importedSectionTitle = 'Shared';

  static const _distance = Distance();

  /// Whether [a] and [b] are the same real-world place: same name
  /// (case-insensitive, trimmed) and within [duplicateRadiusMeters].
  static bool isDuplicate(Place a, Place b) {
    if (a.name.trim().toLowerCase() != b.name.trim().toLowerCase()) {
      return false;
    }
    return _distance.as(LengthUnit.Meter, a.location, b.location) <=
        duplicateRadiusMeters;
  }

  /// Saves every place in [bundle] not already saved. For
  /// [ImportToNewFolder] (the bundle's title when its name is blank) it also
  /// creates one board (emoji 🔗) whose single "Shared" section holds all of
  /// the bundle's places — new ids for added places, the existing ids for
  /// duplicates. Duplicates inside the bundle itself collapse to one.
  static Future<ImportResult> importBundle(
    TripBundle bundle, {
    ImportDestination destination = ImportDestination.inbox,
    PlaceStore? placeStore,
    BoardStore? boardStore,
  }) {
    final title = bundle.title.trim().isEmpty
        ? 'Shared trip'
        : bundle.title.trim();
    return importSections(
      boardName: title,
      emoji: importedBoardEmoji,
      sections: [ImportSection(importedSectionTitle, bundle.places)],
      destination: destination,
      placeStore: placeStore,
      boardStore: boardStore,
    );
  }

  static const myMapsBoardEmoji = '🗺️';
  static const defaultMyMapsBoardName = 'Google My Maps';

  /// The folder name offered for [map]: its title, else
  /// [defaultMyMapsBoardName].
  static String myMapsFolderName(MyMapsDocument map) =>
      map.title.trim().isEmpty ? defaultMyMapsBoardName : map.title.trim();

  /// Imports the chosen layers of a Google My Maps export, one section per
  /// layer, in map order, into [destination]: the Inbox (default, flat), an
  /// existing folder, or a new folder (emoji 🗺️; a blank name falls back to
  /// the map's title). Area-label pins ([MyMapsPlacemark.isAreaLabel]) are
  /// left out unless [skipAreaLabels] is false.
  static Future<ImportResult> importMyMaps(
    MyMapsDocument map, {
    required List<MyMapsFolder> folders,
    ImportDestination destination = ImportDestination.inbox,
    bool skipAreaLabels = true,
    PlaceStore? placeStore,
    BoardStore? boardStore,
  }) {
    // Ids only need to be unique: a millisecond stamp plus a running index
    // (1,700+ places are created within the same millisecond).
    final stamp = DateTime.now().millisecondsSinceEpoch;
    var index = 0;
    final mapTitle = map.title.isEmpty ? defaultMyMapsBoardName : map.title;
    return importSections(
      boardName: myMapsFolderName(map),
      emoji: myMapsBoardEmoji,
      sections: [
        for (final folder in folders)
          ImportSection(folder.name, [
            for (final placemark in folder.placemarks)
              if (!skipAreaLabels || !placemark.isAreaLabel)
                placemark.toPlace(
                  id: 'mm-$stamp-${index++}',
                  mapTitle: mapTitle,
                ),
          ]),
      ],
      destination: destination,
      placeStore: placeStore,
      boardStore: boardStore,
    );
  }

  /// Core of every import: saves each incoming place that isn't already
  /// saved (one [PlaceStore.addAll] batch), then files them per
  /// [destination] — new ids for added places, existing ids for duplicates
  /// of saved places ([isDuplicate]). Duplicates within the import collapse
  /// into the first occurrence (which may then sit in several sections).
  /// Empty sections are dropped.
  ///
  /// - [ImportToInbox]: nothing else; sections are dropped.
  /// - [ImportToFolder]: sections are merged into that folder (same-titled
  ///   sections are extended, new titles appended). A folder that no longer
  ///   exists falls back to the Inbox.
  /// - [ImportToNewFolder]: one new board named after the destination (or
  ///   [boardName]) with a section per entry.
  ///
  /// [destination] defaults to a new board named [boardName] (the
  /// pre-destination behaviour), which callers such as "stop sharing" rely
  /// on; the import entry points default to the Inbox instead.
  static Future<ImportResult> importSections({
    required String boardName,
    required String emoji,
    required List<ImportSection> sections,
    ImportDestination? destination,
    PlaceStore? placeStore,
    BoardStore? boardStore,
  }) async {
    final places = placeStore ?? PlaceStore.instance;
    final boards = boardStore ?? BoardStore.instance;

    final known = DuplicateIndex(places.places.value);
    final existingIds = {for (final p in places.places.value) p.id};
    final toAdd = <Place>[];
    final matchedExisting = <String>{};
    final boardSections = <BoardSection>[];

    for (final section in sections) {
      final ids = <String>[];
      for (final incoming in section.places) {
        final match = known.find(incoming);
        final String id;
        if (match != null) {
          id = match.id;
          if (existingIds.contains(id)) matchedExisting.add(id);
        } else {
          toAdd.add(incoming);
          known.add(incoming);
          id = incoming.id;
        }
        if (!ids.contains(id)) ids.add(id);
      }
      if (ids.isNotEmpty) {
        boardSections.add(BoardSection(title: section.title, placeIds: ids));
      }
    }

    await places.addAll(toAdd);
    final target = destination ?? ImportToNewFolder(boardName);
    final Board board;
    switch (target) {
      case ImportToInbox():
        board = _inboxPlaceholder;
      case ImportToFolder(:final boardId):
        final existing = boards.byIdOrNull(boardId);
        if (existing == null) {
          board = _inboxPlaceholder;
        } else {
          board = existing.copyWith(
            sections: _mergeSections(existing.sections, boardSections),
          );
          await boards.restoreBoards([board]);
        }
      case ImportToNewFolder(:final name, emoji: final folderEmoji):
        board = await boards.createBoard(
          name.trim().isEmpty ? boardName : name.trim(),
          emoji: folderEmoji ?? emoji,
          sections: boardSections,
        );
    }
    return ImportResult(
      board: board,
      added: toAdd.length,
      alreadySaved: matchedExisting.length,
    );
  }
}

/// The Inbox is derived (places in no folder), never stored; imports into it
/// report this stand-in as their [ImportResult.board].
const Board _inboxPlaceholder = Board(
  id: inboxBoardId,
  name: kInboxName,
  emoji: kInboxEmoji,
  sections: [],
);

/// [incoming] sections folded into [existing]: a section with the same title
/// gains the ids it lacks, other sections are appended.
List<BoardSection> _mergeSections(
  List<BoardSection> existing,
  List<BoardSection> incoming,
) {
  final merged = [...existing];
  for (final section in incoming) {
    final i = merged.indexWhere((s) => s.title == section.title);
    if (i == -1) {
      merged.add(section);
    } else {
      final have = merged[i].placeIds.toSet();
      merged[i] = merged[i].copyWith(
        placeIds: [
          ...merged[i].placeIds,
          for (final id in section.placeIds)
            if (have.add(id)) id,
        ],
      );
    }
  }
  return merged;
}

/// One named group of places to import — becomes one [BoardSection].
class ImportSection {
  const ImportSection(this.title, this.places);

  final String title;
  final List<Place> places;
}

/// Places bucketed by normalised name, so [ImportService.isDuplicate]
/// checks only same-name candidates: O(1) per lookup instead of scanning
/// every saved place (an import of 1,700 places into 1,700 saved ones
/// would otherwise be ~3 million distance checks).
class DuplicateIndex {
  DuplicateIndex([Iterable<Place> places = const []]) {
    places.forEach(add);
  }

  final Map<String, List<Place>> _byName = {};

  static String _key(Place p) => p.name.trim().toLowerCase();

  void add(Place place) =>
      _byName.putIfAbsent(_key(place), () => []).add(place);

  /// The first indexed place [ImportService.isDuplicate] of [place], or null.
  Place? find(Place place) {
    final candidates = _byName[_key(place)];
    if (candidates == null) return null;
    for (final candidate in candidates) {
      if (ImportService.isDuplicate(candidate, place)) return candidate;
    }
    return null;
  }
}
