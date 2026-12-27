import 'package:flutter/material.dart';

import '../data/map_filter.dart';
import '../data/place_filter_controller.dart';
import '../models/place.dart';
import '../services/area_resolver.dart';
import '../theme/tokens.dart';
import 'accessible_emoji.dart';
import 'place_search_pill.dart' show kAskTooltip;

/// The active filters as removable chips — "❤️ Favourites · 3 ✕",
/// "🍜 Ramen · 5 ✕", "🇭🇰 Mong Kok, Hong Kong · 2 ✕", one per picked board
/// — plus "Clear all" once two or more are on. Shown under the search pill
/// on both the map and the Saved tab. Counts are over ALL places, same as
/// the drawer (see [MapPlaceIndex.counts]), so they stay stable while the
/// user types. Renders nothing when no filter is active.
class ActiveFilterChips extends StatelessWidget {
  const ActiveFilterChips({
    super.key,
    required this.filters,
    required this.index,
    required this.boardIndex,
    this.padding = EdgeInsets.zero,
  });

  final PlaceFilterController filters;
  final MapPlaceIndex index;
  final BoardIndex boardIndex;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final chips = _activeChips(filters, index, boardIndex);
    if (chips.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: padding,
        child: Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.xs,
          children: chips,
        ),
      ),
    );
  }
}

/// The map's one chip row (horizontal scroll): the always-visible "✨ Ask"
/// chip, then the active filters (removable, same chips as
/// [ActiveFilterChips]) and finally quick category chips for the categories
/// not already filtered on. Replaces the stacked Ask / active-filter
/// overlays under the search bar.
class MapChipRow extends StatelessWidget {
  const MapChipRow({
    super.key,
    required this.filters,
    required this.index,
    required this.boardIndex,
    required this.onAsk,
    this.padding = EdgeInsets.zero,
  });

  final PlaceFilterController filters;
  final MapPlaceIndex index;
  final BoardIndex boardIndex;

  /// "✨ Ask" tapped: asks the typed question, or focuses the search field
  /// (showing the suggestions) when it is empty.
  final VoidCallback onAsk;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final active = _activeChips(filters, index, boardIndex);
    final picked = filters.filter.category;
    return SizedBox(
      height: kChipSlotHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: padding,
        children: [
          _ActionPill(
            emoji: '✨',
            emojiLabel: 'Sparkle',
            label: 'Ask',
            semanticsLabel: kAskTooltip,
            inverse: true,
            onTap: onAsk,
          ),
          for (final chip in active)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpace.sm),
              child: chip,
            ),
          for (final category in PlaceCategory.values)
            if (category != picked)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: AppSpace.sm),
                child: _ActionPill(
                  emoji: category.emoji,
                  emojiLabel: category.labelEn,
                  label: category.labelEn,
                  semanticsLabel: 'Filter by ${category.labelEn}',
                  onTap: () => filters.setCategory(category),
                ),
              ),
        ],
      ),
    );
  }
}

/// Hit-area height of a chip (visual pill is [_chipHeight]).
const double kChipSlotHeight = 48;
const double _chipHeight = 36;

/// The filters that are on, as removable chips (plus "Clear all" from two).
List<Widget> _activeChips(
  PlaceFilterController filters,
  MapPlaceIndex index,
  BoardIndex boardIndex,
) {
  final filter = filters.filter;
  if (!filter.hasActiveFilters) return const [];
  final category = filter.category;
  final type = filter.restaurantType;
  final city = filter.city;
  final areas = index.areas;
  return [
    if (filter.favoritesOnly)
      _FilterChip(
        leading: const AccessibleEmoji(emoji: '❤️', label: 'Favourites'),
        label: 'Favourites · ${index.favoriteCount}',
        clearLabel: 'Clear favourites filter',
        onClear: () => filters.setFavoritesOnly(false),
      ),
    if (category != null)
      _FilterChip(
        leading: AccessibleEmoji(
          emoji: type?.emoji ?? category.emoji,
          label: type?.labelEn ?? category.labelEn,
        ),
        label:
            '${type?.labelEn ?? category.labelEn} · '
            '${type != null ? (index.restaurantTypeCounts[type] ?? 0) : (index.counts[category] ?? 0)}',
        clearLabel: 'Clear category filter',
        onClear: () => filters.setCategory(null),
      ),
    if (city != null)
      _FilterChip(
        leading: AreaFlag(countryCode: areas.countryCodeOf(city), size: 14),
        label:
            '${_areaLabel(city, filter.district)} · '
            '${areas.countOf(city, filter.district)}',
        clearLabel: 'Clear area filter',
        onClear: () => filters.setArea(null, null),
      ),
    for (final key in filter.boards)
      if (boardIndex.byKey(key) case final board?)
        _FilterChip(
          leading: AccessibleEmoji(emoji: board.emoji, label: 'Folder'),
          label: '${board.name} · ${boardIndex.countOf(key)}',
          clearLabel: 'Clear folder filter ${board.name}',
          onClear: () => filters.removeBoard(key),
        ),
    if (filter.activeCount >= 2) _ClearAllChip(onClear: filters.clearFilters),
  ];
}

String _areaLabel(String city, String? district) => city.isEmpty
    ? 'Unknown area'
    : (district == null ? city : '$district, $city');

/// One active filter: [leading] glyph + "[label]" (the caller includes the
/// count) + a ✕ with a 48dp hit area that clears just this filter.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.leading,
    required this.label,
    required this.clearLabel,
    required this.onClear,
  });

  final Widget leading;
  final String label;

  /// Screen-reader name of the ✕, e.g. "Clear area filter".
  final String clearLabel;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: kChipSlotHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Material(
            color: scheme.primaryContainer,
            shape: StadiumBorder(side: BorderSide(color: scheme.primary)),
            child: SizedBox(
              height: _chipHeight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: AppSpace.md),
                  leading,
                  const SizedBox(width: AppSpace.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  // Room for the ✕ overlay below.
                  const SizedBox(width: kChipSlotHeight - AppSpace.sm),
                ],
              ),
            ),
          ),
          // The ✕ spans the full 48dp slot, taller than the 36dp pill.
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: kChipSlotHeight,
            child: Semantics(
              button: true,
              label: clearLabel,
              child: InkWell(
                onTap: onClear,
                customBorder: const CircleBorder(),
                child: Center(
                  child: Icon(
                    Icons.close,
                    size: 16,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Clear all" pill, same slot height as [_FilterChip].
class _ClearAllChip extends StatelessWidget {
  const _ClearAllChip({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: onClear,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, kChipSlotHeight),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        ),
        child: const Text('Clear all'),
      ),
    );
  }
}

/// A tappable pill: "✨ Ask" (inverse, the row's lead chip) or a quick
/// category chip. 36dp pill inside a 48dp hit area; the emoji is wrapped in
/// a [Semantics] label via [AccessibleEmoji] and the pill reads as one
/// button named [semanticsLabel].
class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.emoji,
    required this.emojiLabel,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.inverse = false,
  });

  final String emoji;
  final String emojiLabel;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;

  /// Filled with the inverse surface instead of an outlined surface pill.
  final bool inverse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = inverse ? scheme.onInverseSurface : scheme.onSurface;
    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: kChipSlotHeight,
          child: Center(
            child: Material(
              color: inverse ? scheme.inverseSurface : scheme.surface,
              elevation: inverse ? 0 : 1,
              shape: StadiumBorder(
                side: BorderSide(
                  color: inverse
                      ? scheme.inverseSurface
                      : scheme.outlineVariant,
                ),
              ),
              child: SizedBox(
                height: _chipHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AccessibleEmoji(emoji: emoji, label: emojiLabel),
                      const SizedBox(width: AppSpace.sm),
                      Text(
                        label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A flag for [countryCode] (an [AccessibleEmoji], per the emoji rule), or
/// a pin icon when the country is unknown.
class AreaFlag extends StatelessWidget {
  const AreaFlag({super.key, required this.countryCode, required this.size});

  final String countryCode;
  final double size;

  @override
  Widget build(BuildContext context) {
    final flag = flagEmoji(countryCode);
    if (flag.isEmpty) return Icon(Icons.place_outlined, size: size + 4);
    return AccessibleEmoji(
      emoji: flag,
      label: 'Country: $countryCode',
      fontSize: size,
    );
  }
}
