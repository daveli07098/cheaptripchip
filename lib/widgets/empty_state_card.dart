import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The one empty-state layout, shared by All places, Folders and the map's
/// place list: an icon, a title, an explanation and the primary actions (wrapping
/// onto a second line on a narrow phone).
class EmptyStateCard extends StatelessWidget {
  const EmptyStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.actions = const [],
    this.padding = const EdgeInsets.all(AppSpace.xxl),
  });

  final IconData icon;
  final String title;
  final String body;

  /// Buttons, e.g. "Add a place" / "Import a trip" / "Create your first
  /// folder". Empty for a purely informational state such as "No matches".
  final List<Widget> actions;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurfaceVariant = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 48,
              color: onSurfaceVariant.withValues(alpha: 0.4),
            ),
            const SizedBox(height: AppSpace.md),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              body,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: onSurfaceVariant,
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: AppSpace.xl),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpace.md,
                runSpacing: AppSpace.sm,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Body copy shared by the empty states: the map, All places and Folders are
/// views of one set of places, so an empty list means an empty map and vice
/// versa.
const kSameFindsExplainer =
    'The map, All places and Folders are views of the same places — '
    'add one and it shows up in all of them.';
