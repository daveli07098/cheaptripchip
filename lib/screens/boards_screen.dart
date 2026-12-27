import 'package:flutter/material.dart';

import '../data/board_store.dart';
import '../data/place_store.dart';
import '../data/shared_board_store.dart';
import '../models/board.dart';
import '../models/shared_board.dart';
import '../theme/app_theme.dart';
import '../utils/plural.dart';
import '../widgets/account_button.dart';
import '../widgets/empty_state_card.dart';
import '../widgets/folder_tile.dart';
import '../widgets/new_board_dialog.dart';
import '../widgets/show_place_on_map.dart';
import 'feed_screen.dart';
import 'folder_screen.dart';
import 'inbox_screen.dart';

export '../models/board.dart' show inboxBoardId;

/// Folders (ANALYSIS.md §5; boards in code): the pinned Inbox card (places
/// in no folder), a grid of the user's folders — personal and shared —
/// ending in "New folder", and "All places". Inbox, each folder and All
/// places open as pages on top of the shell.
///
/// Renders its own large "Folders" title + account avatar only when the
/// enclosing Scaffold has no AppBar (the shell may or may not provide one).
class BoardsScreen extends StatelessWidget {
  const BoardsScreen({
    super.key,
    this.onShowOnMap,
    this.onImportTripLink,
    this.onImportMyMaps,
    this.onAddFind,
  });

  /// "Show on map" on a folder page, with the board's [BoardRef.key]. The
  /// action is hidden when null.
  final ValueChanged<String>? onShowOnMap;

  /// The empty state's "Import a trip" entries — the same imports as the
  /// shell's Import menu. The button is hidden when both are null.
  final VoidCallback? onImportTripLink;
  final VoidCallback? onImportMyMaps;

  /// "Add a place" (the shell's add flow): the empty state's button and All
  /// places' FAB; hidden when null.
  final VoidCallback? onAddFind;

  /// Pushes [page] above the shell. The shell's "Show on map" scope doesn't
  /// reach pushed routes, so it is re-provided — and both it and
  /// [onShowOnMap] first pop back to the shell, or the map would change
  /// underneath this page.
  static Future<void> _push(BuildContext context, Widget page) {
    final navigator = Navigator.of(context);
    final showPlace = ShowPlaceOnMap.maybeOf(context);
    return navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => showPlace == null
            ? page
            : ShowPlaceOnMap(
                onShow: (place) {
                  navigator.popUntil((route) => route.isFirst);
                  showPlace(place);
                },
                child: page,
              ),
      ),
    );
  }

  void _openFolder(BuildContext context, Board board, {bool shared = false}) {
    final navigator = Navigator.of(context);
    final onShowOnMap = this.onShowOnMap;
    _push(
      context,
      FolderScreen(
        boardId: board.id,
        shared: shared,
        onShowOnMap: onShowOnMap == null
            ? null
            : (key) {
                navigator.popUntil((route) => route.isFirst);
                onShowOnMap(key);
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shared = SharedBoardStore.instance;
    final showHeader = Scaffold.maybeOf(context)?.hasAppBar != true;
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlaceStore.instance.places,
        BoardStore.instance.boards,
        shared.boards,
        shared.places,
      ]),
      builder: (context, _) {
        final places = PlaceStore.instance.places.value;
        final storeBoards = BoardStore.instance.boards.value;
        final sharedBoards = shared.boards.value;
        final placesById = {for (final p in places) p.id: p};
        // Shared boards count as "referenced" too — otherwise sharing a
        // folder would drop the owner's places back into Inbox.
        final inboxCount = inboxPlaces(places, storeBoards, [
          for (final board in sharedBoards) board.board,
        ]).length;

        if (places.isEmpty && storeBoards.isEmpty && sharedBoards.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showHeader) const _FoldersHeader(),
              Expanded(
                child: _EmptyBoardsState(
                  onImportTripLink: onImportTripLink,
                  onImportMyMaps: onImportMyMaps,
                  onAddFind: onAddFind,
                ),
              ),
            ],
          );
        }

        final tiles = <Widget>[
          for (final board in sharedBoards)
            FolderTile(
              key: ValueKey('shared/${board.id}'),
              board: board.board,
              placesById: shared.placesOf(board.id),
              sharedBadge: _sharedBadge(board),
              sharedCopies: true,
              onTap: () => _openFolder(context, board.board, shared: true),
            ),
          for (final board in storeBoards)
            FolderTile(
              key: ValueKey('personal/${board.id}'),
              board: board,
              placesById: placesById,
              onTap: () => _openFolder(context, board),
            ),
          NewFolderTile(
            key: const ValueKey('new-folder'),
            onTap: () => NewBoardDialog.showAndContinue(context),
          ),
        ];

        return CustomScrollView(
          slivers: [
            if (showHeader) const SliverToBoxAdapter(child: _FoldersHeader()),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppSpace.lg,
                showHeader ? 0 : AppSpace.sm,
                AppSpace.lg,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: InboxCard(
                  count: inboxCount,
                  onTap: () => _push(context, const InboxScreen()),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: _SectionLabel('Your folders')),
            if (storeBoards.isEmpty && sharedBoards.isEmpty)
              const SliverToBoxAdapter(child: _NoFoldersHint()),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              sliver: SliverGrid.count(
                crossAxisCount: 2,
                mainAxisSpacing: AppSpace.md,
                crossAxisSpacing: AppSpace.md,
                childAspectRatio: 0.9,
                children: tiles,
              ),
            ),
            const SliverToBoxAdapter(child: _SectionLabel('Everything')),
            SliverPadding(
              // Bottom padding keeps the last row clear of a floating
              // button.
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                0,
                AppSpace.lg,
                96,
              ),
              sliver: SliverToBoxAdapter(
                child: _AllPlacesRow(
                  count: places.length,
                  onTap: () => _push(
                    context,
                    FeedScreen(asPage: true, onAddFind: onAddFind),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// "Shared · 3 people" for the owner; "Shared by Ann" for everyone else.
  static String _sharedBadge(SharedBoard board) {
    final role = board.roleOf(SharedBoardStore.instance.uid);
    if (role == BoardRole.owner) {
      return 'Shared · ${plural(board.memberCount, 'person', 'people')}';
    }
    return 'Shared by ${board.ownerName}';
  }
}

/// Large "Folders" title with the account avatar, for when the shell shows
/// no AppBar.
class _FoldersHeader extends StatelessWidget {
  const _FoldersHeader();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.sm,
          AppSpace.md,
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Folders',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const AccountButton(),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xl,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          style: theme.textTheme.labelMedium?.copyWith(
            letterSpacing: 0.8,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _NoFoldersHint extends StatelessWidget {
  const _NoFoldersHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Text(
        'Make a folder for a trip or a theme, then file places from Inbox '
        'into it.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// "📍 All places · N places" — every saved place, searchable (was the
/// Saved tab).
class _AllPlacesRow extends StatelessWidget {
  const _AllPlacesRow({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: 64,
        leading: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: AppRadius.smAll,
          ),
          child: Icon(Icons.place_outlined, color: scheme.onSurfaceVariant),
        ),
        title: const Text('All places'),
        subtitle: Text(plural(count, 'place')),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

/// Shown when there is nothing at all yet: no places and no folders.
class _EmptyBoardsState extends StatelessWidget {
  const _EmptyBoardsState({
    this.onImportTripLink,
    this.onImportMyMaps,
    this.onAddFind,
  });

  /// See [BoardsScreen.onImportTripLink] / [BoardsScreen.onImportMyMaps].
  final VoidCallback? onImportTripLink;
  final VoidCallback? onImportMyMaps;

  /// See [BoardsScreen.onAddFind].
  final VoidCallback? onAddFind;

  @override
  Widget build(BuildContext context) {
    return EmptyStateCard(
      icon: Icons.folder_open_outlined,
      title: 'No folders yet',
      body:
          'Folders group your places into trips. New places wait in Inbox '
          'until you file them into a folder.',
      // Keeps the buttons clear of a floating button.
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        96,
      ),
      actions: [
        FilledButton.icon(
          onPressed: () => NewBoardDialog.showAndContinue(context),
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('Create your first folder'),
        ),
        if (onImportTripLink != null || onImportMyMaps != null) _importButton(),
        if (onAddFind case final onAddFind?)
          OutlinedButton.icon(
            onPressed: onAddFind,
            icon: const Icon(Icons.add_link),
            label: const Text('Add a place'),
          ),
      ],
    );
  }

  /// "Import a trip": straight to the one source when only one is wired,
  /// else a menu of both (same entries as the shell's Import menu).
  Widget _importButton() {
    final sources = [
      if (onImportTripLink case final onTap?)
        (Icons.link, 'From a shared trip link', onTap),
      if (onImportMyMaps case final onTap?)
        (Icons.map_outlined, 'From Google My Maps', onTap),
    ];
    Widget button(VoidCallback onPressed) => OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.download_outlined),
      label: const Text('Import a trip'),
    );
    if (sources.length == 1) return button(sources.single.$3);
    return MenuAnchor(
      menuChildren: [
        for (final (icon, label, onTap) in sources)
          MenuItemButton(
            leadingIcon: Icon(icon),
            onPressed: onTap,
            child: Text(label),
          ),
      ],
      builder: (context, controller, _) => button(
        () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
