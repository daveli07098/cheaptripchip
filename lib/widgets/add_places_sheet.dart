import 'package:flutter/material.dart';

import '../data/board_store.dart';
import '../data/place_search.dart';
import '../data/place_store.dart';
import '../models/board.dart';
import '../models/place.dart';
import '../theme/app_theme.dart';
import '../utils/plural.dart';

/// "Add places" sheet: every saved place with a checkbox, pre-checked for
/// ones already on [board]. Applies the diff to [BoardStore] in a single
/// write (see [BoardStore.updateBoardPlaces]) rather than one repository
/// write per toggled place — this list can hold ~1,700 saved places.
class AddPlacesSheet extends StatefulWidget {
  const AddPlacesSheet({
    super.key,
    required this.board,
    this.onApply,
    this.initialMessage,
  });

  final Board board;

  /// Shown on the sheet's own messenger once it opens (e.g. "Created …"
  /// right after [NewBoardDialog]) — an outer messenger's SnackBar would sit
  /// beneath this sheet's barrier.
  final String? initialMessage;

  /// Writes the diff; defaults to [BoardStore.updateBoardPlaces]. Shared
  /// boards pass SharedBoardStore's equivalent.
  final Future<void> Function(Set<String> add, Set<String> remove)? onApply;

  static Future<void> show(
    BuildContext context,
    Board board, {
    Future<void> Function(Set<String> add, Set<String> remove)? onApply,
    String? initialMessage,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddPlacesSheet(
        board: board,
        onApply: onApply,
        initialMessage: initialMessage,
      ),
    );
  }

  /// SnackBar text after applying [added] additions and [removed] removals
  /// to [boardName]: "Added 2 places to “Trip”", "Removed 1 place from
  /// “Trip”", or "Added 2 places and removed 1 from “Trip”".
  static String appliedMessage(int added, int removed, String boardName) {
    final name = '“$boardName”';
    if (removed == 0) return 'Added ${plural(added, 'place')} to $name';
    if (added == 0) return 'Removed ${plural(removed, 'place')} from $name';
    return 'Added ${plural(added, 'place')} and removed $removed from $name';
  }

  @override
  State<AddPlacesSheet> createState() => _AddPlacesSheetState();
}

class _AddPlacesSheetState extends State<AddPlacesSheet> {
  final _searchController = TextEditingController();

  /// The sheet's own messenger (built in [build], so below this State's
  /// context — `ScaffoldMessenger.of(context)` would find the outer one).
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  String _query = '';
  bool _busy = false;

  /// The board's membership as of the last write (initial open, or after
  /// applying a batch) — [_selected] is diffed against this baseline to
  /// compute what changed. Computed once (not per build) so toggling a
  /// checkbox among ~1,700 rows doesn't redo the scan.
  late Set<String> _baseline = _membershipOf(widget.board);
  late final Set<String> _selected = Set.of(_baseline);

  static Set<String> _membershipOf(Board board) => {
    for (final section in board.sections) ...section.placeIds,
  };

  @override
  void initState() {
    super.initState();
    final message = widget.initialMessage;
    if (message != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(message)),
        );
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final added = _selected.difference(_baseline);
    final removed = _baseline.difference(_selected);
    if (added.isEmpty && removed.isEmpty) return;
    setState(() => _busy = true);
    final onApply = widget.onApply;
    if (onApply != null) {
      await onApply(added, removed);
    } else {
      await BoardStore.instance.updateBoardPlaces(
        boardId: widget.board.id,
        add: added,
        remove: removed,
      );
    }
    if (!mounted) return;
    setState(() {
      _baseline = Set.of(_selected);
      _busy = false;
    });
    // Own messenger (see build below) — shows above this modal sheet, which
    // stays open so more places can be picked.
    _messengerKey.currentState
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AddPlacesSheet.appliedMessage(
              added.length,
              removed.length,
              widget.board.name,
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        // Own messenger + transparent Scaffold, same shape as
        // BoardPickerSheet: this sheet is itself the topmost modal route, so
        // a SnackBar raised on an outer messenger would render beneath this
        // sheet's modal barrier and never be seen.
        return ScaffoldMessenger(
          key: _messengerKey,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            resizeToAvoidBottomInset: false,
            body: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.lg),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.lg,
                        AppSpace.lg,
                        AppSpace.sm,
                        AppSpace.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Add places to “${widget.board.name}”',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.lg,
                      ),
                      child: TextField(
                        controller: _searchController,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Search saved places',
                          isDense: true,
                        ),
                        onChanged: (q) => setState(() => _query = q),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: ValueListenableBuilder<List<Place>>(
                        valueListenable: PlaceStore.instance.places,
                        builder: (context, places, _) {
                          final filtered = _query.trim().isEmpty
                              ? places
                              : places
                                    .where((p) => placeMatches(p, _query))
                                    .toList();
                          if (filtered.isEmpty) {
                            return const Center(child: Text('No places match'));
                          }
                          return ListView.builder(
                            controller: scrollController,
                            padding: const EdgeInsets.only(bottom: 8),
                            itemCount: filtered.length,
                            itemBuilder: (context, i) =>
                                _placeRow(context, filtered[i]),
                          );
                        },
                      ),
                    ),
                    _bottomBar(context),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _placeRow(BuildContext context, Place place) {
    final color = AppTheme.categoryColor(
      place.category,
      Theme.of(context).brightness,
    );
    return CheckboxListTile(
      value: _selected.contains(place.id),
      onChanged: _busy
          ? null
          : (value) => setState(() {
              if (value == true) {
                _selected.add(place.id);
              } else {
                _selected.remove(place.id);
              }
            }),
      controlAffinity: ListTileControlAffinity.trailing,
      secondary: CircleAvatar(
        radius: 16,
        backgroundColor: color.withValues(alpha: 0.2),
        // Emoji aren't accessible labels — expose the category via
        // Semantics and hide the raw glyph from the a11y tree (WCAG 1.4.1).
        child: Semantics(
          label: place.category.labelEn,
          child: ExcludeSemantics(
            child: Text(
              place.category.emoji,
              style: const TextStyle(fontSize: 15, height: 1),
            ),
          ),
        ),
      ),
      title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: place.areaLabel.isEmpty
          ? null
          : Text(place.areaLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final added = _selected.difference(_baseline);
    final removed = _baseline.difference(_selected);
    final hasChanges = added.isNotEmpty || removed.isNotEmpty;
    // Unchecking an already-saved place is a removal too — once any is
    // pending, the button covers the whole batch rather than only additions.
    final label = removed.isNotEmpty
        ? 'Save changes'
        : 'Add ${plural(added.length, 'place')}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: FilledButton(
        onPressed: hasChanges && !_busy ? _apply : null,
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
        ),
        child: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(label),
      ),
    );
  }
}
