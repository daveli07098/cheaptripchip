import 'package:flutter/material.dart';

import '../data/board_store.dart';
import '../models/board.dart';
import '../models/inbox.dart';
import '../services/import_service.dart';
import '../theme/tokens.dart';
import 'accessible_emoji.dart';
import 'new_board_dialog.dart';

/// Emoji and display name of [destination] — Inbox for [ImportToInbox] (or a
/// folder that no longer exists), the folder's own for [ImportToFolder], the
/// name-to-be for [ImportToNewFolder].
({String emoji, String name}) describeDestination(
  ImportDestination destination,
) {
  switch (destination) {
    case ImportToInbox():
      break;
    case ImportToFolder(:final boardId):
      final board = BoardStore.instance.byIdOrNull(boardId);
      if (board != null) return (emoji: board.emoji, name: board.name);
    case ImportToNewFolder(:final name, :final emoji):
      return (emoji: emoji ?? '🗺️', name: name);
  }
  return (emoji: kInboxEmoji, name: kInboxName);
}

/// The "Save to: 📥 Inbox · Change" row shared by the add sheet and the
/// import previews.
class SaveToRow extends StatelessWidget {
  const SaveToRow({
    super.key,
    required this.destination,
    required this.onChange,
  });

  final ImportDestination destination;

  /// Opens the picker; null disables the row (while busy).
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (:emoji, :name) = describeDestination(destination);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: AppRadius.mdAll,
      child: InkWell(
        borderRadius: AppRadius.mdAll,
        onTap: onChange,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Save to',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Row(
                        children: [
                          AccessibleEmoji(
                            emoji: emoji,
                            label: name == kInboxName ? 'Inbox' : 'Folder',
                            fontSize: 16,
                          ),
                          const SizedBox(width: AppSpace.sm),
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Text(
                  'Change',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Picker for where new places go: Inbox, each folder, and either
/// "New folder “[newFolderName]”" (imports — keeps the list's sections) or
/// "New folder…" (name + emoji dialog; add sheet). Resolves to the choice,
/// or null if dismissed.
Future<ImportDestination?> pickSaveDestination(
  BuildContext context, {
  required ImportDestination current,
  String? newFolderName,
}) {
  return showModalBottomSheet<ImportDestination>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        _SaveToSheet(current: current, newFolderName: newFolderName),
  );
}

class _SaveToSheet extends StatelessWidget {
  const _SaveToSheet({required this.current, this.newFolderName});

  final ImportDestination current;
  final String? newFolderName;

  bool _isCurrentFolder(Board board) {
    final c = current;
    return c is ImportToFolder && c.boardId == board.id;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final listName = newFolderName?.trim() ?? '';
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ValueListenableBuilder<List<Board>>(
          valueListenable: BoardStore.instance.boards,
          builder: (context, boards, _) {
            final folders = boards.where((b) => !isInbox(b)).toList();
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                0,
                AppSpace.lg,
                AppSpace.lg,
              ),
              children: [
                Text('Save to…', style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpace.sm),
                _tile(
                  emoji: kInboxEmoji,
                  label: 'Inbox',
                  title: kInboxName,
                  subtitle: 'Sort it into a folder later',
                  selected: current is ImportToInbox,
                  onTap: () => Navigator.pop(context, ImportDestination.inbox),
                ),
                if (newFolderName != null)
                  _tile(
                    emoji: '🗺️',
                    label: 'New folder',
                    title: 'New folder “$listName”',
                    subtitle: 'Keeps the list’s sections',
                    selected: current is ImportToNewFolder,
                    onTap: () =>
                        Navigator.pop(context, ImportToNewFolder(listName)),
                  )
                else
                  ListTile(
                    minTileHeight: 56,
                    leading: const Icon(Icons.create_new_folder_outlined),
                    title: const Text('New folder…'),
                    onTap: () async {
                      final board = await NewBoardDialog.show(context);
                      if (board == null || !context.mounted) return;
                      Navigator.pop(context, ImportToFolder(board.id));
                    },
                  ),
                for (final board in folders)
                  _tile(
                    emoji: board.emoji,
                    label: 'Folder',
                    title: board.name,
                    selected: _isCurrentFolder(board),
                    onTap: () =>
                        Navigator.pop(context, ImportToFolder(board.id)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tile({
    required String emoji,
    required String label,
    required String title,
    String? subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ListTile(
      minTileHeight: 56,
      leading: AccessibleEmoji(emoji: emoji, label: label, fontSize: 24),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: selected ? const Icon(Icons.check) : null,
      selected: selected,
      onTap: onTap,
    );
  }
}
