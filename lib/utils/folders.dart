import 'package:flutter/foundation.dart';

import '../models/board.dart';
import '../models/inbox.dart';
import '../models/place.dart';

/// Every place id on [board], in section order, each once (a place may sit
/// in several sections).
List<String> folderPlaceIds(Board board) {
  final seen = <String>{};
  return [
    for (final section in board.sections)
      for (final id in section.placeIds)
        if (seen.add(id)) id,
  ];
}

/// [board]'s places resolved against [placesById], in section order, each
/// once. Ids that no longer resolve (e.g. a deleted place) are skipped.
List<Place> folderPlaces(Board board, Map<String, Place> placesById) => [
  for (final id in folderPlaceIds(board)) ?placesById[id],
];

/// The places shown on [board]'s 2×2 folder-tile cover: its first [max]
/// resolvable places in section order. Fewer (or none) for a small folder —
/// the tile fills the remaining cells with its own tint.
List<Place> folderCover(
  Board board,
  Map<String, Place> placesById, {
  int max = 4,
}) => folderPlaces(board, placesById).take(max).toList(growable: false);

/// The folder tag a place card shows for [placeId], judged by the user's
/// personal [boards]: the folder's name when it sits in exactly one, "N
/// folders" when in several, and [kInboxName] (with `isInbox`) when in none.
({String label, bool isInbox}) folderTagFor(
  String placeId,
  List<Board> boards,
) {
  final containing = [
    for (final board in boards)
      if (!isInbox(board) &&
          board.sections.any((s) => s.placeIds.contains(placeId)))
        board,
  ];
  return switch (containing.length) {
    0 => (label: kInboxName, isInbox: true),
    1 => (label: containing.single.name, isInbox: false),
    final n => (label: '$n folders', isInbox: false),
  };
}

/// Multi-select state for a list of places (Inbox, folder page). Selection
/// mode is [active] even with nothing ticked when entered via "Select";
/// un-ticking the last place of a long-press selection leaves it.
class PlaceSelection extends ChangeNotifier {
  final Set<String> _ids = {};
  bool _active = false;

  /// Whether rows show check circles and the bottom action bar.
  bool get active => _active;

  /// The ticked place ids, in tick order.
  Set<String> get ids => Set.unmodifiable(_ids);

  int get count => _ids.length;

  bool contains(String id) => _ids.contains(id);

  /// Enters selection mode, ticking [id] if given (a long-press).
  void start([String? id]) {
    _active = true;
    if (id != null) _ids.add(id);
    notifyListeners();
  }

  /// Ticks or un-ticks [id]; un-ticking the last one leaves selection mode.
  void toggle(String id) {
    if (!_ids.remove(id)) _ids.add(id);
    if (_ids.isEmpty) _active = false;
    notifyListeners();
  }

  /// Ticks every id in [all] (stays in selection mode).
  void selectAll(Iterable<String> all) {
    _active = true;
    _ids.addAll(all);
    notifyListeners();
  }

  /// Leaves selection mode and clears the ticks.
  void clear() {
    if (!_active && _ids.isEmpty) return;
    _active = false;
    _ids.clear();
    notifyListeners();
  }

  /// Drops ticks on ids no longer listed (filed, removed or deleted
  /// elsewhere). Doesn't notify — called while building.
  void retainOnly(Set<String> visible) {
    _ids.removeWhere((id) => !visible.contains(id));
  }
}
