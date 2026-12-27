import 'package:flutter/material.dart';

import '../data/board_store.dart';
import '../models/board.dart';
import '../models/place.dart';
import '../theme/app_theme.dart';
import '../utils/plural.dart';
import 'new_board_dialog.dart';

/// Label for the detail sheet's "Add to folder" button, driven by which
/// folders (boards) the place is already saved to.
String addToBoardLabel(List<Board> containing) {
  if (containing.isEmpty) return 'Add to folder';
  if (containing.length == 1) return 'In ${containing.first.name}';
  return 'In ${containing.length} folders';
}

/// Shows a "Moved to …" SnackBar whose UNDO puts both boards back as they
/// were (see [BoardStore.undoMove]). Callers grab [messenger] before
/// awaiting anything, from a context whose messenger is visible once the
/// picker has closed (the Boards tab's Scaffold, or the place sheet's own).
void showMovedSnackBar(ScaffoldMessengerState messenger, BoardMove move) {
  final target = BoardStore.instance.byIdOrNull(move.to.id) ?? move.to;
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text('Moved to ${target.name}'),
      action: SnackBarAction(
        label: 'UNDO',
        onPressed: () => BoardStore.instance.undoMove(move),
      ),
    ),
  );
}

/// Removes [placeId] from personal board [boardId] and shows "Removed from
/// (board name)" with an UNDO that writes the board back as it was — the
/// place returns to its old section and position in one update (re-adding
/// would append it).
///
/// [messenger] is grabbed by the caller before anything is awaited; nothing
/// is shown if it has gone away meanwhile. [run] wraps the store call (e.g.
/// to collapse the row out first). Resolves true if the place was removed.
Future<bool> removeFromBoardWithUndo(
  ScaffoldMessengerState messenger, {
  required String boardId,
  required String placeId,
  Future<List<String>> Function(Future<List<String>> Function() remove)? run,
  SnackBarBehavior? behavior,
}) async {
  // Snapshot first: UNDO writes it back in one update.
  final before = BoardStore.instance.byIdOrNull(boardId);
  Future<List<String>> remove() => BoardStore.instance.removePlaceFromBoard(
    boardId: boardId,
    placeId: placeId,
  );
  final removedFrom = run == null ? await remove() : await run(remove);
  if (removedFrom.isEmpty || before == null) return false;
  if (!messenger.mounted) return true;
  // Removing several in quick succession shouldn't queue up a string of 4s
  // SnackBars — replace whatever's showing.
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text('Removed from ${before.name}'),
      behavior: behavior,
      action: SnackBarAction(
        label: 'UNDO',
        onPressed: () => BoardStore.instance.restoreBoards([before]),
      ),
    ),
  );
  return true;
}

/// "Add to folder" picker: a Google-Maps-"Save to list"-style sheet listing
/// every stored folder (board) with a checkbox toggled by
/// [BoardStore.containsPlace], plus "New folder…" at the bottom (the same
/// [NewBoardDialog] as the Folders tab, name + emoji). Tapping a row toggles membership
/// immediately and the sheet stays open so several boards can be picked.
///
/// With [moveFromBoardId] set (see [pickMoveTarget]) it is a single-choice
/// "Move to folder" picker instead: the source board is shown disabled as
/// "Current", tapping another board (or creating one) closes the sheet and
/// returns it — the caller performs the move, so it can animate the row out
/// first and show the SnackBar where it is visible.
class BoardPickerSheet extends StatelessWidget {
  const BoardPickerSheet({
    super.key,
    required this.place,
    this.moveFromBoardId,
  });

  final Place place;

  /// Board the place is being moved off; null for the add/remove picker.
  final String? moveFromBoardId;

  static Future<void> show(BuildContext context, Place place) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BoardPickerSheet(place: place),
    );
  }

  /// Opens the picker in move mode; resolves to the chosen target board, or
  /// null if dismissed. Personal boards only — shared boards keep the
  /// add/remove flow.
  static Future<Board?> pickMoveTarget(
    BuildContext context,
    Place place, {
    required String fromBoardId,
  }) {
    return showModalBottomSheet<Board>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          BoardPickerSheet(place: place, moveFromBoardId: fromBoardId),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, controller) {
        // Own messenger + transparent Scaffold, same shape as
        // PlaceDetailSheet: this picker is itself the topmost modal route
        // (over the detail sheet, which stays open underneath), so a
        // SnackBar raised on the detail sheet's messenger would render
        // beneath this sheet's modal barrier and never be seen. Giving the
        // picker its own messenger/Scaffold puts "Added to <board>" /
        // "Removed from <board>" on top of the picker's own content instead.
        return ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            resizeToAvoidBottomInset: false,
            body: _PickerBody(
              place: place,
              controller: controller,
              moveFromBoardId: moveFromBoardId,
            ),
          ),
        );
      },
    );
  }
}

class _PickerBody extends StatefulWidget {
  const _PickerBody({
    required this.place,
    required this.controller,
    required this.moveFromBoardId,
  });

  final Place place;
  final ScrollController controller;
  final String? moveFromBoardId;

  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  bool get _moving => widget.moveFromBoardId != null;

  void _notify(String message, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    // Toggling several boards in quick succession shouldn't queue up a
    // string of 4s SnackBars — replace whatever's showing.
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        action: action,
      ),
    );
  }

  Future<void> _toggle(Board board, bool alreadyIn) async {
    if (alreadyIn) {
      await removeFromBoardWithUndo(
        ScaffoldMessenger.of(context),
        boardId: board.id,
        placeId: widget.place.id,
        behavior: SnackBarBehavior.floating,
      );
    } else {
      await BoardStore.instance.addPlaceToBoard(
        boardId: board.id,
        placeId: widget.place.id,
      );
      if (!mounted) return;
      _notify('Added to ${board.name}');
    }
  }

  /// "New folder…": the shared [NewBoardDialog] (name + emoji). In add mode
  /// the board is created with the place already in it — one upsert, rather
  /// than createBoard + addPlaceToBoard, which reads back `boards` in
  /// between and can race the repository's asynchronous echo (see
  /// board_store.dart). In move mode it is created empty and handed back —
  /// the caller's move puts the place in it and takes it off the source
  /// together.
  Future<void> _createNew() async {
    final board = await NewBoardDialog.show(
      context,
      sections: _moving
          ? const []
          : [
              BoardSection(
                title: widget.place.category.labelEn,
                placeIds: [widget.place.id],
              ),
            ],
    );
    if (board == null || !mounted) return;
    if (_moving) {
      Navigator.pop(context, board);
    } else {
      _notify('Added to ${board.name}');
    }
  }

  /// Move-mode row: the source board is disabled and tagged "Current";
  /// any other board closes the sheet with it as the target.
  Widget _moveTile(BuildContext context, Board board) {
    final isCurrent = board.id == widget.moveFromBoardId;
    final alreadyThere =
        !isCurrent &&
        BoardStore.instance.containsPlace(board.id, widget.place.id);
    final count = plural(board.itemCount, 'place');
    return ListTile(
      enabled: !isCurrent,
      leading: _EmojiBadge(board.emoji),
      title: Text(board.name),
      subtitle: Text(alreadyThere ? '$count · already here' : count),
      trailing: isCurrent
          ? Text('Current', style: Theme.of(context).textTheme.labelLarge)
          : const Icon(Icons.drive_file_move_outline),
      onTap: isCurrent ? null : () => Navigator.pop(context, board),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.lg),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ListView(
          controller: widget.controller,
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.lg,
                AppSpace.lg,
                AppSpace.xs,
              ),
              child: Text(
                _moving ? 'Move to folder' : 'Add to folder',
                style: theme.textTheme.titleLarge,
              ),
            ),
            ValueListenableBuilder<List<Board>>(
              valueListenable: BoardStore.instance.boards,
              builder: (context, boards, _) {
                final storedBoards = boards.where((b) => b.id != inboxBoardId);
                return Column(
                  children: [
                    for (final board in storedBoards)
                      if (_moving)
                        _moveTile(context, board)
                      else
                        CheckboxListTile(
                          value: BoardStore.instance.containsPlace(
                            board.id,
                            widget.place.id,
                          ),
                          // onChanged carries the *new* value the tap wants;
                          // false means it was checked (in the board) and is
                          // being unchecked, i.e. a removal.
                          onChanged: (newValue) =>
                              _toggle(board, newValue == false),
                          controlAffinity: ListTileControlAffinity.trailing,
                          // The tile's own title already carries the folder
                          // name for screen readers — just hide the raw emoji
                          // glyph rather than re-labelling it (WCAG 1.4.1).
                          secondary: _EmojiBadge(board.emoji),
                          title: Text(board.name),
                          subtitle: Text(plural(board.itemCount, 'place')),
                        ),
                  ],
                );
              },
            ),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.primary,
                child: const Icon(Icons.create_new_folder_outlined),
              ),
              title: const Text('New folder…'),
              onTap: _createNew,
            ),
            const SizedBox(height: AppSpace.sm),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                0,
                AppSpace.lg,
                AppSpace.lg,
              ),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: () => Navigator.pop(context),
                  child: Text(_moving ? 'Cancel' : 'Done'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A folder's emoji on a soft tile. The row's title already names the
/// folder for screen readers, so the raw glyph is hidden (WCAG 1.4.1).
class _EmojiBadge extends StatelessWidget {
  const _EmojiBadge(this.emoji);

  final String emoji;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: AppRadius.smAll,
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 20, height: 1)),
      ),
    );
  }
}
