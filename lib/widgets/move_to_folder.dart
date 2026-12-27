import 'package:flutter/material.dart';

import '../data/board_store.dart';
import '../data/place_store.dart';
import '../models/board.dart';
import '../models/inbox.dart';
import '../theme/app_theme.dart';
import '../utils/plural.dart';
import 'new_board_dialog.dart';

/// The one "Move to…" flow, shared by Inbox, folder rows, the map card and
/// the detail sheet: pick a folder (or create one), file [placeIds] into it
/// and show "Moved … to (folder)" with UNDO.
///
/// With [fromBoardId] null the places are filed (added) — from Inbox that is
/// a move, since Inbox is simply "in no folder". With [fromBoardId] set they
/// leave that folder too. [suggested] is listed first with a "Suggested" tag
/// (see [suggestFolder]). Resolves to the target folder, or null if
/// dismissed or nothing changed.
Future<Board?> moveToFolder(
  BuildContext context,
  List<String> placeIds, {
  String? fromBoardId,
  Board? suggested,
}) async {
  if (placeIds.isEmpty) return null;
  final messenger = ScaffoldMessenger.of(context);
  final target = await showModalBottomSheet<Board>(
    context: context,
    isScrollControlled: true,
    builder: (_) => MoveToFolderSheet(
      count: placeIds.length,
      excludeBoardId: fromBoardId,
      suggested: suggested,
    ),
  );
  if (target == null) return null;
  return fileIntoFolder(
    messenger,
    placeIds,
    target: target,
    fromBoardId: fromBoardId,
  );
}

/// Performs the move chosen in [moveToFolder] (also used directly by the
/// Inbox's one-tap suggestion chip) and shows the UNDO SnackBar on
/// [messenger]. Resolves to [target], or null if nothing changed.
Future<Board?> fileIntoFolder(
  ScaffoldMessengerState messenger,
  List<String> placeIds, {
  required Board target,
  String? fromBoardId,
}) async {
  final store = BoardStore.instance;
  final source = fromBoardId == null ? null : store.byIdOrNull(fromBoardId);
  final targetBefore = store.byIdOrNull(target.id);
  if (targetBefore == null) return null;

  if (source == null) {
    final snapshots = await store.addPlacesToBoard(target.id, placeIds);
    if (snapshots.isEmpty) return null;
  } else {
    var moved = false;
    for (final id in placeIds) {
      final move = await store.movePlace(
        placeId: id,
        fromBoardId: source.id,
        toBoardId: target.id,
      );
      moved = moved || move != null;
    }
    if (!moved) return null;
  }

  if (messenger.mounted) {
    final what = placeIds.length == 1
        ? (PlaceStore.instance.byIdOrNull(placeIds.first)?.name ?? '1 place')
        : '${placeIds.length} places';
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Moved $what to ${target.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => store.restoreBoards([targetBefore, ?source]),
        ),
      ),
    );
  }
  return target;
}

/// Bottom sheet listing the user's folders, "New folder…" first. Pops with
/// the chosen (or newly created) [Board].
class MoveToFolderSheet extends StatelessWidget {
  const MoveToFolderSheet({
    super.key,
    required this.count,
    this.excludeBoardId,
    this.suggested,
  });

  /// How many places are being moved — drives the title.
  final int count;

  /// The folder the places are leaving; shown disabled as "Current".
  final String? excludeBoardId;

  final Board? suggested;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, controller) => ValueListenableBuilder<List<Board>>(
        valueListenable: BoardStore.instance.boards,
        builder: (context, boards, _) {
          final folders = [
            if (suggested != null)
              ...boards.where((b) => b.id == suggested!.id),
            ...boards.where((b) => !isInbox(b) && b.id != suggested?.id),
          ];
          return ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              0,
              AppSpace.lg,
              AppSpace.xl,
            ),
            children: [
              Text(
                count == 1 ? 'Move to…' : 'Move $count places to…',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                'Pick a folder. You can undo.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  foregroundColor: theme.colorScheme.primary,
                  child: const Icon(Icons.create_new_folder_outlined),
                ),
                title: const Text('New folder…'),
                subtitle: const Text('Create it and move here'),
                onTap: () async {
                  final created = await NewBoardDialog.show(context);
                  if (created != null && context.mounted) {
                    Navigator.of(context).pop(created);
                  }
                },
              ),
              for (final board in folders)
                ListTile(
                  enabled: board.id != excludeBoardId,
                  leading: CircleAvatar(
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    child: Semantics(
                      excludeSemantics: true,
                      child: Text(
                        board.emoji,
                        style: const TextStyle(fontSize: 20),
                      ),
                    ),
                  ),
                  title: Text(board.name),
                  subtitle: Text(
                    board.id == excludeBoardId
                        ? 'Current'
                        : plural(
                            {
                              for (final s in board.sections) ...s.placeIds,
                            }.length,
                            'place',
                          ),
                  ),
                  trailing: board.id == suggested?.id
                      ? Chip(
                          label: const Text('Suggested'),
                          labelStyle: theme.textTheme.labelSmall?.copyWith(
                            color: AppColors.of(context).inbox,
                          ),
                          backgroundColor: AppColors.of(context).inboxContainer,
                          side: BorderSide.none,
                          visualDensity: VisualDensity.compact,
                        )
                      : null,
                  onTap: () => Navigator.of(context).pop(board),
                ),
            ],
          );
        },
      ),
    );
  }
}
