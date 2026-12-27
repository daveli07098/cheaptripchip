import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Hint for [PlaceSearchPill] — the search only matches saved places (see
/// [placeMatches]), so it says exactly that.
const String kPlaceSearchHint = 'Search your places';

/// Height of the pill at the default text scale.
const double kPlaceSearchPillHeight = 52;

/// Tooltip (and screen-reader name) of the pill's ✨ "Ask" button.
const String kAskTooltip = 'Ask your places';

/// Full-width search pill shared by the map and the Saved tab: a leading
/// search icon, a free-text field, an "Ask" ✨ button and a clear ✕ once
/// there's text, a trailing filter icon (opens the Filters drawer; carries a
/// small dot while any filter is active) and an optional [trailing] (the
/// map's account button). ✨ sends the text to
/// "Ask your places" ([onAsk]); a spinner replaces it while [asking].
class PlaceSearchPill extends StatelessWidget {
  const PlaceSearchPill({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onOpenFilters,
    this.activeFilters = 0,
    this.onSubmitted,
    this.onAsk,
    this.asking = false,
    this.trailing,
    this.elevation = 3,
  });

  /// Its text is the query (see [PlaceFilterController.search]).
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onOpenFilters;

  /// Chip filters on; > 0 shows a dot on the filter button.
  final int activeFilters;
  final ValueChanged<String>? onSubmitted;

  /// Ask the current text as a question; null hides the ✨ button.
  final VoidCallback? onAsk;
  final bool asking;
  final Widget? trailing;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: elevation,
      // Outline keeps the pill's edge visible in dark mode, where a black
      // drop shadow disappears against the map.
      shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
      // At least 52 tall, but free to grow: a fixed height clipped the
      // field's text at large text scales.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kPlaceSearchPillHeight),
        child: Row(
          children: [
            const Padding(
              padding: EdgeInsetsDirectional.only(
                start: AppSpace.lg,
                end: AppSpace.sm,
              ),
              child: ExcludeSemantics(child: Icon(Icons.search)),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.search,
                onSubmitted: onSubmitted,
                decoration: const InputDecoration(
                  hintText: kPlaceSearchHint,
                  // The pill is the field's background; the theme's filled
                  // input style would draw a second pill inside it.
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  // Not `isCollapsed` (no room to grow); the field sizes
                  // to its text plus this padding.
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: AppSpace.md),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final onAsk = this.onAsk;
                if (asking) {
                  return const Padding(
                    padding: EdgeInsets.all(AppSpace.lg),
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: 'Asking your places',
                      ),
                    ),
                  );
                }
                if (value.text.trim().isEmpty) return const SizedBox.shrink();
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onAsk != null)
                      IconButton(
                        icon: Icon(Icons.auto_awesome, color: scheme.primary),
                        tooltip: kAskTooltip,
                        onPressed: onAsk,
                      ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Clear search',
                      onPressed: controller.clear,
                    ),
                  ],
                );
              },
            ),
            IconButton(
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.tune),
                  if (activeFilters > 0)
                    Positioned(
                      top: -1,
                      right: -1,
                      child: Container(
                        key: const ValueKey('filter-active-dot'),
                        width: AppSpace.sm,
                        height: AppSpace.sm,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.surface),
                        ),
                      ),
                    ),
                ],
              ),
              tooltip: 'Filters',
              onPressed: onOpenFilters,
            ),
            if (trailing case final trailing?) ...[
              const SizedBox(width: AppSpace.xs),
              trailing,
            ],
            const SizedBox(width: AppSpace.xs),
          ],
        ),
      ),
    );
  }
}
