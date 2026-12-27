import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../data/board_store.dart';
import '../data/map_filter.dart';
import '../data/place_store.dart';
import '../data/shared_board_store.dart';
import '../models/board.dart';
import '../models/place.dart';
import '../models/shared_board.dart';
import '../services/trip_share.dart';
import '../theme/app_theme.dart';
import '../utils/folders.dart';
import '../utils/plural.dart';
import '../widgets/accessible_emoji.dart';
import '../widgets/add_places_sheet.dart';
import '../widgets/board_picker_sheet.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/export_sheet.dart';
import '../widgets/move_to_folder.dart';
import '../widgets/place_card.dart';
import '../widgets/selection_bar.dart';
import '../widgets/sharing_sheet.dart';
import '../widgets/show_place_on_map.dart';
import '../widgets/sign_in_gate.dart';
import 'place_detail_sheet.dart';
import 'trip_plan_screen.dart';

enum _FolderMenuAction { addPlaces, sendCopy, rename, delete, leave }

enum _RowAction { showOnMap, move, saveCopy, remove }

/// One folder (a personal or shared board) as a page: a hero header with
/// Plan trip / Show on map / Share, then its sections with [PlaceCard] rows.
///
/// The board is looked up by [boardId] on every build, so renames, moves
/// and remote edits show live; the page closes itself once the board is
/// gone (deleted, left, or turned into a shared board by "Share").
class FolderScreen extends StatefulWidget {
  const FolderScreen({
    super.key,
    required this.boardId,
    this.shared = false,
    this.onShowOnMap,
  });

  final String boardId;

  /// [boardId] names a shared board (SharedBoardStore), not a personal one.
  final bool shared;

  /// "Show on map" with the board's [BoardRef.key]; hidden when null.
  final ValueChanged<String>? onShowOnMap;

  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  final _selection = PlaceSelection();
  final Set<String> _collapsed = {};
  bool _closing = false;

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  SharedBoard? get _shared => widget.shared
      ? SharedBoardStore.instance.byIdOrNull(widget.boardId)
      : null;

  Board? get _board => widget.shared
      ? _shared?.board
      : BoardStore.instance.byIdOrNull(widget.boardId);

  BoardPermissions get _can {
    final shared = _shared;
    if (shared == null) return BoardPermissions.personal;
    return BoardPermissions.forRole(
      shared.roleOf(SharedBoardStore.instance.uid),
    );
  }

  /// Personal folders (not shared) get Move, long-press multi-select and
  /// open the place page with a Move action.
  bool get _isPersonal => !widget.shared;

  /// Resolves the board's place ids: the user's places for personal
  /// boards, the board's own place copies for shared ones.
  Map<String, Place> get _placesById => widget.shared
      ? SharedBoardStore.instance.placesOf(widget.boardId)
      : {for (final p in PlaceStore.instance.places.value) p.id: p};

  String get _mapKey => BoardRef.keyFor(widget.boardId, shared: widget.shared);

  /// "Shared with 3 people" for the owner; "Shared by Ann · View only" for
  /// everyone else.
  String? _sharedBadge(SharedBoard? shared) {
    if (shared == null) return null;
    final role = shared.roleOf(SharedBoardStore.instance.uid);
    if (role == BoardRole.owner) {
      return 'shared with ${plural(shared.memberCount, 'person', 'people')}';
    }
    return 'Shared by ${shared.ownerName} · ${role?.label ?? ''}';
  }

  /// Leaves the page once its board is gone. `removeRoute` rather than a
  /// pop: a sheet opened from here (e.g. sharing settings) may be on top.
  void _closeWhenGone() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final shared = SharedBoardStore.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlaceStore.instance.places,
        BoardStore.instance.boards,
        shared.boards,
        shared.places,
        _selection,
      ]),
      builder: (context, _) {
        final board = _board;
        if (board == null) {
          _closeWhenGone();
          return const Scaffold();
        }
        final placesById = _placesById;
        final sections = [
          for (final section in board.sections)
            (section, section.placeIds.where(placesById.containsKey).toList()),
        ].where((s) => s.$2.isNotEmpty).toList();
        final visible = {for (final s in sections) ...s.$2};
        _selection.retainOnly(visible);
        final selecting = _selection.active;

        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _selection.clear();
          },
          child: Scaffold(
            appBar: AppBar(
              title: selecting ? Text('${_selection.count} selected') : null,
              actions: [
                if (selecting)
                  TextButton(
                    onPressed: () => _selection.selectAll(visible),
                    child: const Text('Select all'),
                  )
                else
                  _folderMenu(context, board),
                const SizedBox(width: AppSpace.xs),
              ],
            ),
            bottomNavigationBar: selecting
                ? SelectionBar(
                    count: _selection.count,
                    onCancel: _selection.clear,
                    onMove: _isPersonal
                        ? () => _moveSelected(context, board)
                        : null,
                    secondaryLabel: 'Remove from folder',
                    secondaryIcon: Icons.remove_circle_outline,
                    onSecondary: _can.canEditPlaces
                        ? () => _removeSelected(context, board)
                        : null,
                  )
                : null,
            body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: _Hero(
                    board: board,
                    placeCount: visible.length,
                    sectionCount: sections.length,
                    sharedBadge: _sharedBadge(_shared),
                    onPlanTrip: () => _planTrip(context, board, placesById),
                    onShowOnMap: widget.onShowOnMap == null
                        ? null
                        : () => widget.onShowOnMap!(_mapKey),
                    shareLabel: widget.shared ? 'Sharing' : 'Share',
                    onShare: () => widget.shared
                        ? SharingSheet.show(context, board.id)
                        : _shareBoard(context, board),
                  ),
                ),
                if (sections.isEmpty)
                  SliverToBoxAdapter(child: _emptyFolder(context, board)),
                for (final (section, ids) in sections) ...[
                  SliverToBoxAdapter(
                    child: _SectionHeader(
                      title: section.title,
                      count: ids.length,
                      expanded: !_collapsed.contains(section.title),
                      onToggle: () => setState(() {
                        if (!_collapsed.remove(section.title)) {
                          _collapsed.add(section.title);
                        }
                      }),
                    ),
                  ),
                  if (!_collapsed.contains(section.title))
                    SliverList.builder(
                      itemCount: ids.length,
                      itemBuilder: (context, i) =>
                          _row(context, board, section, placesById[ids[i]]!),
                    ),
                ],
                const SliverToBoxAdapter(
                  child: SizedBox(height: AppSpace.xxl * 2),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _emptyFolder(BuildContext context, Board board) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(
        children: [
          Text(
            'No places in this folder yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_can.canEditPlaces) ...[
            const SizedBox(height: AppSpace.md),
            OutlinedButton.icon(
              onPressed: () => _addPlaces(context, board),
              icon: const Icon(Icons.playlist_add),
              label: const Text('Add places…'),
            ),
          ],
        ],
      ),
    );
  }

  // ---- Folder actions -------------------------------------------------

  /// ⋮ entries by role, split by dividers: Add places… | Send a copy (a
  /// one-time snapshot) | Rename, Delete / Leave folder. Plan trip, Show on
  /// map and Share are the hero's buttons, so they aren't repeated here.
  Widget _folderMenu(BuildContext context, Board board) {
    final error = Theme.of(context).colorScheme.error;
    PopupMenuItem<_FolderMenuAction> item(
      _FolderMenuAction value,
      IconData icon,
      String label, {
      String? subtitle,
      Color? color,
    }) {
      return PopupMenuItem(
        value: value,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: color),
          title: Text(label, style: TextStyle(color: color)),
          subtitle: subtitle == null ? null : Text(subtitle),
        ),
      );
    }

    final groups = <List<PopupMenuEntry<_FolderMenuAction>>>[
      [
        if (_can.canEditPlaces)
          item(_FolderMenuAction.addPlaces, Icons.playlist_add, 'Add places…'),
      ],
      [
        item(
          _FolderMenuAction.sendCopy,
          Icons.ios_share,
          'Send a copy',
          subtitle: 'One-time snapshot — link or file',
        ),
      ],
      [
        if (_can.canManage) ...[
          item(_FolderMenuAction.rename, Icons.edit_outlined, 'Rename'),
          item(
            _FolderMenuAction.delete,
            Icons.delete_outline,
            'Delete',
            color: error,
          ),
        ],
        if (_can.canLeave)
          item(
            _FolderMenuAction.leave,
            Icons.logout,
            'Leave folder',
            color: error,
          ),
      ],
    ];
    final entries = <PopupMenuEntry<_FolderMenuAction>>[];
    for (final group in groups) {
      if (group.isEmpty) continue;
      if (entries.isNotEmpty) entries.add(const PopupMenuDivider());
      entries.addAll(group);
    }
    return PopupMenuButton<_FolderMenuAction>(
      tooltip: 'Folder options',
      icon: const Icon(Icons.more_vert),
      onSelected: (action) => _handleMenuAction(context, board, action),
      itemBuilder: (_) => entries,
    );
  }

  Future<void> _handleMenuAction(
    BuildContext context,
    Board board,
    _FolderMenuAction action,
  ) async {
    switch (action) {
      case _FolderMenuAction.addPlaces:
        await _addPlaces(context, board);
      case _FolderMenuAction.sendCopy:
        ExportSheet.show(
          context,
          TripBundle(
            title: board.name,
            places: folderPlaces(board, _placesById),
          ),
        );
      case _FolderMenuAction.rename:
        await _renameBoard(context, board);
      case _FolderMenuAction.delete:
        if (widget.shared) {
          await _deleteSharedBoard(context, board);
        } else {
          await _deleteBoard(context, board);
        }
      case _FolderMenuAction.leave:
        final shared = _shared;
        if (shared != null) await SharingSheet.confirmLeave(context, shared);
    }
  }

  Future<void> _addPlaces(BuildContext context, Board board) {
    final shared = _shared;
    return AddPlacesSheet.show(
      context,
      board,
      onApply: shared == null
          ? null
          : (add, remove) => SharedBoardStore.instance.updateFromSaved(
              shared.id,
              add: add,
              remove: remove,
            ),
    );
  }

  /// Opens the AI trip planner. Only personal boards keep the plan (see
  /// [Board.tripPlan]); for shared boards it stays local.
  Future<void> _planTrip(
    BuildContext context,
    Board board,
    Map<String, Place> placesById,
  ) {
    return openTripPlanner(
      context,
      board: board,
      placesById: placesById,
      onSave: widget.shared
          ? null
          : (plan) => BoardStore.instance.saveTripPlan(board.id, plan),
    );
  }

  /// Personal → shared: guests are asked to sign in first; otherwise the
  /// board moves to a shared board and the sharing sheet opens. This page
  /// closes itself when the personal board goes away.
  Future<void> _shareBoard(BuildContext context, Board board) async {
    final signedIn = await ensureSignedInForSharing(
      context,
      title: 'Sign in to share',
      message:
          'Shared folders live in your account, so friends can view or '
          'edit them with you.',
    );
    if (!signedIn || !context.mounted) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Share “${board.name}”?',
      body:
          'It becomes a shared folder you can invite people to. Your scores '
          '& notes stay private unless you choose to include them.',
      action: 'Share',
      destructive: false,
    );
    if (!confirmed || !context.mounted) return;
    // This page closes once the move lands — keep handles that outlive it.
    final navigatorContext = Navigator.of(context).context;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final shared = await SharedBoardStore.instance.shareBoard(board);
      if (shared == null || !navigatorContext.mounted) return;
      await SharingSheet.show(navigatorContext, shared.id);
    } catch (e) {
      debugPrint('share board failed: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't share the folder. Try again.")),
      );
    }
  }

  /// Owner deleting a shared board: gone for everyone, no undo.
  Future<void> _deleteSharedBoard(BuildContext context, Board board) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete “${board.name}” for everyone?',
      body: 'Everyone loses access. Your own places stay in All places.',
      action: 'Delete',
    );
    if (!confirmed) return;
    await SharedBoardStore.instance.delete(board.id);
  }

  Future<void> _renameBoard(BuildContext context, Board board) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameFolderDialog(initialName: board.name),
    );
    if (newName == null) return;
    if (widget.shared) {
      await SharedBoardStore.instance.rename(board.id, newName);
    } else {
      await BoardStore.instance.renameBoard(board.id, newName);
    }
  }

  Future<void> _deleteBoard(BuildContext context, Board board) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete “${board.name}”?',
      body: 'Its places stay in All places (or go back to Inbox).',
      action: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    // Grabbed before the optimistic delete closes this page.
    final messenger = ScaffoldMessenger.of(context);
    final removed = await BoardStore.instance.deleteBoard(board.id);
    if (removed == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text('Deleted “${board.name}”'),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () => BoardStore.instance.restoreBoard(removed),
        ),
      ),
    );
  }

  // ---- Rows -----------------------------------------------------------

  Widget _row(
    BuildContext context,
    Board board,
    BoardSection section,
    Place place,
  ) {
    final selecting = _selection.active;
    final canRemove = _can.canEditPlaces;
    final card = PlaceCard(
      key: ValueKey('row/${section.title}/${place.id}'),
      place: place,
      selectionMode: selecting,
      selected: _selection.contains(place.id),
      onTap: selecting
          ? () => _selection.toggle(place.id)
          : () => _openPlace(context, board, place),
      onLongPress: _isPersonal && !selecting
          ? () => _selection.start(place.id)
          : null,
      trailing: selecting
          ? const SizedBox.shrink()
          : (canRemove || _isPersonal)
          ? _rowMenu(context, board, place)
          : _can.canSaveCopies
          ? IconButton(
              tooltip: 'Save to my places',
              icon: const Icon(Icons.bookmark_add_outlined, size: 20),
              onPressed: () => _saveToMyPlaces(context, place),
            )
          : null,
    );
    if (!canRemove || selecting) return card;

    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('${board.id}/${section.title}/${place.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: scheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.remove_circle_outline, color: scheme.onError),
            const SizedBox(width: AppSpace.sm),
            Text(
              'Remove',
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: scheme.onError),
            ),
          ],
        ),
      ),
      onDismissed: (_) => _removePlace(context, board, place),
      // A Dismissible's swipe gesture alone isn't exposed to assistive tech
      // — pair it with an explicit custom action.
      child: Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(label: 'Remove from folder'): () =>
              _removePlace(context, board, place),
          if (_isPersonal)
            CustomSemanticsAction(label: 'Move to another folder'): () =>
                moveToFolder(context, [place.id], fromBoardId: board.id),
        },
        child: card,
      ),
    );
  }

  void _openPlace(BuildContext context, Board board, Place place) {
    final shared = _shared;
    PlaceDetailSheet.show(
      context,
      place,
      source: shared != null
          ? PlaceDetailSource.sharedBoard(
              shared,
              shared.roleOf(SharedBoardStore.instance.uid),
            )
          : PlaceDetailSource.personalBoard(board.id),
    );
  }

  /// ⋮ on a row: Show on map, Move to… (personal folders), Save to my
  /// places (shared-folder editors) and Remove from folder.
  Widget _rowMenu(BuildContext context, Board board, Place place) {
    PopupMenuItem<_RowAction> item(
      _RowAction value,
      IconData icon,
      String label,
    ) {
      return PopupMenuItem(
        value: value,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(label),
        ),
      );
    }

    final showOnMap = ShowPlaceOnMap.maybeOf(context);
    return PopupMenuButton<_RowAction>(
      tooltip: 'Place options',
      icon: const Icon(Icons.more_vert, size: 20),
      onSelected: (action) => switch (action) {
        _RowAction.showOnMap => showOnMap?.call(place),
        _RowAction.move => moveToFolder(context, [
          place.id,
        ], fromBoardId: board.id),
        _RowAction.saveCopy => _saveToMyPlaces(context, place),
        _RowAction.remove => _removePlace(context, board, place),
      },
      itemBuilder: (context) => [
        if (showOnMap != null)
          item(_RowAction.showOnMap, Icons.map_outlined, 'Show on map'),
        if (_isPersonal)
          item(_RowAction.move, Icons.drive_file_move_outline, 'Move to…'),
        if (_can.canSaveCopies)
          item(
            _RowAction.saveCopy,
            Icons.bookmark_add_outlined,
            'Save to my places',
          ),
        if (_can.canEditPlaces)
          item(
            _RowAction.remove,
            Icons.remove_circle_outline,
            'Remove from folder',
          ),
      ],
    );
  }

  Future<void> _saveToMyPlaces(BuildContext context, Place place) async {
    final messenger = ScaffoldMessenger.of(context);
    final added = await SharedBoardStore.instance.saveToMyPlaces(place);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          added
              ? 'Saved “${place.name}” to your places'
              : '“${place.name}” is already in your places',
        ),
      ),
    );
  }

  Future<void> _removePlace(
    BuildContext context,
    Board board,
    Place place,
  ) async {
    // Grabbed before the store mutation optimistically rebuilds this row's
    // ancestors without it.
    final messenger = ScaffoldMessenger.of(context);
    if (widget.shared) {
      final removed = await SharedBoardStore.instance.removePlace(
        board.id,
        place.id,
      );
      if (removed == null) return;
      final (copy, titles) = removed;
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Removed from ${board.name}'),
          action: SnackBarAction(
            label: 'UNDO',
            // Re-adding puts the place in one section — the first it was
            // in (it may have sat in several).
            onPressed: () => SharedBoardStore.instance.updatePlaces(
              board.id,
              newPlaces: [copy],
              sectionTitle: titles.isEmpty ? null : titles.first,
            ),
          ),
        ),
      );
      return;
    }
    await removeFromBoardWithUndo(
      messenger,
      boardId: board.id,
      placeId: place.id,
    );
  }

  // ---- Multi-select ---------------------------------------------------

  Future<void> _moveSelected(BuildContext context, Board board) async {
    final ids = _selection.ids.toList();
    final moved = await moveToFolder(context, ids, fromBoardId: board.id);
    if (moved != null) _selection.clear();
  }

  /// Removes every ticked place in one update, with one UNDO for all.
  Future<void> _removeSelected(BuildContext context, Board board) async {
    final ids = _selection.ids;
    final messenger = ScaffoldMessenger.of(context);
    _selection.clear();
    if (widget.shared) {
      final removed = <(Place, List<String>)>[];
      for (final id in ids) {
        final r = await SharedBoardStore.instance.removePlace(board.id, id);
        if (r != null) removed.add(r);
      }
      if (removed.isEmpty) return;
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Removed ${plural(removed.length, 'place')} from ${board.name}',
          ),
          action: SnackBarAction(
            label: 'UNDO',
            onPressed: () async {
              for (final (copy, titles) in removed) {
                await SharedBoardStore.instance.updatePlaces(
                  board.id,
                  newPlaces: [copy],
                  sectionTitle: titles.isEmpty ? null : titles.first,
                );
              }
            },
          ),
        ),
      );
      return;
    }
    final before = BoardStore.instance.byIdOrNull(board.id);
    if (before == null) return;
    await BoardStore.instance.updateBoardPlaces(
      boardId: board.id,
      add: const {},
      remove: ids,
    );
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Removed ${plural(ids.length, 'place')} from ${board.name}',
        ),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () => BoardStore.instance.restoreBoards([before]),
        ),
      ),
    );
  }
}

/// The folder page's header: emoji, name, "N places · N sections · shared
/// with N", and the Plan trip / Show on map / Share buttons.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.board,
    required this.placeCount,
    required this.sectionCount,
    required this.sharedBadge,
    required this.onPlanTrip,
    required this.onShowOnMap,
    required this.shareLabel,
    required this.onShare,
  });

  final Board board;
  final int placeCount;
  final int sectionCount;
  final String? sharedBadge;
  final VoidCallback onPlanTrip;
  final VoidCallback? onShowOnMap;
  final String shareLabel;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHero = scheme.onPrimaryContainer;
    final summary = [
      plural(placeCount, 'place'),
      plural(sectionCount, 'section'),
      ?sharedBadge,
    ].join(' · ');
    final tonal = FilledButton.styleFrom(
      backgroundColor: scheme.surface.withValues(alpha: 0.7),
      foregroundColor: onHero,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: AppRadius.lgAll,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AccessibleEmoji(
                emoji: board.emoji,
                label: 'Folder icon',
                fontSize: 34,
                height: 1.1,
              ),
              const SizedBox(height: AppSpace.xs),
              Semantics(
                header: true,
                child: Text(
                  board.name,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: onHero,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                summary,
                style: theme.textTheme.bodyMedium?.copyWith(color: onHero),
              ),
              const SizedBox(height: AppSpace.md),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  FilledButton.icon(
                    onPressed: onPlanTrip,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Plan trip'),
                  ),
                  if (onShowOnMap != null)
                    FilledButton.icon(
                      onPressed: onShowOnMap,
                      style: tonal,
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('Show on map'),
                    ),
                  FilledButton.icon(
                    onPressed: onShare,
                    style: tonal,
                    icon: const Icon(Icons.person_add_alt),
                    label: Text(shareLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A section title ("Food · 3"), tappable to collapse its rows.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.onToggle,
  });

  final String title;
  final int count;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      expanded: expanded,
      label: '$title, ${plural(count, 'place')}',
      onTap: onToggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                Text(
                  '$count',
                  style: theme.textTheme.labelMedium?.copyWith(color: muted),
                ),
                const SizedBox(width: AppSpace.xs),
                AnimatedRotation(
                  turns: expanded ? 0 : -0.25,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(Icons.expand_more, size: 20, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Owns its [TextEditingController] so it is disposed only when the dialog
/// route is gone. Disposing it right after `showDialog` returned crashed: the
/// dialog's exit animation still rebuilds the TextField with it.
class _RenameFolderDialog extends StatefulWidget {
  const _RenameFolderDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameFolderDialog> createState() => _RenameFolderDialogState();
}

class _RenameFolderDialogState extends State<_RenameFolderDialog> {
  late final _controller = TextEditingController(text: widget.initialName);

  /// Same rule as [NewBoardDialog]: a name is required (trimmed).
  String get _name => _controller.text.trim();

  void _save() {
    if (_name.isNotEmpty) Navigator.pop(context, _name);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename folder'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        // Same cap as NewBoardDialog.
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'Folder name'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _name.isEmpty ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
