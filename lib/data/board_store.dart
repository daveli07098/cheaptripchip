import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/board.dart';
import '../models/trip_plan.dart';
import '../services/auth_service.dart';
import 'firestore_repositories.dart';
import 'guest_storage.dart';
import 'local_repositories.dart';
import 'mock_data.dart';
import 'place_store.dart';
import 'repositories.dart';

/// Runtime store for boards, seeded from [MockData] until [bind] is called
/// with a real [AppUser] (or `null` for guest mode). Mirrors the same
/// Local/Firestore split as [PlaceStore] — see lib/data/repositories.dart.
class BoardStore {
  BoardStore._();
  static final BoardStore instance = BoardStore._();

  final ValueNotifier<List<Board>> boards = ValueNotifier<List<Board>>(
    List<Board>.from(MockData.boards),
  );

  BoardRepository _repository = LocalBoardRepository();
  StreamSubscription<List<Board>>? _subscription;

  /// Persisted guest repository, reused across binds (see PlaceStore).
  LocalBoardRepository? _guestRepository;

  static final Random _idRandom = Random();

  /// Index each board held at the moment it was removed by [deleteBoard],
  /// keyed by board id — consulted by [restoreBoard] to re-insert at (as
  /// close as optimistically possible to) its old position.
  final Map<String, int> _lastKnownIndex = {};

  /// Picks [LocalBoardRepository] when [user] is null (guest mode) or
  /// [FirestoreBoardRepository] under `users/{uid}/boards` when signed in,
  /// cancelling any previous subscription first.
  Future<void> bind(AppUser? user) async {
    final repository = user == null
        ? _guestRepository ??= LocalBoardRepository(
            storage: GuestSnapshotStore.forCollection('boards'),
          )
        : FirestoreBoardRepository(user.uid);
    bindRepository(repository);
  }

  /// Test seam: bind directly to a given [repository], bypassing [AppUser]
  /// resolution. Cancels any previous subscription and immediately starts
  /// mirroring [repository]'s stream into [boards].
  @visibleForTesting
  void bindRepository(BoardRepository repository) {
    _subscription?.cancel();
    _repository = repository;
    _subscription = repository.watch().listen((value) {
      boards.value = value;
    });
  }

  Board? byIdOrNull(String id) {
    for (final board in boards.value) {
      if (board.id == id) return board;
    }
    return null;
  }

  /// Creates a new board (empty unless [sections] is given) and adds it to
  /// [boards] (optimistic), writing through the repository. Passing
  /// [sections] writes a pre-filled board in one upsert — prefer it over a
  /// loop of [addPlaceToBoard] calls, which read back [boards] and can race
  /// the repository's asynchronous echo.
  Future<Board> createBoard(
    String name, {
    String emoji = '📌',
    List<BoardSection> sections = const [],
  }) async {
    final id =
        'board-${DateTime.now().millisecondsSinceEpoch}-'
        '${_idRandom.nextInt(10000).toString().padLeft(4, '0')}';
    final board = Board(id: id, name: name, emoji: emoji, sections: sections);
    boards.value = [board, ...boards.value];
    await _repository.upsert(board);
    return board;
  }

  /// Adds [placeId] to the section titled [sectionTitle] on board [boardId]
  /// (created if missing; when [sectionTitle] is null, defaults to the
  /// place's `category.labelEn` via [PlaceStore.byIdOrNull], falling back to
  /// 'Saved' if the place isn't known). No-op if [placeId] is already in that
  /// section. Optimistic, like [createBoard].
  Future<void> addPlaceToBoard({
    required String boardId,
    required String placeId,
    String? sectionTitle,
  }) async {
    final board = byIdOrNull(boardId);
    if (board == null) return;
    final resolvedTitle =
        sectionTitle ??
        PlaceStore.instance.byIdOrNull(placeId)?.category.labelEn ??
        'Saved';

    final sectionIndex = board.sections.indexWhere(
      (section) => section.title == resolvedTitle,
    );

    List<BoardSection> updatedSections;
    if (sectionIndex == -1) {
      updatedSections = [
        ...board.sections,
        BoardSection(title: resolvedTitle, placeIds: [placeId]),
      ];
    } else {
      final section = board.sections[sectionIndex];
      if (section.placeIds.contains(placeId)) {
        return; // Already saved to this section — no-op.
      }
      updatedSections = [
        for (var i = 0; i < board.sections.length; i++)
          if (i == sectionIndex)
            section.copyWith(placeIds: [...section.placeIds, placeId])
          else
            board.sections[i],
      ];
    }

    final updated = board.copyWith(sections: updatedSections);
    boards.value = [
      for (final b in boards.value)
        if (b.id == boardId) updated else b,
    ];
    await _repository.upsert(updated);
  }

  /// Renames board [id] to [name] (trimmed). No-op if the board doesn't
  /// exist or [name] is blank after trimming. Optimistic, like [createBoard].
  Future<void> renameBoard(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final board = byIdOrNull(id);
    if (board == null) return;
    final updated = board.copyWith(name: trimmed);
    boards.value = [
      for (final b in boards.value)
        if (b.id == id) updated else b,
    ];
    await _repository.upsert(updated);
  }

  /// Saves [plan] as board [id]'s trip plan (null clears it). No-op if the
  /// board doesn't exist. Optimistic, like [createBoard].
  Future<void> saveTripPlan(String id, TripPlan? plan) async {
    final board = byIdOrNull(id);
    if (board == null) return;
    final updated = board.copyWith(tripPlan: plan, clearTripPlan: plan == null);
    boards.value = [
      for (final b in boards.value)
        if (b.id == id) updated else b,
    ];
    await _repository.upsert(updated);
  }

  /// Removes board [id] and returns the removed [Board] (for undo via
  /// [restoreBoard]), or null if it didn't exist. Optimistic: [boards]
  /// updates synchronously before the repository delete completes.
  Future<Board?> deleteBoard(String id) async {
    final index = boards.value.indexWhere((b) => b.id == id);
    if (index == -1) return null;
    final removed = boards.value[index];
    _lastKnownIndex[id] = index;
    boards.value = [
      for (final b in boards.value)
        if (b.id != id) b,
    ];
    await _repository.delete(id);
    return removed;
  }

  /// Re-inserts [board], previously removed by [deleteBoard], at the index
  /// it held at deletion time (clamped to the current list length; 0 if
  /// [board] wasn't deleted via this store instance). This position is only
  /// honoured optimistically — once the repository's [watch] stream echoes
  /// back (Local: unknown ids land at index 0 on the next upsert; Firestore:
  /// snapshot order, not insertion order), [boards] reflects whatever order
  /// the backing store produces, not this one.
  Future<void> restoreBoard(Board board) async {
    final index = (_lastKnownIndex.remove(board.id) ?? 0).clamp(
      0,
      boards.value.length,
    );
    boards.value = [
      ...boards.value.sublist(0, index),
      board,
      ...boards.value.sublist(index),
    ];
    await _repository.upsert(board);
  }

  /// Removes [placeId] from every section of board [boardId] that contains
  /// it (a place can appear in more than one section of the same board).
  /// A section that becomes empty is dropped entirely — an empty section
  /// would otherwise render as a bare, item-less header in the UI. Returns
  /// the titles of the sections [placeId] was removed from (in board order,
  /// before pruning), which is enough to undo via a loop of
  /// [addPlaceToBoard] calls with `sectionTitle:` set to each returned
  /// title — note the section is recreated at the end of the board, so
  /// original position isn't restored, only membership.
  Future<List<String>> removePlaceFromBoard({
    required String boardId,
    required String placeId,
  }) async {
    final board = byIdOrNull(boardId);
    if (board == null) return const [];

    final removedFrom = <String>[];
    final updatedSections = <BoardSection>[];
    for (final section in board.sections) {
      if (!section.placeIds.contains(placeId)) {
        updatedSections.add(section);
        continue;
      }
      removedFrom.add(section.title);
      final remaining = section.placeIds.where((id) => id != placeId).toList();
      if (remaining.isNotEmpty) {
        updatedSections.add(section.copyWith(placeIds: remaining));
      }
    }
    if (removedFrom.isEmpty) return const [];

    final updated = board.copyWith(sections: updatedSections);
    boards.value = [
      for (final b in boards.value)
        if (b.id == boardId) updated else b,
    ];
    await _repository.upsert(updated);
    return removedFrom;
  }

  /// Applies [add]/[remove] place ids to board [boardId] in a single
  /// repository write — used by AddPlacesSheet, where a loop of
  /// [addPlaceToBoard]/[removePlaceFromBoard] calls (each of which reads
  /// back [boards] and upserts) would issue one write per toggled place
  /// instead of one for the whole batch. [remove] ids are dropped from every
  /// section (pruning any section left empty, same rule as
  /// [removePlaceFromBoard]); [add] ids are then folded in, each landing in
  /// the section titled by the place's `category.labelEn` (falling back to
  /// 'Saved' if unknown) — same resolution as [addPlaceToBoard]. A place id
  /// in both sets is treated as a removal (it ends up out of the board).
  /// No-op if the board doesn't exist or both sets are empty.
  Future<void> updateBoardPlaces({
    required String boardId,
    required Set<String> add,
    required Set<String> remove,
  }) async {
    final board = byIdOrNull(boardId);
    if (board == null) return;
    if (add.isEmpty && remove.isEmpty) return;

    final sections = sectionsWithChanges(
      board.sections,
      add: add,
      remove: remove,
      sectionTitleFor: (placeId) =>
          PlaceStore.instance.byIdOrNull(placeId)?.category.labelEn ?? 'Saved',
    );

    final updated = board.copyWith(sections: sections);
    boards.value = [
      for (final b in boards.value)
        if (b.id == boardId) updated else b,
    ];
    await _repository.upsert(updated);
  }

  /// Files every place in [placeIds] onto board [boardId] in one optimistic
  /// update and one repository write — each into the section titled by its
  /// `category.labelEn` (falling back to 'Saved' if unknown), same as
  /// [updateBoardPlaces]. Places already on the board are skipped.
  ///
  /// Returns the pre-change snapshots for [restoreBoards] (undo): `[board]`
  /// when something was added, empty when nothing changed (unknown board,
  /// no ids, or all already on it).
  Future<List<Board>> addPlacesToBoard(
    String boardId,
    List<String> placeIds,
  ) async {
    final board = byIdOrNull(boardId);
    if (board == null || placeIds.isEmpty) return const [];

    final sections = sectionsWithChanges(
      board.sections,
      add: placeIds,
      sectionTitleFor: (placeId) =>
          PlaceStore.instance.byIdOrNull(placeId)?.category.labelEn ?? 'Saved',
    );
    final before = {for (final s in board.sections) ...s.placeIds};
    final after = {for (final s in sections) ...s.placeIds};
    if (after.length == before.length) return const [];

    await _replaceAll([board.copyWith(sections: sections)]);
    return [board];
  }

  /// Moves [placeId] off board [fromBoardId] (every section it sits in,
  /// pruning emptied sections — same rule as [removePlaceFromBoard]) and
  /// onto board [toBoardId], in the section titled by the place's
  /// `category.labelEn` (falling back to the first source section's title
  /// if the place isn't known) — same default as "Add to board". If the
  /// target already holds the place it is only taken off the source.
  ///
  /// Both boards change in one optimistic [boards] update and one
  /// [BoardRepository.upsertAll] (an atomic batch on Firestore), so no
  /// listener ever sees the place on both boards or on neither. Returns a
  /// [BoardMove] for [undoMove], or null (nothing changed) when the boards
  /// are the same, either is missing, or the source doesn't hold the place.
  Future<BoardMove?> movePlace({
    required String placeId,
    required String fromBoardId,
    required String toBoardId,
  }) async {
    if (fromBoardId == toBoardId) return null;
    final from = byIdOrNull(fromBoardId);
    final to = byIdOrNull(toBoardId);
    if (from == null || to == null) return null;
    final sourceTitles = [
      for (final section in from.sections)
        if (section.placeIds.contains(placeId)) section.title,
    ];
    if (sourceTitles.isEmpty) return null;

    final title =
        PlaceStore.instance.byIdOrNull(placeId)?.category.labelEn ??
        sourceTitles.first;
    final movedFrom = from.copyWith(
      sections: sectionsWithChanges(
        from.sections,
        remove: {placeId},
        sectionTitleFor: (_) => title,
      ),
    );
    final movedTo = to.copyWith(
      sections: sectionsWithChanges(
        to.sections,
        add: [placeId],
        sectionTitleFor: (_) => title,
      ),
    );
    await _replaceAll([movedFrom, movedTo]);
    return BoardMove(placeId: placeId, from: from, to: to);
  }

  /// Reverts [move] by putting both boards back exactly as they were
  /// before it (so the place returns to its old section and position) — one
  /// update, one write. Like [restoreBoard], this snapshot restore
  /// overwrites any other edit made to either board since the move; boards
  /// deleted since then are left deleted.
  Future<void> undoMove(BoardMove move) => restoreBoards([move.from, move.to]);

  /// Writes back [snapshots] (earlier versions of boards that still exist)
  /// in one optimistic update and one repository write — the exact-position
  /// undo for a move or a place removal. Snapshots of boards no longer in
  /// [boards] are skipped.
  Future<void> restoreBoards(List<Board> snapshots) {
    final live = [
      for (final board in snapshots)
        if (byIdOrNull(board.id) != null) board,
    ];
    return _replaceAll(live);
  }

  /// Where [placeId] sits on the personal boards right now — one
  /// [BoardMembership] per section holding it, in board then section
  /// order. Enough for [restoreMemberships] to put it back in place.
  List<BoardMembership> membershipsOf(String placeId) {
    return [
      for (final board in boards.value)
        for (var s = 0; s < board.sections.length; s++)
          if (board.sections[s].placeIds.indexOf(placeId) case final index
              when index != -1)
            BoardMembership(
              boardId: board.id,
              sectionIndex: s,
              sectionTitle: board.sections[s].title,
              index: index,
            ),
    ];
  }

  /// Takes [placeId] off every personal board (pruning emptied sections,
  /// same rule as [removePlaceFromBoard]) in one optimistic [boards] update
  /// and one [BoardRepository.upsertAll] — a deleted find must not leave a
  /// dangling id behind. The optimistic update lands synchronously, before
  /// this returns its future. If the write fails, [boards] goes back to what
  /// it held before and the error is rethrown (as PlaceStore._update does).
  Future<void> removeFromAllBoards(String placeId) async {
    final changed = [
      for (final board in boards.value)
        if (board.sections.any((s) => s.placeIds.contains(placeId)))
          board.copyWith(
            sections: sectionsWithChanges(
              board.sections,
              remove: {placeId},
              sectionTitleFor: (_) => '',
            ),
          ),
    ];
    if (changed.isEmpty) return;
    final previous = boards.value;
    try {
      await _replaceAll(changed);
    } catch (_) {
      boards.value = previous;
      rethrow;
    }
  }

  /// Undo for [removeFromAllBoards]: puts [placeId] back into each board of
  /// [memberships] at its old section and position (a pruned section is
  /// recreated at its old index). Inserts into the boards as they are now,
  /// so other edits made meanwhile survive; indexes are clamped, boards
  /// deleted since are skipped and sections already holding the place are
  /// left alone. One optimistic update, one write.
  Future<void> restoreMemberships(
    String placeId,
    List<BoardMembership> memberships,
  ) {
    final byBoard = <String, List<BoardMembership>>{};
    for (final membership in memberships) {
      byBoard.putIfAbsent(membership.boardId, () => []).add(membership);
    }
    final changed = <Board>[];
    for (final MapEntry(key: boardId, value: entries) in byBoard.entries) {
      final board = byIdOrNull(boardId);
      if (board == null) continue;
      final sections = [...board.sections];
      var touched = false;
      // Section order ascending, so recreated sections land at their old
      // indexes relative to each other.
      entries.sort((a, b) => a.sectionIndex.compareTo(b.sectionIndex));
      for (final entry in entries) {
        final at = sections.indexWhere((s) => s.title == entry.sectionTitle);
        if (at == -1) {
          sections.insert(
            entry.sectionIndex.clamp(0, sections.length),
            BoardSection(title: entry.sectionTitle, placeIds: [placeId]),
          );
          touched = true;
          continue;
        }
        final ids = sections[at].placeIds;
        if (ids.contains(placeId)) continue;
        sections[at] = sections[at].copyWith(
          placeIds: [...ids]..insert(entry.index.clamp(0, ids.length), placeId),
        );
        touched = true;
      }
      if (touched) changed.add(board.copyWith(sections: sections));
    }
    return _replaceAll(changed);
  }

  /// Replaces every board in [updated] (by id) in a single [boards] emit,
  /// then persists them together.
  Future<void> _replaceAll(List<Board> updated) async {
    if (updated.isEmpty) return;
    final byId = {for (final board in updated) board.id: board};
    boards.value = [for (final b in boards.value) byId[b.id] ?? b];
    await _repository.upsertAll(updated);
  }

  /// True if board [boardId] has any section containing [placeId].
  bool containsPlace(String boardId, String placeId) {
    final board = byIdOrNull(boardId);
    if (board == null) return false;
    return board.sections.any((section) => section.placeIds.contains(placeId));
  }

  /// All boards with at least one section containing [placeId] — for a ✓
  /// "which boards is this saved to" picker.
  List<Board> boardsContaining(String placeId) {
    return boards.value
        .where((board) => containsPlace(board.id, placeId))
        .toList();
  }
}

/// One section a place sat in before [BoardStore.removeFromAllBoards] —
/// see [BoardStore.membershipsOf].
class BoardMembership {
  const BoardMembership({
    required this.boardId,
    required this.sectionIndex,
    required this.sectionTitle,
    required this.index,
  });

  final String boardId;

  /// The section's position on the board (to recreate a pruned section).
  final int sectionIndex;
  final String sectionTitle;

  /// The place's position within the section.
  final int index;
}

/// Result of [BoardStore.movePlace]:the moved place and both boards as
/// they were just before the move, for [BoardStore.undoMove].
class BoardMove {
  const BoardMove({
    required this.placeId,
    required this.from,
    required this.to,
  });

  final String placeId;

  /// Source board, pre-move.
  final Board from;

  /// Target board, pre-move.
  final Board to;
}
