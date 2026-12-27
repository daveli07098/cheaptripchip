import 'board.dart';
import 'place.dart';

/// Display name of the auto-generated Inbox board (see [inboxBoard]).
const String kInboxName = 'Inbox';

/// Emoji of the auto-generated Inbox board.
const String kInboxEmoji = '📥';

/// Auto-generated "Inbox" board for [places] not referenced by any section
/// in [boards] — the finds that still wait to be filed into a folder.
///
/// Grouped one section per category. [Place] has no saved-at field, but both
/// place repositories already deliver newest-saved first (the local one
/// inserts at the front, Firestore sorts by `savedAt` desc), so input order
/// is kept: each section lists its places newest first, and sections are
/// ordered by their newest place.
///
/// Returns null when every place is already referenced by a board — i.e.
/// the inbox is empty. Never backed by BoardStore (no repository row).
Board? inboxBoard(List<Place> places, List<Board> boards) {
  final referencedIds = <String>{
    for (final board in boards)
      for (final section in board.sections) ...section.placeIds,
  };
  final unreferenced = places.where((p) => !referencedIds.contains(p.id));
  if (unreferenced.isEmpty) return null;

  // Group by category, preserving the order categories are first encountered.
  final byCategory = <PlaceCategory, List<String>>{};
  for (final place in unreferenced) {
    byCategory.putIfAbsent(place.category, () => []).add(place.id);
  }

  return Board(
    id: inboxBoardId,
    name: kInboxName,
    emoji: kInboxEmoji,
    sections: [
      for (final entry in byCategory.entries)
        BoardSection(title: entry.key.labelEn, placeIds: entry.value),
    ],
  );
}

/// Whether [board] is the auto-generated Inbox (see [inboxBoard]).
bool isInbox(Board board) => board.id == inboxBoardId;

/// The folder (board) [place] most likely belongs in, judged by where the
/// places already on each board are: the board with the most places in the
/// same city wins; failing any city match, the one with the most places in
/// the same country. Ties go to the board with more places, then to the
/// name (alphabetical, case-insensitive). Returns null when no board shares
/// [place]'s city or country.
///
/// The Inbox and empty boards are never suggested, [place] itself never
/// counts towards a board's score, and blank / "Unknown" cities or country
/// codes never match.
Board? suggestFolder(Place place, List<Board> boards, List<Place> allPlaces) {
  final city = place.city.toLowerCase();
  final country = place.countryCode.trim().toUpperCase();
  if (city.isEmpty && country.isEmpty) return null;

  final placesById = {for (final p in allPlaces) p.id: p};
  Board? best;
  var bestScore = const _FolderScore(0, 0, 0);

  for (final board in boards) {
    if (isInbox(board)) continue;
    final ids = <String>{
      for (final section in board.sections) ...section.placeIds,
    }..remove(place.id);
    if (ids.isEmpty) continue;

    var cityHits = 0;
    var countryHits = 0;
    for (final id in ids) {
      final other = placesById[id];
      if (other == null) continue;
      if (city.isNotEmpty && other.city.toLowerCase() == city) cityHits++;
      if (country.isNotEmpty &&
          other.countryCode.trim().toUpperCase() == country) {
        countryHits++;
      }
    }
    if (cityHits == 0 && countryHits == 0) continue;

    final score = _FolderScore(cityHits, countryHits, ids.length);
    final cmp = score.compareTo(bestScore);
    if (best == null ||
        cmp > 0 ||
        (cmp == 0 &&
            board.name.toLowerCase().compareTo(best.name.toLowerCase()) < 0)) {
      best = board;
      bestScore = score;
    }
  }
  return best;
}

/// Tiered ranking for [suggestFolder]: city matches always beat country
/// matches, whatever the counts; board size breaks the remaining ties.
class _FolderScore implements Comparable<_FolderScore> {
  const _FolderScore(this.cityHits, this.countryHits, this.size);

  final int cityHits;
  final int countryHits;
  final int size;

  @override
  int compareTo(_FolderScore other) {
    if (cityHits != other.cityHits) return cityHits - other.cityHits;
    if (countryHits != other.countryHits) {
      return countryHits - other.countryHits;
    }
    return size - other.size;
  }
}
