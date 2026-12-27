import 'package:flutter/material.dart';

import '../data/map_filter.dart';
import '../models/place.dart';
import '../theme/app_theme.dart';
import 'accessible_emoji.dart';
import 'location_fix.dart';
import 'place_photo.dart';

/// Thumbnail size and minimum row height per density.
enum PlaceCardDensity {
  /// Feed, boards, preview card: 56 px thumbnail, ≥72 px row.
  regular(thumb: 56, minHeight: 72, verticalPadding: AppSpace.sm + 2),

  /// The map's draggable list sheet: 48 px thumbnail, ≥64 px row.
  compact(thumb: 48, minHeight: 64, verticalPadding: AppSpace.sm);

  const PlaceCardDensity({
    required this.thumb,
    required this.minHeight,
    required this.verticalPadding,
  });

  final double thumb;
  final double minHeight;
  final double verticalPadding;
}

/// The one place row used everywhere a [Place] is listed (feed, boards,
/// map sheet, map preview): thumbnail (photo, else the marker emoji on its
/// category tint) with a category badge, the name, and a single meta line
/// "area · ★ rating · folder".
///
/// Every row renders exactly two text lines whatever the data, so a list of
/// cards has a uniform row height — the map sheet's lazy list relies on that
/// to scroll an unbuilt row into view by index.
///
/// The row is transparent (no card chrome); wrap it in a [Card] or place it
/// on a surface. [selected] tints the row (e.g. the map's highlighted pin);
/// [selectionMode] adds a leading check circle reflecting [selected].
class PlaceCard extends StatelessWidget {
  const PlaceCard({
    super.key,
    required this.place,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.folderLabel,
    this.folderIsInbox = false,
    this.selectionMode = false,
    this.selected = false,
    this.density = PlaceCardDensity.regular,
    this.onShowOnMap,
  });

  final Place place;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// End-of-row widget; defaults to a chevron (or a "Show on map" button
  /// when [onShowOnMap] is set). Pass `SizedBox.shrink()` for none.
  final Widget? trailing;

  /// The folder (board) tag at the end of the meta line; hidden when null.
  final String? folderLabel;

  /// Styles the folder tag as the Inbox (blue, 📥).
  final bool folderIsInbox;

  final bool selectionMode;
  final bool selected;
  final PlaceCardDensity density;

  /// Shorthand for a trailing "Show on map" button (ignored when
  /// [trailing] is given).
  final VoidCallback? onShowOnMap;

  /// "Shibuya" (district), else the city, else the category label — never
  /// empty, so the meta line always takes its line.
  static String areaOf(Place place) {
    if (place.district.isNotEmpty) return place.district;
    if (place.city.isNotEmpty) return place.city;
    return place.category.labelEn;
  }

  /// The row's accessible name: name, kind, area, rating, folder, state.
  static String semanticsLabelOf(
    Place place, {
    String? folderLabel,
    bool folderIsInbox = false,
  }) {
    final parts = <String>[
      place.name,
      placeMarkerLabel(place),
      areaOf(place),
      if (place.hasRating) 'rated ${place.rating!.toStringAsFixed(1)}',
      if (folderLabel != null)
        folderIsInbox ? 'in $folderLabel' : 'in folder $folderLabel',
      if (!place.locationConfirmed) kLocationUnconfirmedLabel,
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trailing =
        this.trailing ??
        (onShowOnMap != null
            ? IconButton(
                tooltip: 'Show on map',
                onPressed: onShowOnMap,
                icon: const Icon(Icons.map_outlined, size: 20),
                color: scheme.onSurfaceVariant,
                // A full 48×48 target even without the app theme (or on a
                // compact desktop density).
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  visualDensity: VisualDensity.standard,
                ),
              )
            : ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ));

    return Material(
      color: selected ? scheme.primaryContainer : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: density.minHeight),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: density.verticalPadding,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: semanticsLabelOf(
                      place,
                      folderLabel: folderLabel,
                      folderIsInbox: folderIsInbox,
                    ),
                    selected: selectionMode ? selected : null,
                    // The label above says it all; the glyphs and texts
                    // below would only repeat it.
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          if (selectionMode) ...[
                            _CheckCircle(checked: selected),
                            const SizedBox(width: AppSpace.md),
                          ],
                          _Thumb(place: place, size: density.thumb),
                          const SizedBox(width: AppSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  place.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                _MetaLine(
                                  place: place,
                                  folderLabel: folderLabel,
                                  folderIsInbox: folderIsInbox,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Shibuya · ★ 4.6 · [folder]" on one line; an unconfirmed location leads
/// with a warning icon (the place page fixes it).
class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.place,
    required this.folderLabel,
    required this.folderIsInbox,
  });

  final Place place;
  final String? folderLabel;
  final bool folderIsInbox;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Row(
      children: [
        if (!place.locationConfirmed) ...[
          Tooltip(
            message: kLocationUnconfirmedLabel,
            child: Icon(Icons.wrong_location, size: 16, color: scheme.error),
          ),
          const SizedBox(width: AppSpace.xs),
        ],
        Flexible(
          child: Text(
            PlaceCard.areaOf(place),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (place.hasRating) ...[
          Text(' · ', style: style),
          Text(
            '★ ${place.rating!.toStringAsFixed(1)}',
            maxLines: 1,
            style: style?.copyWith(
              color: colors.rating,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (folderLabel case final label?) ...[
          const SizedBox(width: AppSpace.sm),
          Flexible(
            child: _FolderTag(label: label, inbox: folderIsInbox),
          ),
        ],
      ],
    );
  }
}

class _FolderTag extends StatelessWidget {
  const _FolderTag({required this.label, required this.inbox});

  final String label;
  final bool inbox;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final foreground = inbox ? colors.inbox : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 2),
      decoration: BoxDecoration(
        color: inbox ? colors.inboxContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (inbox) ...[
            const AccessibleEmoji(emoji: '📥', label: 'Inbox', fontSize: 12),
            const SizedBox(width: AppSpace.xs),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Photo (else marker emoji on the category tint) with the category emoji
/// in a small badge at the bottom-right corner.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.place, required this.size});

  final Place place;
  final double size;

  static const double _badge = 22;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = AppTheme.categoryColor(place.category, theme.brightness);
    final emojiTile = ColoredBox(
      color: color.withValues(alpha: 0.18),
      child: Center(
        // Same marker emoji as the map pin (🍜 for a ramen place).
        child: AccessibleEmoji(
          emoji: placeMarkerEmoji(place),
          label: placeMarkerLabel(place),
          fontSize: size * 0.46,
          height: 1,
        ),
      ),
    );

    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm + 2),
              child: PlacePhoto(
                place: place,
                cacheWidth: (size * 3).round(),
                fallback: emojiTile,
              ),
            ),
          ),
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              width: _badge,
              height: _badge,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: AccessibleEmoji(
                emoji: place.category.emoji,
                label: place.category.labelEn,
                fontSize: 12,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckCircle extends StatelessWidget {
  const _CheckCircle({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: checked ? scheme.primary : Colors.transparent,
        border: Border.all(
          color: checked ? scheme.primary : scheme.outlineVariant,
          width: 2,
        ),
      ),
      child: checked
          ? Icon(Icons.check, size: 16, color: scheme.onPrimary)
          : null,
    );
  }
}
