import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../data/board_store.dart';
import '../data/place_store.dart';
import '../data/shared_board_store.dart';
import '../models/board.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import '../theme/app_theme.dart';
import '../utils/folders.dart';
import '../widgets/accessible_emoji.dart';
import '../widgets/delete_find.dart';
import '../widgets/move_to_folder.dart';
import '../widgets/place_card.dart';
import '../widgets/selection_bar.dart';
import '../widgets/show_place_on_map.dart';
import 'place_detail_sheet.dart';

/// The places [inboxBoard] holds — in no folder, personal or shared — in
/// store order (newest saved first).
List<Place> inboxPlaces(
  List<Place> places,
  List<Board> boards,
  List<Board> sharedBoards,
) {
  final inbox = inboxBoard(places, [...boards, ...sharedBoards]);
  if (inbox == null) return const [];
  final ids = folderPlaceIds(inbox).toSet();
  return [
    for (final place in places)
      if (ids.contains(place.id)) place,
  ];
}

/// Inbox: every place still waiting to be filed. Each row offers its
/// suggested folder as a one-tap chip ([suggestFolder] → [fileIntoFolder],
/// with UNDO) and "Other folder…"; long-press (or "Select") picks several
/// for one Move to… / Delete.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final _selection = PlaceSelection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shared = SharedBoardStore.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlaceStore.instance.places,
        BoardStore.instance.boards,
        shared.boards,
        _selection,
      ]),
      builder: (context, _) {
        final all = PlaceStore.instance.places.value;
        final folders = BoardStore.instance.boards.value;
        final places = inboxPlaces(all, folders, [
          for (final board in shared.boards.value) board.board,
        ]);
        final visible = {for (final p in places) p.id};
        _selection.retainOnly(visible);
        if (places.isEmpty && _selection.active) {
          // Everything selected got filed: leave selection mode quietly.
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _selection.clear(),
          );
        }
        final selecting = _selection.active;
        final theme = Theme.of(context);

        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _selection.clear();
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                selecting ? '${_selection.count} selected' : kInboxName,
              ),
              actions: [
                if (places.isNotEmpty)
                  TextButton(
                    onPressed: selecting
                        ? () => _selection.selectAll(visible)
                        : _selection.start,
                    child: Text(selecting ? 'Select all' : 'Select'),
                  ),
                const SizedBox(width: AppSpace.sm),
              ],
            ),
            bottomNavigationBar: selecting
                ? SelectionBar(
                    count: _selection.count,
                    onCancel: _selection.clear,
                    onMove: () => _moveSelected(context, places, folders, all),
                    secondaryLabel: 'Delete',
                    onSecondary: () => _deleteSelected(context, places),
                  )
                : null,
            body: places.isEmpty
                ? const _InboxZero()
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: AppSpace.xxl * 2),
                    itemCount: places.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpace.lg,
                            0,
                            AppSpace.lg,
                            AppSpace.sm,
                          ),
                          child: Text(
                            selecting
                                ? 'Tap places to tick them.'
                                : 'Tap a suggestion to file a place, or '
                                      'long-press to pick several.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      return _row(context, places[i - 1], folders, all);
                    },
                  ),
          ),
        );
      },
    );
  }

  Widget _row(
    BuildContext context,
    Place place,
    List<Board> folders,
    List<Place> all,
  ) {
    final selecting = _selection.active;
    final showOnMap = ShowPlaceOnMap.maybeOf(context);
    final card = PlaceCard(
      place: place,
      selectionMode: selecting,
      selected: _selection.contains(place.id),
      onTap: selecting
          ? () => _selection.toggle(place.id)
          : () => PlaceDetailSheet.show(context, place),
      onLongPress: selecting ? null : () => _selection.start(place.id),
      onShowOnMap: selecting || showOnMap == null
          ? null
          : () => showOnMap(place),
      trailing: selecting ? const SizedBox.shrink() : null,
    );
    if (selecting) return KeyedSubtree(key: ValueKey(place.id), child: card);

    final suggested = suggestFolder(place, folders, all);
    void delete() => deleteFindWithUndo(ScaffoldMessenger.of(context), place);
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('inbox/${place.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: scheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline, color: scheme.onError),
            const SizedBox(width: AppSpace.sm),
            Text(
              'Delete',
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: scheme.onError),
            ),
          ],
        ),
      ),
      onDismissed: (_) => delete(),
      // A Dismissible's swipe gesture alone isn't exposed to assistive tech
      // — pair it with an explicit custom action.
      child: Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(label: 'Delete place'): delete,
          CustomSemanticsAction(label: 'Select'): () =>
              _selection.start(place.id),
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            card,
            _SuggestionRow(
              suggested: suggested,
              onFile: suggested == null
                  ? null
                  : () => fileIntoFolder(ScaffoldMessenger.of(context), [
                      place.id,
                    ], target: suggested),
              onOther: () =>
                  moveToFolder(context, [place.id], suggested: suggested),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _moveSelected(
    BuildContext context,
    List<Place> places,
    List<Board> folders,
    List<Place> all,
  ) async {
    final ids = _selection.ids.toList();
    if (ids.isEmpty) return;
    final first = places.where((p) => p.id == ids.first).firstOrNull;
    final moved = await moveToFolder(
      context,
      ids,
      suggested: first == null ? null : suggestFolder(first, folders, all),
    );
    if (moved != null) _selection.clear();
  }

  Future<void> _deleteSelected(BuildContext context, List<Place> places) {
    final ids = _selection.ids;
    final picked = [
      for (final place in places)
        if (ids.contains(place.id)) place,
    ];
    final messenger = ScaffoldMessenger.of(context);
    _selection.clear();
    return deleteFindsWithUndo(messenger, picked);
  }
}

/// Under an Inbox row: "→ 🗼 Tokyo Trip 2026" (one tap files it) and
/// "Other folder…" (the full Move to… picker). Indented to the row's text.
class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.suggested,
    required this.onFile,
    required this.onOther,
  });

  final Board? suggested;
  final VoidCallback? onFile;
  final VoidCallback onOther;

  /// PlaceCard's horizontal padding + thumbnail + gap: lines the chips up
  /// with the row's name.
  static const double _indent = AppSpace.lg + 56 + AppSpace.md;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final board = suggested;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_indent, 0, AppSpace.lg, AppSpace.sm),
      child: Wrap(
        spacing: AppSpace.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (board != null)
            Semantics(
              button: true,
              label: 'File in ${board.name}',
              onTap: onFile,
              excludeSemantics: true,
              child: OutlinedButton(
                onPressed: onFile,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.inbox,
                  side: BorderSide(color: colors.inbox, width: 1.5),
                  shape: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('→ '),
                    AccessibleEmoji(
                      emoji: board.emoji,
                      label: board.name,
                      fontSize: 15,
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Flexible(
                      child: Text(
                        board.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          TextButton(
            onPressed: onOther,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
            ),
            child: Text(board == null ? 'Move to folder…' : 'Other folder…'),
          ),
        ],
      ),
    );
  }
}

class _InboxZero extends StatelessWidget {
  const _InboxZero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AccessibleEmoji(
              emoji: '🎉',
              label: 'Celebration',
              fontSize: 44,
            ),
            const SizedBox(height: AppSpace.sm),
            Text('Inbox zero', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpace.xs),
            Text(
              'Everything is filed. New places you add will wait here.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
