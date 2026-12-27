import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/board_store.dart';
import '../data/photo_store.dart';
import '../data/place_store.dart';
import '../data/shared_board_store.dart';
import '../models/board.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import '../models/place_area.dart';
import '../models/place_details.dart';
import '../models/place_note.dart';
import '../models/place_rating.dart';
import '../models/shared_board.dart';
import '../services/place_enricher.dart';
import '../theme/app_theme.dart';
import '../widgets/accessible_emoji.dart';
import '../widgets/board_picker_sheet.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/delete_find.dart';
import '../widgets/location_fix.dart';
import '../widgets/move_to_folder.dart';
import '../widgets/place_photo.dart';
import '../widgets/place_photo_actions.dart';
import '../widgets/score_stars.dart';
import '../widgets/share_or_report.dart';
import '../widgets/show_place_on_map.dart';
import '../widgets/show_snack.dart';
import '../widgets/user_avatar.dart';

/// Where a [PlaceDetailSheet] was opened from. [mine] (the default) is the
/// user's own Saved place (or the auto "New finds" board) — every personal
/// control (favourite, my review, photo, area/type edit, add to board) is
/// available. [sharedBoard] is a place copy on someone else's — or the
/// user's own — shared board: those controls act on the *user's own* Saved
/// store, so they'd either be meaningless (editing a copy nobody else sees)
/// or dangerous (reading/writing the wrong person's `users/{uid}/photos`).
/// Shared-board places are always shown read-only, whatever the [role] —
/// see docs/shared-boards.md's place-detail follow-up — except the
/// member's own rating (`_SharedRatingsSection`), which lives in the
/// board's `ratings` subcollection, not in anyone's Saved store.
class PlaceDetailSource {
  const PlaceDetailSource._({this.board, this.role, this.personalBoardId});

  /// The default: the place is the user's own.
  static const mine = PlaceDetailSource._();

  /// The user's own place, opened from their personal board
  /// [personalBoardId] — same as [mine], plus a folder-row "Move…" to another
  /// folder.
  factory PlaceDetailSource.personalBoard(String boardId) =>
      PlaceDetailSource._(personalBoardId: boardId);

  /// Opened from [board]'s place list, as [role] (owner/editor/viewer).
  factory PlaceDetailSource.sharedBoard(SharedBoard board, BoardRole? role) =>
      PlaceDetailSource._(board: board, role: role);

  final SharedBoard? board;
  final BoardRole? role;

  /// Set when opened from one of the user's personal boards.
  final String? personalBoardId;

  bool get isSharedBoard => board != null;
}

/// Detail card (ANALYSIS.md §4): photo header, location badge, AI description,
/// original caption, source attribution, address + hours, "Open in Google Maps"
/// deep link, and the social/board action row.
///
/// Presented as a draggable bottom sheet so it works over the map or the feed.
class PlaceDetailSheet extends StatelessWidget {
  const PlaceDetailSheet({
    super.key,
    required this.place,
    this.source = PlaceDetailSource.mine,
    this.onShowOnMap,
    this.hostMessenger,
    this.currentMapCenter,
  });

  final Place place;

  /// See [PlaceDetailSource]. Governs whether this shows the personal edit
  /// controls or a read-only view with "Save to my places".
  final PlaceDetailSource source;

  /// "Show on map" (the sheet closes first); hidden when null.
  final ValueChanged<Place>? onShowOnMap;

  /// The messenger of the screen under this sheet — "Delete find" closes
  /// the sheet (and its own messenger), so its UNDO SnackBar goes here.
  /// Falls back to the messenger above the navigator.
  final ScaffoldMessengerState? hostMessenger;

  /// The centre of the map the sheet was opened over — offered as "Use
  /// current map center" when fixing an unconfirmed location. Null (any
  /// non-map caller) hides that option; address search still works.
  final LatLng Function()? currentMapCenter;

  /// [onShowOnMap] defaults to the home shell's [ShowPlaceOnMap] found from
  /// [context] (the sheet itself is pushed above the shell, so it can't look
  /// it up).
  static Future<void> show(
    BuildContext context,
    Place place, {
    PlaceDetailSource source = PlaceDetailSource.mine,
    ValueChanged<Place>? onShowOnMap,
    LatLng Function()? currentMapCenter,
  }) {
    // Start decoding the header photo now, so it's (ideally) cached by the
    // time the sheet's first frame builds instead of popping in mid-slide.
    precacheHeader(context, place, source: source);
    final showOnMap = onShowOnMap ?? ShowPlaceOnMap.maybeOf(context);
    final hostMessenger = ScaffoldMessenger.maybeOf(context);
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // The photo header draws its own handle; the theme's would add a
      // second one and a 48px inset above the photo.
      showDragHandle: false,
      builder: (_) => PlaceDetailSheet(
        place: place,
        source: source,
        onShowOnMap: showOnMap,
        hostMessenger: hostMessenger,
        currentMapCenter: currentMapCenter,
      ),
    );
  }

  /// Warms the [ImageCache] with exactly the provider (same decode width)
  /// the sheet's photo header will ask for. Callers that know a sheet is
  /// likely next (a pin's preview card) can call it earlier than [show].
  static Future<void> precacheHeader(
    BuildContext context,
    Place place, {
    PlaceDetailSource source = PlaceDetailSource.mine,
  }) {
    final cacheWidth = PlacePhoto.headerCacheWidth(context);
    if (source.isSharedBoard) {
      // Mirrors _PhotoHeader: shared copies never read PhotoStore.
      if (place.photoUrls.isEmpty) return Future.value();
      return PlacePhoto.precacheUrl(
        context,
        place.photoUrls.first,
        cacheWidth: cacheWidth,
      );
    }
    final current = PlaceStore.instance.byIdOrNull(place.id) ?? place;
    return PlacePhoto.precache(context, current, cacheWidth: cacheWidth);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, controller) {
        // Own messenger + transparent Scaffold sized to the sheet: SnackBars
        // shown from inside the sheet (photo errors, Maps failures) render
        // on top of it instead of on the root Scaffold, which sits
        // underneath the modal barrier. The board picker (a modal route on
        // top of this one) has its own messenger for the same reason — see
        // board_picker_sheet.dart.
        return ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            // Dialogs/pickers raising the keyboard over this sheet shouldn't
            // shrink it (the pre-Scaffold Container ignored viewInsets too).
            resizeToAvoidBottomInset: false,
            // The accent (header gradient, area badge) follows the place's
            // current category, so a category-chip change recolours it
            // live — but only the widgets that show store-backed fields
            // listen to PlaceStore (each via _LivePlace, re-reading the
            // current place itself), so an unrelated store flush (e.g. the
            // area backfill) doesn't rebuild the whole sheet. Shared-board copies never read PlaceStore (their
            // id is the owner's own place id — see PlaceDetailSource).
            body: _sheetBody(context, controller),
          ),
        );
      },
    );
  }

  Widget _sheetBody(BuildContext context, ScrollController controller) {
    final shared = source.isSharedBoard;
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.lg),
        ),
      ),
      child: ListView(
        controller: controller,
        // The sheet ignores the keyboard (see build), so inline text fields
        // get the inset as scroll room instead and can be lifted above it.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          _PhotoHeader(place: place, source: source),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.lg,
              AppSpace.lg,
              AppSpace.xxl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TitleRow(place: place, shared: shared),
                _NativeName(place: place, shared: shared),
                _MetaLine(place: place, shared: shared),
                _UnconfirmedLocation(
                  place: place,
                  shared: shared,
                  currentMapCenter: currentMapCenter,
                ),
                if (place.award case final award?) ...[
                  const SizedBox(height: AppSpace.sm),
                  _Pill(
                    color: AppColors.of(context).rating,
                    foreground: theme.colorScheme.onSurface,
                    icon: Icons.emoji_events,
                    label: award,
                  ),
                ],
                const SizedBox(height: AppSpace.sm),
                _CategoryChips(place: place, editable: !shared),
                const SizedBox(height: AppSpace.md),
                if (shared)
                  _SaveToMyPlaces(place: place)
                else
                  _FolderRow(place: place, fromBoardId: source.personalBoardId),
                const SizedBox(height: AppSpace.md),
                _ActionBar(
                  place: place,
                  shared: shared,
                  hostMessenger: hostMessenger,
                  currentMapCenter: currentMapCenter,
                  onShowOnMap: onShowOnMap,
                ),
                const SizedBox(height: AppSpace.sm),
                _Section(
                  title: 'About',
                  initiallyExpanded: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        place.descriptionEn,
                        style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                      ),
                      const SizedBox(height: AppSpace.sm),
                      _InfoRow(icon: Icons.location_on, text: place.address),
                      _InfoRow(icon: Icons.schedule, text: place.hours),
                      _InfoRow(
                        icon: Icons.person_outline,
                        text:
                            'By ${place.sourceHandle} '
                            'on ${place.sourcePlatform.label}',
                      ),
                    ],
                  ),
                ),
                // Everything from here down sits at or below the fold at
                // the sheet's initial size — built one frame later so the
                // opening frame (mid slide-in) only lays out what's seen.
                _AfterFirstFrame(
                  builder: (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DetailsSection(place: place, shared: shared),
                      if (shared)
                        _SharedRatingsSection(
                          place: place,
                          board: source.board!,
                        )
                      else
                        _MyReviewSection(place: place),
                      _Section(
                        title: 'Original caption',
                        child: _OriginalCaption(place: place, shared: shared),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Builds [builder]'s subtree one frame after it's first inserted (an empty
/// box until then), so an opening sheet's first frame skips below-the-fold
/// content. Rebuilds normally afterwards.
class _AfterFirstFrame extends StatefulWidget {
  const _AfterFirstFrame({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_AfterFirstFrame> createState() => _AfterFirstFrameState();
}

class _AfterFirstFrameState extends State<_AfterFirstFrame> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.builder(context) : const SizedBox.shrink();
}

class _PhotoHeader extends StatelessWidget {
  const _PhotoHeader({required this.place, required this.source});

  final Place place;
  final PlaceDetailSource source;

  @override
  Widget build(BuildContext context) {
    // A shared-board copy shares its id with the owner's own Saved place —
    // re-reading PlaceStore/PhotoStore by that id here would leak the
    // owner's personal photo to every other member. Render the static copy
    // (photoUrls only, no photo buttons) instead of re-looking-up "current".
    if (source.isSharedBoard) return _buildHeader(context, place);
    // Re-read the current copy so PhotoStore sees an up-to-date
    // `myPhotoAt` marker (it gates the Firestore read on it).
    return _LivePlace(place: place, builder: _buildHeader);
  }

  Widget _buildHeader(BuildContext context, Place current) {
    // Preference: the user's own photo, then the first source photo, then
    // the category-colour gradient with the emoji.
    final color = AppTheme.categoryColor(
      current.category,
      Theme.of(context).brightness,
    );
    // Same decode width as PlaceDetailSheet.precacheHeader, so a warmed
    // photo is a cache hit and paints in the sheet's first frame.
    final cacheWidth = PlacePhoto.headerCacheWidth(context);
    final gradient = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.9), color.withValues(alpha: 0.4)],
        ),
      ),
      // Emoji aren't accessible labels — expose the category via
      // Semantics and hide the raw glyph from the a11y tree (WCAG 1.4.1).
      child: Center(
        child: AccessibleEmoji(
          emoji: current.category.emoji,
          label: current.category.labelEn,
          fontSize: 56,
          height: 1,
        ),
      ),
    );
    final photo = source.isSharedBoard
        ? (current.photoUrls.isEmpty
              ? gradient
              : PlacePhoto.network(
                  current.photoUrls.first,
                  fallback: gradient,
                  cacheWidth: cacheWidth,
                ))
        : PlacePhoto(
            place: current,
            fallback: gradient,
            cacheWidth: cacheWidth,
          );
    return Stack(
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
          child: SizedBox(height: 180, width: double.infinity, child: photo),
        ),
        Positioned(
          top: AppSpace.md,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                // Sits on a photo or the category gradient, so it takes the
                // surface colour (light in light mode, dark in dark mode)
                // at partial opacity instead of a fixed white.
                color: Theme.of(
                  context,
                ).colorScheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens the [_AreaDialog] for [current] and saves the corrected
/// city/district via [PlaceStore.updateAreas].
Future<void> _editArea(BuildContext context, Place current) async {
  final result = await showDialog<PlaceArea>(
    context: context,
    builder: (_) => _AreaDialog(
      city: current.city,
      district: current.district.isNotEmpty
          ? current.district
          : (current.city.isEmpty ? current.areaLabel.trim() : ''),
      countryCode: current.countryCode,
    ),
  );
  // The dialog already popped itself — no BuildContext use after this.
  if (result == null) return;
  await PlaceStore.instance.updateAreas({current.id: result});
}

/// The place name (headlineSmall) with the favourite toggle on the right
/// (own places only).
class _TitleRow extends StatelessWidget {
  const _TitleRow({required this.place, required this.shared});

  final Place place;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: Text(
              place.name,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        if (!shared)
          _LivePlace(
            place: place,
            // IconButton.isSelected only drives Semantics(selected: ...),
            // not toggled state — wrap explicitly so screen readers
            // announce this as a toggle button, not a selection.
            builder: (context, current) => Semantics(
              toggled: current.isFavorite,
              child: IconButton(
                icon: Icon(
                  current.isFavorite ? Icons.favorite : Icons.favorite_border,
                ),
                color: current.isFavorite ? theme.colorScheme.primary : null,
                tooltip: current.isFavorite
                    ? 'Remove from favourites'
                    : 'Add to favourites',
                isSelected: current.isFavorite,
                onPressed: () => _saveOrWarn(
                  ScaffoldMessenger.of(context),
                  () => PlaceStore.instance.toggleFavorite(place.id),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Shibuya, Tokyo · ★ 4.6 · ¥¥" on one line (district/city — whichever
/// are known; the raw area label for older places that only have that —
/// then the source rating and the AI-filled price level). Live via
/// [_LivePlace] so the background area backfill, a manual edit or the
/// enricher shows up immediately. On the user's own place with no area yet
/// it offers "Add area"; the area is otherwise edited from the ⋮ menu.
class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.place, required this.shared});

  final Place place;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    return _liveOrShared(place, shared, (context, current) {
      final theme = Theme.of(context);
      final area = current.areaDisplay.isNotEmpty
          ? current.areaDisplay
          : current.areaLabel.trim();
      final level = current.details?.priceLevel;
      final price = level == null
          ? null
          : priceSymbolFor(level, current.countryCode);
      final rating = current.rating?.toStringAsFixed(1);
      if (area.isEmpty && rating == null && price == null && shared) {
        return const SizedBox.shrink();
      }
      final style = theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      final parts = <InlineSpan>[
        if (area.isNotEmpty) TextSpan(text: area),
        if (rating != null)
          TextSpan(
            children: [
              TextSpan(
                text: '★ ',
                style: TextStyle(color: AppColors.of(context).rating),
              ),
              TextSpan(text: rating),
            ],
          ),
        if (price != null) TextSpan(text: price),
      ];
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (parts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text.rich(
                TextSpan(
                  style: style,
                  children: [
                    for (var i = 0; i < parts.length; i++) ...[
                      if (i > 0) const TextSpan(text: ' · '),
                      parts[i],
                    ],
                  ],
                ),
              ),
            ),
          if (area.isEmpty && !shared)
            TextButton.icon(
              onPressed: () => _editArea(context, current),
              icon: const Icon(Icons.place_outlined),
              label: const Text('Add area'),
            ),
        ],
      );
    });
  }
}

/// City + District editor, opened by [_editArea]. Pops with the new
/// [PlaceArea] on Save (keeping the country code), `null` on Cancel. Owns
/// its controllers for the same reason as [_TextDialog].
class _AreaDialog extends StatefulWidget {
  const _AreaDialog({
    required this.city,
    required this.district,
    required this.countryCode,
  });

  final String city;
  final String district;
  final String countryCode;

  @override
  State<_AreaDialog> createState() => _AreaDialogState();
}

class _AreaDialogState extends State<_AreaDialog> {
  late final _city = TextEditingController(text: widget.city);
  late final _district = TextEditingController(text: widget.district);

  @override
  void dispose() {
    _city.dispose();
    _district.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Area'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _city,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'City',
              hintText: 'e.g. Tokyo',
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          TextField(
            controller: _district,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'District',
              hintText: 'e.g. Shibuya',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            PlaceArea(
              city: _city.text.trim(),
              district: _district.text.trim(),
              countryCode: widget.countryCode,
            ),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// The rounded, category-tinted chip shared by the award and the
/// category / cuisine chips: an emoji or icon, a label, and an optional
/// trailing icon (▾) when it's tappable. Tappable chips get a ≥48dp hit
/// area around the smaller visual.
///
/// With [semanticsLabel] the pill is one screen-reader node carrying that
/// label (the raw emoji/text are excluded — emoji aren't accessible
/// labels); with [onTap] it's also a button. [foreground] overrides the
/// text/icon colour when [color] alone wouldn't be readable on its tint.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.color,
    required this.label,
    this.foreground,
    this.emoji,
    this.icon,
    this.trailingIcon,
    this.semanticsLabel,
    this.onTap,
  });

  final Color color;
  final Color? foreground;
  final String label;
  final String? emoji;
  final IconData? icon;
  final IconData? trailingIcon;
  final String? semanticsLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = foreground ?? color;
    Widget pill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm - 2,
      ),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.16),
        shape: AppRadius.pill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (emoji case final emoji?)
            Text(emoji, style: Theme.of(context).textTheme.labelLarge)
          else if (icon case final icon?)
            Icon(icon, size: 16, color: textColor),
          const SizedBox(width: AppSpace.xs + 1),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: textColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailingIcon case final trailing?) ...[
            const SizedBox(width: 2),
            Icon(trailing, size: 16, color: textColor),
          ],
        ],
      ),
    );
    if (onTap != null) {
      pill = InkWell(
        customBorder: AppRadius.pill,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(widthFactor: 1, child: pill),
        ),
      );
    }
    if (semanticsLabel == null) return pill;
    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      child: ExcludeSemantics(child: pill),
    );
  }
}

/// The category chip ("🍽️ Restaurant ▾") with the restaurant sub-type chip
/// right next to it when the place is a restaurant. Live via [_LivePlace]
/// so a category change shows or hides the sub-type chip immediately — the
/// one store subscription for both chips; map pins, the feed and filters
/// follow on their own since they read [PlaceStore] too. Not [editable] on
/// a shared-board place: plain chips, no store lookups (see
/// [_CategoryChips.editable]).
class _CategoryChips extends StatelessWidget {
  const _CategoryChips({required this.place, this.editable = true});

  final Place place;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    if (!editable) return _chips(context, place);
    return _LivePlace(place: place, builder: _chips);
  }

  Widget _chips(BuildContext context, Place current) {
    return Wrap(
      spacing: AppSpace.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _CategoryChip(place: current, editable: editable),
        if (current.category == PlaceCategory.restaurant)
          _RestaurantTypeChip(place: current, editable: editable),
      ],
    );
  }
}

/// "☕ Cafe ▾" chip for [Place.category]. Tapping opens an
/// [_EmojiListPicker] and saves via [PlaceStore.updateCategory]; read-only
/// (no ▾, no tap) when not [editable].
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.place, required this.editable});

  final Place place;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final category = place.category;
    // The emoji alone isn't an accessible label — the Semantics carries the
    // category name instead (same as the cuisine chip).
    return _Pill(
      color: AppTheme.categoryColor(category, Theme.of(context).brightness),
      emoji: category.emoji,
      label: category.labelEn,
      trailingIcon: editable ? Icons.expand_more : null,
      semanticsLabel: editable
          ? 'Category: ${category.labelEn}. Tap to change.'
          : 'Category: ${category.labelEn}',
      onTap: editable ? () => _pickCategory(context) : null,
    );
  }

  Future<void> _pickCategory(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await _pickFromList<PlaceCategory>(
      context,
      title: 'Category / 類別',
      values: PlaceCategory.values,
      selected: place.category,
      emojiOf: (c) => c.emoji,
      labelEnOf: (c) => c.labelEn,
      labelZhOf: (c) => c.labelZh,
    );
    if (picked == null) return;
    await _saveOrWarn(
      messenger,
      () => PlaceStore.instance.updateCategory(place.id, picked),
    );
  }
}

/// "🍜 Ramen ▾" chip for a restaurant's cuisine sub-type
/// ([Place.effectiveRestaurantType] — the user's own pick if set, else a
/// keyword-detected guess, else "Other"). Tapping opens an
/// [_EmojiListPicker] and saves the choice via [PlaceStore.setRestaurantType].
/// Stateless over the [place] it's given: [_CategoryChips] already rebuilds
/// it with the current copy after every store change.
class _RestaurantTypeChip extends StatelessWidget {
  const _RestaurantTypeChip({required this.place, this.editable = true});

  final Place place;

  /// False for a shared-board place: no picker (see [_CategoryChips.editable]).
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final type = place.effectiveRestaurantType ?? RestaurantType.other;
    // The chip's emoji isn't an accessible label (WCAG 1.4.1) — the
    // Semantics label names the cuisine instead.
    return _Pill(
      color: AppTheme.categoryColor(
        PlaceCategory.restaurant,
        Theme.of(context).brightness,
      ),
      emoji: type.emoji,
      label: type.labelEn,
      trailingIcon: editable ? Icons.expand_more : null,
      semanticsLabel: editable
          ? 'Cuisine: ${type.labelEn}. Tap to change.'
          : 'Cuisine: ${type.labelEn}',
      onTap: editable ? () => _pickType(context, type) : null,
    );
  }

  Future<void> _pickType(BuildContext context, RestaurantType current) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await _pickFromList<RestaurantType>(
      context,
      title: 'Cuisine / type',
      values: RestaurantType.values,
      selected: current,
      emojiOf: (t) => t.emoji,
      labelEnOf: (t) => t.labelEn,
      labelZhOf: (t) => t.labelZh,
    );
    if (picked == null) return;
    await _saveOrWarn(
      messenger,
      () => PlaceStore.instance.setRestaurantType(place.id, picked),
    );
  }
}

/// Opens an [_EmojiListPicker] over [values]; resolves to the tapped value,
/// or `null` when dismissed without a pick.
Future<T?> _pickFromList<T>(
  BuildContext context, {
  required String title,
  required List<T> values,
  required T selected,
  required String Function(T value) emojiOf,
  required String Function(T value) labelEnOf,
  required String Function(T value) labelZhOf,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    // _EmojiListPicker draws its own rounded surface.
    showDragHandle: false,
    builder: (_) => _EmojiListPicker<T>(
      title: title,
      values: values,
      selected: selected,
      emojiOf: emojiOf,
      labelEnOf: labelEnOf,
      labelZhOf: labelZhOf,
    ),
  );
}

/// Bottom sheet list of emoji-tagged choices (every [PlaceCategory] or
/// [RestaurantType]) with English + Chinese labels and a check on the
/// current [selected] one. Pops with the tapped value — a plain
/// [StatelessWidget] since it holds no controller (never dispose a
/// controller right after `await showModalBottomSheet` returns — this
/// widget simply doesn't own one; see [_TextDialog]).
class _EmojiListPicker<T> extends StatelessWidget {
  const _EmojiListPicker({
    required this.title,
    required this.values,
    required this.selected,
    required this.emojiOf,
    required this.labelEnOf,
    required this.labelZhOf,
  });

  final String title;
  final List<T> values;
  final T selected;
  final String Function(T value) emojiOf;
  final String Function(T value) labelEnOf;
  final String Function(T value) labelZhOf;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.sm,
                AppSpace.lg,
                AppSpace.xs,
              ),
              child: Text(
                title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            for (final value in values)
              ListTile(
                // The title/subtitle name the choice; the emoji is decor.
                leading: ExcludeSemantics(
                  child: Text(
                    emojiOf(value),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                title: Text(labelEnOf(value)),
                subtitle: Text(labelZhOf(value)),
                trailing: value == selected ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, value),
              ),
          ],
        ),
      ),
    );
  }
}

/// Text for the share sheet: the name, "District, City" when either is
/// known ([Place.areaDisplay] — never the extractor's "Unknown"
/// placeholder or a raw "City, Country" region), then the Maps link.
@visibleForTesting
String placeShareText(Place place) {
  final area = place.areaDisplay;
  final title = area.isEmpty ? place.name : '${place.name} — $area';
  return '$title\n${place.googleMapsUrl}';
}

Future<void> _sharePlace(BuildContext context, Place place) =>
    shareOrReport(context, ShareParams(text: placeShareText(place)));

/// Runs a [PlaceStore] write started from this sheet. The store has
/// already reverted its optimistic change when the write fails; this tells
/// the user, on [messenger] (grab it before any `await`, so a dialog that
/// has since closed doesn't matter).
Future<void> _saveOrWarn(
  ScaffoldMessengerState messenger,
  Future<void> Function() write,
) async {
  try {
    await write();
  } catch (error) {
    debugPrint('PlaceDetailSheet: not saved: $error');
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(errorMessage('save'))));
  }
}

/// Rebuilds [builder] with the current copy of [place] from [PlaceStore]
/// after every store change (the passed [place] once it's gone) — the
/// `place` a widget was built with goes stale the moment an edit saves.
/// Only for the user's own places: never wrap a shared-board copy, whose id
/// is the owner's own place id (see [PlaceDetailSource]).
class _LivePlace extends StatelessWidget {
  const _LivePlace({required this.place, required this.builder});

  final Place place;
  final Widget Function(BuildContext context, Place current) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Place>>(
      valueListenable: PlaceStore.instance.places,
      builder: (context, _, _) =>
          builder(context, PlaceStore.instance.byIdOrNull(place.id) ?? place),
    );
  }
}

/// Where the place lives, right under the header. In no folder → "In Inbox"
/// with a primary "Move to folder" (the suggestion from [suggestFolder] is
/// listed first). In folders → "In Tokyo Trip" or "In N folders" with "Change"
/// (the multi add/remove [BoardPickerSheet]) and, when it's in exactly one
/// folder (or the sheet was opened from one), "Move…".
class _FolderRow extends StatelessWidget {
  const _FolderRow({required this.place, this.fromBoardId});

  final Place place;

  /// Personal folder the sheet was opened from (see
  /// [PlaceDetailSource.personalBoard]); "Move…" leaves that one while the
  /// place is still on it.
  final String? fromBoardId;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Board>>(
      valueListenable: BoardStore.instance.boards,
      builder: (context, boards, _) {
        final containing = BoardStore.instance.boardsContaining(place.id);
        return containing.isEmpty
            ? _inbox(context, boards)
            : _filed(context, containing);
      },
    );
  }

  Widget _inbox(BuildContext context, List<Board> boards) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: colors.inboxContainer,
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        children: [
          const AccessibleEmoji(
            emoji: kInboxEmoji,
            label: 'Inbox',
            fontSize: 20,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              'In Inbox',
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.inbox,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          FilledButton(
            onPressed: () => moveToFolder(
              context,
              [place.id],
              suggested: suggestFolder(
                place,
                boards,
                PlaceStore.instance.places.value,
              ),
            ),
            child: const Text('Move to folder'),
          ),
        ],
      ),
    );
  }

  Widget _filed(BuildContext context, List<Board> containing) {
    final theme = Theme.of(context);
    final moveFrom = containing.any((b) => b.id == fromBoardId)
        ? fromBoardId
        : (containing.length == 1 ? containing.first.id : null);
    final label = containing.length == 1
        ? 'In ${containing.first.name}'
        : 'In ${containing.length} folders';
    return Container(
      padding: const EdgeInsets.only(left: AppSpace.md, right: AppSpace.xs),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.mdAll,
      ),
      child: Row(
        children: [
          Icon(
            Icons.folder_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            onPressed: () => BoardPickerSheet.show(context, place),
            child: const Text('Change'),
          ),
          if (moveFrom != null)
            TextButton(
              onPressed: () =>
                  moveToFolder(context, [place.id], fromBoardId: moveFrom),
              child: const Text('Move…'),
            ),
        ],
      ),
    );
  }
}

/// "Save to my places" for a place on a shared folder — copies it into the
/// user's own Saved ([SharedBoardStore.saveToMyPlaces], deduped the same way
/// as the Folders tab's row action). No favourite/folder/move for those:
/// they act on the user's own Saved store and this place isn't necessarily
/// theirs.
class _SaveToMyPlaces extends StatelessWidget {
  const _SaveToMyPlaces({required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) {
    // Listens to the whole list, not a by-id lookup — isSaved dedupes by
    // content, and a shared copy's id is the owner's (see _LivePlace).
    return ValueListenableBuilder<List<Place>>(
      valueListenable: PlaceStore.instance.places,
      builder: (context, _, _) {
        final saved = SharedBoardStore.instance.isSaved(place);
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: saved ? null : () => _save(context),
            icon: Icon(saved ? Icons.check : Icons.bookmark_add),
            // The check icon already says "done" — no "✓" in the text too.
            label: Text(saved ? 'In your places' : 'Save to my places'),
          ),
        );
      },
    );
  }

  Future<void> _save(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final added = await SharedBoardStore.instance.saveToMyPlaces(place);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          added
              ? 'Saved “${place.name}” to your places'
              : '“${place.name}” is already in your Saved list',
        ),
      ),
    );
  }
}

enum _MoreAction { editArea, fixLocation, delete }

/// Icon + label actions under the folder row: Open in Maps, Show on map
/// (when the host offers it), Share, and for the user's own place Photo and
/// a ⋮ "More" menu (edit area, fix location, delete). Each tile is ≥48dp.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.place,
    required this.shared,
    required this.hostMessenger,
    required this.currentMapCenter,
    this.onShowOnMap,
  });

  final Place place;
  final bool shared;
  final ScaffoldMessengerState? hostMessenger;
  final LatLng Function()? currentMapCenter;

  /// See [PlaceDetailSheet.onShowOnMap].
  final ValueChanged<Place>? onShowOnMap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ActionTile(
            icon: Icons.directions_outlined,
            label: 'Directions',
            tooltip: 'Open in Maps',
            onTap: () => _openInMaps(context, place),
          ),
        ),
        if (onShowOnMap case final show?)
          Expanded(
            child: _ActionTile(
              icon: Icons.map_outlined,
              label: 'On map',
              tooltip: 'Show on map',
              onTap: () {
                Navigator.pop(context);
                show(place);
              },
            ),
          ),
        Expanded(
          child: _ActionTile(
            icon: Icons.ios_share,
            label: 'Share',
            onTap: () => _sharePlace(context, place),
          ),
        ),
        if (!shared) ...[
          Expanded(child: _PhotoAction(place: place)),
          Expanded(child: _moreMenu(context)),
        ],
      ],
    );
  }

  Widget _moreMenu(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return PopupMenuButton<_MoreAction>(
      tooltip: 'More',
      onSelected: (action) => _onMore(context, action),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _MoreAction.editArea,
          child: Text('Edit area'),
        ),
        const PopupMenuItem(
          value: _MoreAction.fixLocation,
          child: Text('Fix location'),
        ),
        PopupMenuItem(
          value: _MoreAction.delete,
          child: Text('Delete place', style: TextStyle(color: error)),
        ),
      ],
      child: const _ActionFace(icon: Icons.more_vert, label: 'More'),
    );
  }

  Future<void> _onMore(BuildContext context, _MoreAction action) async {
    final current = PlaceStore.instance.byIdOrNull(place.id) ?? place;
    switch (action) {
      case _MoreAction.editArea:
        await _editArea(context, current);
      case _MoreAction.fixLocation:
        await _fixLocation(context, current, currentMapCenter);
      case _MoreAction.delete:
        await _deleteFind(context, current, hostMessenger);
    }
  }
}

/// "Add photo" / "Change photo" action; add, change and remove all live in
/// the one [showPlacePhotoActions] sheet it opens.
class _PhotoAction extends StatelessWidget {
  const _PhotoAction({required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: PhotoStore.instance.photoFor(place.id),
      builder: (context, bytes, _) => _ActionTile(
        icon: Icons.add_a_photo_outlined,
        label: bytes != null ? 'Change photo' : 'Add photo',
        onTap: () => showPlacePhotoActions(context, place),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? label,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.smAll,
        child: _ActionFace(icon: icon, label: label),
      ),
    );
  }
}

/// The icon-over-label face shared by [_ActionTile] and the More menu.
class _ActionFace extends StatelessWidget {
  const _ActionFace({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56, minWidth: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(height: AppSpace.xs),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelMedium,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openInMaps(BuildContext context, Place place) async {
  // "Open in Google Maps" is just a URL — no API key, no billing.
  final ok = await launchUrl(
    place.googleMapsUrl,
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    showError(context, 'open Google Maps');
  }
}

/// Confirms, closes the sheet, then deletes with an UNDO SnackBar on the
/// screen underneath ([deleteFindWithUndo]).
Future<void> _deleteFind(
  BuildContext context,
  Place place,
  ScaffoldMessengerState? hostMessenger,
) async {
  final navigator = Navigator.of(context);
  final messenger = hostMessenger ?? ScaffoldMessenger.of(navigator.context);
  final confirmed = await showConfirmDialog(
    context,
    title: 'Delete “${place.name}”?',
    body: 'It’s removed from Saved and from all your folders.',
    action: 'Delete',
  );
  if (!confirmed || !context.mounted) return;
  HapticFeedback.mediumImpact();
  navigator.pop();
  await deleteFindWithUndo(messenger, place);
}

Future<void> _fixLocation(
  BuildContext context,
  Place current,
  LatLng Function()? currentMapCenter,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final fixed = await showFixLocationDialog(
    context,
    current,
    currentMapCenter: currentMapCenter,
  );
  if (fixed == null) return;
  await _saveOrWarn(
    messenger,
    () => PlaceStore.instance.setLocation(
      current.id,
      fixed.location,
      address: fixed.address,
    ),
  );
}

/// "Ratings / 評分" on a shared-board place: the signed-in member's own
/// editable rating ([ScoreStars] + remark box, saved to
/// `places/{placeId}/ratings/{uid}` via [SharedBoardStore.setMyRating]),
/// then every other current member's rating, read-only, with who rated it.
///
/// The owner's score/notes baked into the shared copy (only there when
/// [SharedBoard.includeOwnerNotes] is on; see `sharedCopyOf`) stand in as
/// the owner's entry until the owner saves a real rating — shown to other
/// members only, never to the owner themself. Never reads [PlaceStore]: a
/// shared copy keeps the owner's place id, so a store lookup by id would
/// leak the owner's private fields to every member.
class _SharedRatingsSection extends StatefulWidget {
  const _SharedRatingsSection({required this.place, required this.board});

  final Place place;
  final SharedBoard board;

  @override
  State<_SharedRatingsSection> createState() => _SharedRatingsSectionState();
}

class _SharedRatingsSectionState extends State<_SharedRatingsSection> {
  // Subscribed once — a StreamBuilder given a fresh stream on every build
  // would re-subscribe (and flash empty) each time.
  late final Stream<List<PlaceRating>> _ratings = SharedBoardStore.instance
      .watchRatings(widget.board.id, widget.place.id);

  Future<void> _save(int? score, String notes) async {
    try {
      await SharedBoardStore.instance.setMyRating(
        widget.board.id,
        widget.place.id,
        score: score,
        notes: notes,
      );
    } catch (error) {
      debugPrint('PlaceDetailSheet: rating not saved: $error');
      if (!mounted) return;
      showError(context, 'save your rating');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<SharedBoard>>(
      valueListenable: SharedBoardStore.instance.boards,
      builder: (context, _, _) {
        // The source board is a snapshot from when the sheet opened; the
        // store's copy has the current members and names.
        final board =
            SharedBoardStore.instance.byIdOrNull(widget.board.id) ??
            widget.board;
        return StreamBuilder<List<PlaceRating>>(
          stream: _ratings,
          builder: (context, snapshot) =>
              _buildRatings(context, board, snapshot.data ?? const []),
        );
      },
    );
  }

  Widget _buildRatings(
    BuildContext context,
    SharedBoard board,
    List<PlaceRating> ratings,
  ) {
    final me = SharedBoardStore.instance.uid;
    PlaceRating? mine;
    final others = <PlaceRating>[];
    for (final rating in ratings) {
      if (rating.uid == me) {
        mine = rating;
      } else if (board.members.containsKey(rating.uid)) {
        // A removed member's rating lingers (they can't delete it any
        // more) — hide it.
        others.add(rating);
      }
    }
    final ownerRated = ratings.any((r) => r.uid == board.ownerId);
    final baked = widget.place.myScore;
    final bakedNotes = widget.place.myNotes.trim();
    if (!ownerRated &&
        me != board.ownerId &&
        (baked != null || bakedNotes.isNotEmpty)) {
      others.add(
        PlaceRating(
          uid: board.ownerId,
          placeId: widget.place.id,
          displayName: board.ownerName,
          // 0 = notes only, no score (never written — display only).
          score: baked ?? 0,
          notes: bakedNotes,
        ),
      );
    }
    String nameOf(PlaceRating r) {
      final live = board.memberNames[r.uid]?.trim();
      if (live != null && live.isNotEmpty) return live;
      if (r.displayName.trim().isNotEmpty) return r.displayName.trim();
      return r.uid == board.ownerId ? board.ownerName : 'Member';
    }

    others.sort((a, b) {
      if (a.uid == board.ownerId) return -1;
      if (b.uid == board.ownerId) return 1;
      return nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase());
    });

    final scores = [
      ?mine?.score,
      for (final r in others)
        if (r.score > 0) r.score,
    ];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Section(
      title: 'Ratings',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (scores.length >= 2) ...[
            Text(
              'Avg ${_formatAverage(scores)} · ${scores.length} ratings',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          const _SubLabel('Your rating'),
          const SizedBox(height: AppSpace.xs),
          _ScoreRow(
            value: mine?.score,
            onChanged: (score) => _save(score, mine?.notes ?? ''),
          ),
          const SizedBox(height: AppSpace.sm),
          _RemarkBox(
            text: mine?.notes ?? '',
            placeholder: 'Add a remark… / 加備註',
            noun: 'remark',
            hint: 'What did you think? Tips, dishes, prices…',
            // Every rating doc needs a score (firestore.rules validRating).
            enabled: mine != null,
            disabledHint: 'Rate first / 先評分',
            disabledSemantics: 'Rate with the stars above to add a remark',
            onSave: (notes) => _save(mine?.score, notes),
          ),
          const SizedBox(height: AppSpace.lg),
          if (others.isEmpty)
            Text(
              'No one else has rated this yet',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else
            for (final rating in others)
              _MemberRatingTile(
                rating: rating,
                name: nameOf(rating),
                isOwner: rating.uid == board.ownerId,
              ),
        ],
      ),
    );
  }

  static String _formatAverage(List<int> scores) {
    final avg = scores.reduce((a, b) => a + b) / scores.length;
    final rounded = (avg * 10).round() / 10;
    return rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
  }
}

/// One other member's rating, read-only: avatar (photo or initial), name,
/// an "Owner" tag for the board owner, their score and remark.
class _MemberRatingTile extends StatelessWidget {
  const _MemberRatingTile({
    required this.rating,
    required this.name,
    required this.isOwner,
  });

  final PlaceRating rating;
  final String name;
  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UserAvatar(photoUrl: rating.photoUrl, name: name, radius: 16),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (isOwner)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm - 2,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(AppSpace.xs + 2),
                        ),
                        child: Text(
                          'Owner',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    if (rating.score > 0)
                      ScoreBadge(
                        score: rating.score,
                        semanticsLabel: '$name rated ${rating.score} out of 10',
                      ),
                  ],
                ),
                if (rating.notes.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    rating.notes,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "My review" section: a [_ScoreRow] (saves immediately on every change),
/// then two labelled note areas — "Summary", the single remark box
/// ([_RemarkBox]), and "Visit notes", the dated log ([_VisitNotes]).
///
/// Live via [_LivePlace] — the `place` this widget is built with goes stale
/// the moment a review is saved.
class _MyReviewSection extends StatelessWidget {
  const _MyReviewSection({required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) {
    return _LivePlace(
      place: place,
      builder: (context, current) {
        final messenger = ScaffoldMessenger.of(context);
        Future<void> saveReview({int? score, required String notes}) =>
            _saveOrWarn(
              messenger,
              () => PlaceStore.instance.updateReview(
                current.id,
                score: score,
                notes: notes,
              ),
            );
        return _Section(
          title: 'My review',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ScoreRow(
                value: current.myScore,
                onChanged: (score) =>
                    saveReview(score: score, notes: current.myNotes),
              ),
              const SizedBox(height: AppSpace.md),
              const _SubLabel('Summary / 總結'),
              const SizedBox(height: AppSpace.sm),
              _RemarkBox(
                text: current.myNotes,
                placeholder: 'Add a summary… / 加總結',
                noun: 'summary',
                hint: 'Overall: what did you think? Tips, dishes, prices…',
                onSave: (notes) =>
                    saveReview(score: current.myScore, notes: notes),
              ),
              const SizedBox(height: AppSpace.lg),
              const _SubLabel('Visit notes / 到訪筆記'),
              _VisitNotes(place: current),
            ],
          ),
        );
      },
    );
  }
}

/// [ScoreStars] plus, once a score is set, a small "Clear" button — tapping
/// the current half-star also clears it, but that's not discoverable.
class _ScoreRow extends StatelessWidget {
  const _ScoreRow({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    // A Wrap, not a Row: five 48dp stars + the "n/10" label already fill a
    // narrow phone, so "Clear" drops below rather than overflowing.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ScoreStars(value: value, onChanged: onChanged),
        if (value != null)
          TextButton(
            onPressed: () => onChanged(null),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Clear', semanticsLabel: 'Clear score'),
          ),
      ],
    );
  }
}

/// Dated "visit notes" under the Summary box — a running log the user can
/// keep adding to (e.g. "2nd visit: …"), newest first. Only ever built by
/// [_MyReviewSection], which itself is never built in shared-board mode
/// (see `_sheetBody`) — so this needs no `editable` flag of its own.
class _VisitNotes extends StatelessWidget {
  const _VisitNotes({required this.place});

  final Place place;

  static const _addLabel = 'Add a visit note / 加到訪筆記';

  @override
  Widget build(BuildContext context) {
    final notes = [...place.extraNotes]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final note in notes) ...[
          const SizedBox(height: AppSpace.sm),
          _VisitNoteTile(place: place, note: note),
        ],
        const SizedBox(height: AppSpace.xs),
        TextButton.icon(
          onPressed: () => _add(context),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
            minimumSize: const Size(48, 48),
            alignment: Alignment.centerLeft,
          ),
          icon: const Icon(Icons.add, size: 18),
          label: const Text(_addLabel),
        ),
      ],
    );
  }

  Future<void> _add(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<_TextResult>(
      context: context,
      builder: (_) => const _TextDialog(
        title: _addLabel,
        hint: 'e.g. "2nd visit: tried the…"',
      ),
    );
    // The dialog already popped itself — no BuildContext use after this.
    if (result == null) return;
    await _saveOrWarn(
      messenger,
      () => PlaceStore.instance.addNote(place.id, result.text),
    );
  }
}

/// One entry in [_VisitNotes]: date + text, tap to edit (or delete, via
/// [_TextDialog]'s Delete action), swipe to delete directly — both paths
/// raise an UNDO snackbar on this sheet's own messenger.
class _VisitNoteTile extends StatelessWidget {
  const _VisitNoteTile({required this.place, required this.note});

  final Place place;
  final PlaceNote note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Dismissible(
      key: ValueKey(note.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: AppRadius.smAll,
        ),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      onDismissed: (_) => _delete(ScaffoldMessenger.of(context)),
      child: Semantics(
        button: true,
        label:
            'Visit note from ${_formatDate(note.createdAt)}: ${note.text}. '
            'Tap to edit.',
        child: InkWell(
          onTap: () => _edit(context),
          borderRadius: AppRadius.smAll,
          child: ExcludeSemantics(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: AppRadius.smAll,
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _formatDate(note.createdAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    note.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<_TextResult>(
      context: context,
      builder: (_) => _TextDialog(
        title: 'Edit visit note / 編輯到訪筆記',
        hint: 'e.g. "2nd visit: tried the…"',
        initialText: note.text,
        showDelete: true,
      ),
    );
    // The dialog already popped itself — no BuildContext use after this,
    // only the messenger grabbed before the await (same as _ActionRow._move).
    if (result == null) return;
    if (result.delete) {
      await _delete(messenger);
      return;
    }
    await _saveOrWarn(
      messenger,
      () => PlaceStore.instance.editNote(place.id, note.id, result.text),
    );
  }

  Future<void> _delete(ScaffoldMessengerState messenger) async {
    var deleted = false;
    await _saveOrWarn(messenger, () async {
      deleted = await PlaceStore.instance.deleteNote(place.id, note.id) != null;
    });
    if (!deleted) return;
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Note deleted'),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () => _saveOrWarn(
            messenger,
            () => PlaceStore.instance.restoreNote(place.id, note),
          ),
        ),
      ),
    );
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatDate(DateTime createdAt) {
    final local = createdAt.toLocal();
    return '${local.day} ${_months[local.month - 1]} ${local.year}';
  }
}

/// The note field under a score picker — "My review"'s Summary and a shared
/// board's "Your rating" remark. Edited inline (no dialog): [onSave] gets
/// the trimmed text when the keyboard's Done is tapped or the field loses
/// focus, and only if it changed. When not [enabled], shows [disabledHint]
/// (pointing up at the stars) and ignores taps.
class _RemarkBox extends StatefulWidget {
  const _RemarkBox({
    required this.text,
    required this.onSave,
    required this.placeholder,
    required this.noun,
    required this.hint,
    this.enabled = true,
    this.disabledHint,
    this.disabledSemantics,
  });

  final String text;
  final Future<void> Function(String notes) onSave;

  /// Shown in the field while [text] is empty.
  final String placeholder;

  /// Screen-reader noun: "Add a [noun]" / "Edit [noun]".
  final String noun;

  /// Longer prompt, read out by screen readers after the label.
  final String hint;
  final bool enabled;
  final String? disabledHint;
  final String? disabledSemantics;

  @override
  State<_RemarkBox> createState() => _RemarkBoxState();
}

class _RemarkBoxState extends State<_RemarkBox> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.text,
  );
  final FocusNode _focus = FocusNode();
  Timer? _liftTimer;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(_RemarkBox old) {
    super.didUpdateWidget(old);
    // Follow saved text coming back from the store, but never while the
    // user is typing.
    if (!_focus.hasFocus && widget.text != _controller.text.trim()) {
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _liftTimer?.cancel();
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    _liftTimer?.cancel();
    if (_focus.hasFocus) {
      // The sheet ignores the keyboard; lift the field above it once it is up.
      _liftTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && _focus.hasFocus) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.2,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
    } else {
      _commit();
    }
  }

  void _commit() {
    final text = _controller.text.trim();
    if (_controller.text != text) _controller.text = text;
    if (text == widget.text.trim()) return;
    widget.onSave(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = widget.enabled;
    return Semantics(
      hint: enabled ? widget.hint : null,
      label: !enabled
          ? (widget.disabledSemantics ?? widget.disabledHint ?? widget.noun)
          : widget.text.isEmpty
          ? 'Add a ${widget.noun}'
          : 'Edit ${widget.noun}',
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        enabled: enabled,
        minLines: 2,
        maxLines: 6,
        maxLength: 1000,
        buildCounter:
            (_, {required currentLength, required isFocused, maxLength}) =>
                null,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _focus.unfocus(),
        onTapOutside: (_) => _focus.unfocus(),
        style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
        decoration: InputDecoration(
          hintText: enabled ? widget.placeholder : (widget.disabledHint ?? ''),
          hintStyle: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
          prefixIcon: enabled ? null : const Icon(Icons.arrow_upward, size: 18),
          suffixIcon: enabled
              ? Icon(
                  widget.text.isEmpty ? Icons.edit_note : Icons.edit_outlined,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                )
              : null,
        ),
      ),
    );
  }
}

/// Pop value for [_TextDialog]: [text] (trimmed) on Save, or [delete] when
/// the Delete action was tapped. Cancel/dismiss pops `null` instead.
class _TextResult {
  const _TextResult.save(this.text) : delete = false;
  const _TextResult.delete() : text = '', delete = true;

  final String text;
  final bool delete;
}

/// Multiline text editor dialog — the Summary / remark box and the visit
/// notes. Pops a [_TextResult] on Save (or Delete, when [showDelete]), or
/// `null` on Cancel/dismiss; the caller decides what to persist.
///
/// Owns its controller: disposing it as soon as `showDialog` returned
/// crashed, because the exit animation still rebuilds the TextField.
class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.hint,
    this.initialText = '',
    this.showDelete = false,
  });

  final String title;
  final String hint;
  final String initialText;
  final bool showDelete;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final controller = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: controller,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: 1000,
        decoration: InputDecoration(hintText: widget.hint),
      ),
      actions: [
        if (widget.showDelete)
          TextButton(
            onPressed: () => Navigator.pop(context, const _TextResult.delete()),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, _TextResult.save(controller.text.trim())),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// [builder] with the current [place] — live from [PlaceStore] for the
/// user's own place (details arrive in the background), the given copy as
/// is for a [shared]-board place (never reads PlaceStore, see
/// [PlaceDetailSource]).
Widget _liveOrShared(
  Place place,
  bool shared,
  Widget Function(BuildContext context, Place current) builder,
) => shared
    ? Builder(builder: (context) => builder(context, place))
    : _LivePlace(place: place, builder: builder);

/// "Location unconfirmed — tap to fix" under the title while the place's
/// pin is a stand-in ([Place.locationConfirmed] false). On the user's own
/// place, tapping opens [FixLocationDialog] (address search, or the map
/// centre when [currentMapCenter] is given) and saves the pick via
/// [PlaceStore.setLocation]; live, so it disappears once fixed. A
/// shared-board copy only says it's unconfirmed (read-only, see
/// [PlaceDetailSource]).
class _UnconfirmedLocation extends StatelessWidget {
  const _UnconfirmedLocation({
    required this.place,
    required this.shared,
    this.currentMapCenter,
  });

  final Place place;
  final bool shared;
  final LatLng Function()? currentMapCenter;

  @override
  Widget build(BuildContext context) {
    return _liveOrShared(place, shared, (context, current) {
      if (current.locationConfirmed) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.sm),
        child: shared
            ? const LocationUnconfirmedBadge(fixable: false)
            : LocationUnconfirmedBadge(
                onTap: () => _fixLocation(context, current, currentMapCenter),
              ),
      );
    });
  }
}

/// [PlaceDetails.nativeName] under the title, when the enricher found one.
class _NativeName extends StatelessWidget {
  const _NativeName({required this.place, required this.shared});

  final Place place;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    return _liveOrShared(place, shared, (context, current) {
      final native = current.details?.nativeName;
      if (native == null || native == current.name.trim()) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          native,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    });
  }
}

/// "Details": the AI-filled [Place.details] — price level (¥¥ / $$
/// by country), opening hours, must-try chips and tag chips — with a small
/// "✨ AI" marker. On the user's own place there's a "Refresh details"
/// action (re-runs [PlaceEnricher.refresh]); a shared-board copy shows the
/// copied details read-only and hides the section when there are none.
class _DetailsSection extends StatefulWidget {
  const _DetailsSection({required this.place, required this.shared});

  final Place place;
  final bool shared;

  @override
  State<_DetailsSection> createState() => _DetailsSectionState();
}

class _DetailsSectionState extends State<_DetailsSection> {
  bool _refreshing = false;

  static const _priceLabels = ['Cheap', 'Moderate', 'Pricey', 'Splurge'];

  Future<void> _refresh(Place current) async {
    setState(() => _refreshing = true);
    try {
      await PlaceEnricher.instance.refresh(current);
    } catch (e) {
      if (mounted) {
        showError(context, 'refresh details');
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _liveOrShared(widget.place, widget.shared, (context, current) {
      final details = current.details;
      final canRefresh = !widget.shared && PlaceEnricher.instance.isConfigured;
      if ((details == null || details.isEmpty) && !canRefresh) {
        return const SizedBox.shrink();
      }
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      return _Section(
        title: 'Details',
        titleTrailing: Semantics(
          label: 'AI generated',
          child: ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.sm - 2,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                borderRadius: AppRadius.smAll,
              ),
              child: Text(
                '✨ AI',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (canRefresh)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _refreshing ? null : () => _refresh(current),
                  icon: _refreshing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh details'),
                ),
              ),
            if (details == null || details.isEmpty)
              Text(
                details == null
                    ? 'Not filled in yet / 尚未填寫'
                    : 'Nothing found / 沒有資料',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else ...[
              if (details.priceLevel case final level?)
                _InfoRow(
                  icon: Icons.payments_outlined,
                  text:
                      '${priceSymbolFor(level, current.countryCode)} · '
                      '${_priceLabels[level - 1]}',
                ),
              if (details.openingHours case final hours?)
                _InfoRow(icon: Icons.schedule, text: hours),
              if (details.mustTry.isNotEmpty) ...[
                const SizedBox(height: AppSpace.sm),
                const _SubLabel('Must try / 必試'),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    for (final item in details.mustTry)
                      _Pill(color: scheme.primary, label: item),
                  ],
                ),
              ],
              if (details.tags.isNotEmpty) ...[
                const SizedBox(height: AppSpace.md),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    for (final tag in details.tags)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.sm,
                          vertical: AppSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: scheme.outlineVariant),
                          borderRadius: AppRadius.smAll,
                        ),
                        child: Text(
                          '#$tag',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      );
    });
  }
}

/// Whether [text] is mostly CJK (Han, kana, Hangul) — then the caption's
/// useful translation is English, otherwise Chinese.
bool _looksCjk(String text) {
  var cjk = 0;
  var letters = 0;
  for (final rune in text.runes) {
    final isCjk =
        (rune >= 0x3040 && rune <= 0x30FF) || // kana
        (rune >= 0x3400 && rune <= 0x9FFF) || // Han
        (rune >= 0xAC00 && rune <= 0xD7AF); // Hangul
    if (isCjk) {
      cjk++;
      letters++;
    } else if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A)) {
      letters++;
    }
  }
  return letters > 0 && cjk * 3 >= letters;
}

/// "Original caption / 原文" box with a "Translate caption / 翻譯" toggle
/// when [PlaceDetails] has a translation in the other language — English
/// for a CJK caption, Traditional Chinese otherwise.
class _OriginalCaption extends StatefulWidget {
  const _OriginalCaption({required this.place, required this.shared});

  final Place place;
  final bool shared;

  @override
  State<_OriginalCaption> createState() => _OriginalCaptionState();
}

class _OriginalCaptionState extends State<_OriginalCaption> {
  bool _translated = false;

  @override
  Widget build(BuildContext context) {
    return _liveOrShared(widget.place, widget.shared, (context, current) {
      final caption = current.originalCaption;
      final details = current.details;
      final translation = details == null || caption.trim().isEmpty
          ? null
          : (_looksCjk(caption) ? details.captionEn : details.captionZh);
      final showTranslation = _translated && translation != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpace.md),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: AppRadius.smAll,
            ),
            child: Text(
              showTranslation ? translation : caption,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                height: 1.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (translation != null)
            TextButton.icon(
              onPressed: () => setState(() => _translated = !_translated),
              icon: const Icon(Icons.translate, size: 16),
              label: Text(
                showTranslation
                    ? 'Show original / 顯示原文'
                    : 'Translate caption / 翻譯',
              ),
            ),
        ],
      );
    });
  }
}

/// One collapsible block of the place page ("About", "Details", "My
/// review", "Original caption"): a ≥48dp header row with a chevron, and the
/// [child] built only while open — so the sheet stays short by default and
/// collapsed sections cost nothing to lay out. [titleTrailing] sits right
/// after the title (e.g. the "✨ AI" marker).
class _Section extends StatefulWidget {
  const _Section({
    required this.title,
    required this.child,
    this.titleTrailing,
    this.initiallyExpanded = false,
  });

  final String title;
  final Widget? titleTrailing;
  final Widget child;
  final bool initiallyExpanded;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.titleTrailing case final trailing?) ...[
                    const SizedBox(width: AppSpace.sm),
                    trailing,
                  ],
                  const Spacer(),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(
                      Icons.keyboard_arrow_down,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: widget.child,
          ),
      ],
    );
  }
}

/// Small heading inside a section ("Summary", "Visit notes", "Your
/// rating") — sentence case.
class _SubLabel extends StatelessWidget {
  const _SubLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
