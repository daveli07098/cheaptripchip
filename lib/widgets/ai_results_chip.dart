import 'package:flutter/material.dart';

import '../data/place_filter_controller.dart';
import '../theme/tokens.dart';

/// The temporary "✨ AI results · N ✕" chip plus the answer's one-line
/// explanation, shown on the map and the Saved tab while
/// [PlaceFilterController.aiResult] is set. ✕ clears the results and the
/// question ([PlaceFilterController.clearAiResults]). Renders nothing
/// otherwise.
class AiResultsChip extends StatelessWidget {
  const AiResultsChip({
    super.key,
    required this.filters,
    this.padding = EdgeInsets.zero,
  });

  final PlaceFilterController filters;
  final EdgeInsetsGeometry padding;

  static const double _height = 48;

  @override
  Widget build(BuildContext context) {
    final result = filters.aiResult;
    if (result == null || !filters.filter.hasAiResults) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = result.placeIds.length;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: padding,
        child: Material(
          color: scheme.primaryContainer,
          shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: AppSpace.md),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 16,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: AppSpace.sm),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AI results · $count',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          result.explanation,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Clear AI results',
                  child: InkWell(
                    onTap: filters.clearAiResults,
                    child: const SizedBox.square(
                      dimension: _height,
                      child: Icon(Icons.close, size: 16),
                    ),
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
