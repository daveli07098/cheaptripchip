import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../models/place.dart';
import '../theme/tokens.dart';
import '../utils/plural.dart';
import 'empty_state_card.dart';
import 'onboarding_sheet.dart';
import 'place_card.dart';
import 'score_stars.dart';

/// Snap fractions for [PlaceListSheet]. `kSheetHalf` matches Material 3's
/// documented default `halfExpandedRatio` (0.5); peek/full are custom to
/// this map screen.
const double kSheetPeek = 0.18;
const double kSheetHalf = 0.5;
const double kSheetFull = 0.92;

/// Every snap stop: peek, half and full.
const List<double> kSheetSnapSizes = [kSheetPeek, kSheetHalf, kSheetFull];

/// Room kept under the last row so the shell's docked centre ＋ button
/// (≈60dp) never covers it.
const double kSheetFabClearance = 88;

/// Lets [MapScreen] drive [PlaceListSheet]'s internal list — specifically,
/// scroll a given place's row into view when its map pin is tapped — without
/// the sheet needing to expose its `State` publicly.
class PlaceListSheetController {
  _PlaceListSheetState? _state;

  void _attach(_PlaceListSheetState state) => _state = state;
  void _detach(_PlaceListSheetState state) {
    if (_state == state) _state = null;
  }

  /// Scrolls the row for [placeId] into view, if currently rendered. Only
  /// moves the list — never the map — matching "pin tap syncs list, list
  /// tap syncs map" (never both ways at once, which would fight the user's
  /// own panning).
  void scrollToPlace(String placeId) => _state?._scrollToPlace(placeId);
}

/// Persistent (non-modal) bottom sheet listing the visible/filtered places,
/// with peek/half/full drag-snap states over the map.
///
/// Tapping a row calls [onSelectPlace] (the map pans/zooms to that place);
/// tapping a row's chevron calls [onOpenDetail] (opens the full
/// [PlaceDetailSheet]). Selection highlighting is driven by [selectedId],
/// which [MapScreen] also sets when a map pin is tapped. It is a
/// [ValueListenable] so a selection change rebuilds only the built rows,
/// not the sheet (or the whole map screen).
class PlaceListSheet extends StatefulWidget {
  const PlaceListSheet({
    super.key,
    required this.places,
    required this.total,
    required this.selectedId,
    required this.onSelectPlace,
    required this.onOpenDetail,
    this.onAddFind,
    this.onDeletePlace,
    this.controller,
    this.sheetController,
  });

  final List<Place> places;
  final int total;
  final ValueListenable<String?> selectedId;
  final ValueChanged<Place> onSelectPlace;
  final ValueChanged<Place> onOpenDetail;

  /// Unused: the sheet's "Add a find" button moved to the shell's docked
  /// centre ＋. Kept so existing callers still compile.
  final VoidCallback? onAddFind;

  /// Swipe a row end-to-start (or its "Delete find" a11y action) to delete
  /// the find; rows aren't swipeable when null. A horizontal swipe doesn't
  /// fight the sheet: its drag is vertical (the scroll view), and the
  /// gesture arena splits the two by direction, as in any list.
  final ValueChanged<Place>? onDeletePlace;
  final PlaceListSheetController? controller;

  /// Exposed so [MapScreen] can read the sheet's current extent (via
  /// `.size`) to compute how much of the map it's covering — needed to pad
  /// pin-centering/cluster-fit calculations so results land above the sheet.
  final DraggableScrollableController? sheetController;

  @override
  State<PlaceListSheet> createState() => _PlaceListSheetState();
}

class _PlaceListSheetState extends State<PlaceListSheet> {
  // Rows are built lazily (`SliverChildBuilderDelegate`) — a My Maps import
  // brings ~1,700 places, too many to build eagerly. Only built rows have a
  // GlobalKey context for `Scrollable.ensureVisible`; [_scrollToPlace]
  // first jumps near an unbuilt row (index × measured row height), then
  // fine-tunes once it is built.
  final Map<String, GlobalKey> _rowKeys = {};
  final GlobalKey _headerKey = GlobalKey();

  /// The sheet's inner scroll controller, from the
  /// [DraggableScrollableSheet] builder.
  ScrollController? _scrollController;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
  }

  @override
  void didUpdateWidget(covariant PlaceListSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    super.dispose();
  }

  GlobalKey _keyFor(String id) => _rowKeys.putIfAbsent(id, () => GlobalKey());

  void _scrollToPlace(String placeId) {
    final rowContext = _rowKeys[placeId]?.currentContext;
    if (rowContext != null) {
      Scrollable.ensureVisible(
        rowContext,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        alignment: 0.5,
      );
      return;
    }
    // Not built yet (off-screen in the lazy list): every row has the same
    // layout, so one built row's height locates any index.
    final controller = _scrollController;
    final index = widget.places.indexWhere((p) => p.id == placeId);
    if (controller == null || !controller.hasClients || index < 0) return;
    double? rowHeight;
    for (final key in _rowKeys.values) {
      final box = key.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        rowHeight = box.size.height;
        break;
      }
    }
    if (rowHeight == null) return;
    final headerBox = _headerKey.currentContext?.findRenderObject();
    final headerHeight = headerBox is RenderBox && headerBox.hasSize
        ? headerBox.size.height
        : 0.0;
    final position = controller.position;
    // Row i starts at headerHeight + i × rowHeight, but the pinned header
    // covers the viewport's top headerHeight — centre the row in the space
    // below it.
    final target =
        index * rowHeight -
        (position.viewportDimension - headerHeight - rowHeight) / 2;
    controller.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final built = _rowKeys[placeId]?.currentContext;
      if (built == null || !mounted) return;
      Scrollable.ensureVisible(
        built,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        alignment: 0.5,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return DraggableScrollableSheet(
      controller: widget.sheetController,
      initialChildSize: kSheetPeek,
      minChildSize: kSheetPeek,
      maxChildSize: kSheetFull,
      snap: true,
      snapSizes: kSheetSnapSizes,
      // Fixed, short settle time; the default is derived from fling
      // velocity, so slow releases crept to the snap point.
      snapAnimationDuration: const Duration(milliseconds: 220),
      builder: (context, scrollController) {
        _scrollController = scrollController;
        return Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: _sheetTopRadius,
            // Outline instead of a black shadow, which vanishes on dark
            // surfaces; the theme's shadow still lifts it in light mode.
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
            boxShadow: [
              BoxShadow(
                color: theme.shadowColor.withValues(alpha: 0.2),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          // A single `CustomScrollView` (rather than a Column of a static
          // header + an inner ListView) so dragging anywhere — handle,
          // header, or rows — moves the same scroll controller the sheet is
          // watching for its snap gestures. A header-only inner Column left
          // the handle/header undraggable (only the inner ListView was
          // attached to `scrollController`).
          child: CustomScrollView(
            controller: scrollController,
            slivers: [
              // Pinned so the title stays visible when the list is
              // scrolled. It is still inside this scroll view, so a drag
              // that starts on it moves the sheet exactly as before.
              PinnedHeaderSliver(
                child: DecoratedBox(
                  // Opaque (rows scroll underneath), with the sheet's own
                  // rounded top corners.
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: _sheetTopRadius,
                  ),
                  child: Column(
                    key: _headerKey,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _DragHandle(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.xl,
                          0,
                          AppSpace.xl,
                          AppSpace.sm,
                        ),
                        child: _SheetTitle(
                          shown: widget.places.length,
                          total: widget.total,
                          area: _commonCity(widget.places),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.places.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyState(filtered: widget.total > 0),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.only(
                    bottom:
                        kSheetFabClearance +
                        MediaQuery.of(context).padding.bottom,
                  ),
                  sliver: SliverList.builder(
                    itemCount: widget.places.length,
                    itemBuilder: (context, i) {
                      final place = widget.places[i];
                      return ValueListenableBuilder<String?>(
                        key: _keyFor(place.id),
                        valueListenable: widget.selectedId,
                        builder: (context, selectedId, _) => _deletable(
                          context,
                          place,
                          _PlaceRow(
                            place: place,
                            selected: place.id == selectedId,
                            onTap: () => widget.onSelectPlace(place),
                            onOpenDetail: () => widget.onOpenDetail(place),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// [row] wrapped in the swipe-to-delete [Dismissible] (same look as the
/// Saved tab and board rows) when [PlaceListSheet.onDeletePlace] is set.
extension on _PlaceListSheetState {
  Widget _deletable(BuildContext context, Place place, Widget row) {
    final onDelete = widget.onDeletePlace;
    if (onDelete == null) return row;
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('sheet/${place.id}'),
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
      onDismissed: (_) => onDelete(place),
      child: Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(label: 'Delete place'): () => onDelete(place),
        },
        child: row,
      ),
    );
  }
}

const BorderRadius _sheetTopRadius = BorderRadius.vertical(
  top: Radius.circular(AppRadius.lg),
);

/// The city every one of [places] is in, or null when they span several (or
/// any has none) — shown next to the title as the area the view is in.
String? _commonCity(List<Place> places) {
  if (places.isEmpty) return null;
  final city = places.first.city.trim();
  if (city.isEmpty || city == 'Unknown') return null;
  for (final place in places) {
    if (place.city.trim() != city) return null;
  }
  return city;
}

/// "N places" (+ " · Area" when the view is in one city) and, only while a
/// filter hides some places, a secondary "of M".
class _SheetTitle extends StatelessWidget {
  const _SheetTitle({required this.shown, required this.total, this.area});

  final int shown;
  final int total;
  final String? area;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filtered = total > shown;
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Semantics(
      header: true,
      child: Row(
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: plural(shown, 'place')),
                if (filtered) TextSpan(text: ' of $total', style: secondary),
              ],
            ),
            style: theme.textTheme.titleMedium,
            maxLines: 1,
          ),
          if (area != null)
            Flexible(
              child: Text(
                ' · $area',
                style: secondary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    // A slim visual pill; the whole pinned header is the drag target, so
    // the handle itself needn't be a 48dp box.
    return SizedBox(
      height: AppSpace.xl + AppSpace.sm,
      child: Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.outlineVariant,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filtered});

  /// True when the store has places but the active search and/or category
  /// filter hides them all — the copy must not claim the user has "no finds".
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    if (filtered) {
      return const EmptyStateCard(
        icon: Icons.search_off,
        title: 'No matches',
        body: 'Try another search, or clear the filters.',
        padding: EdgeInsets.fromLTRB(
          AppSpace.xxl,
          AppSpace.sm,
          AppSpace.xxl,
          kSheetFabClearance,
        ),
      );
    }
    // The shell's centre ＋ is the add action, so it isn't repeated here.
    return EmptyStateCard(
      icon: Icons.travel_explore,
      title: 'No places yet',
      body:
          'Tap ＋ to save a place from an Instagram or TikTok post. '
          '$kSameFindsExplainer',
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xxl,
        AppSpace.sm,
        AppSpace.xxl,
        kSheetFabClearance,
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: () => showOnboardingSheet(context),
          icon: const Icon(Icons.help_outline),
          label: const Text('How it works'),
        ),
      ],
    );
  }
}

/// One sheet row: the shared [PlaceCard] at compact density. Every row
/// must keep the same height — [_PlaceListSheetState._scrollToPlace] jumps
/// to an unbuilt row by index × one measured row's height — so nothing here
/// may add a line for only some places (PlaceCard keeps one name line and
/// one meta line; the score badge sits in the trailing slot).
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.place,
    required this.selected,
    required this.onTap,
    required this.onOpenDetail,
  });

  final Place place;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    return PlaceCard(
      place: place,
      density: PlaceCardDensity.compact,
      selected: selected,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (place.myScore != null) ScoreBadge(score: place.myScore!),
          IconButton(
            onPressed: onOpenDetail,
            icon: const Icon(Icons.chevron_right),
            tooltip: 'View details',
          ),
        ],
      ),
    );
  }
}
