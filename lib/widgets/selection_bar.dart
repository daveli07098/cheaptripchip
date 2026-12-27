import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Bottom action bar for multi-select (Inbox, folder page):
/// "✕ Cancel · N selected · [secondary] · Move to…". Cancel and the
/// secondary action are icon buttons (with tooltips) so the bar fits a
/// 320dp phone at large text. Sits in the page's `bottomNavigationBar` slot
/// while selection mode is on.
class SelectionBar extends StatelessWidget {
  const SelectionBar({
    super.key,
    required this.count,
    required this.onCancel,
    this.onMove,
    this.secondaryLabel,
    this.secondaryIcon,
    this.onSecondary,
  });

  final int count;
  final VoidCallback onCancel;

  /// "Move to…"; hidden when null. Disabled while nothing is ticked.
  final VoidCallback? onMove;

  /// A second action, e.g. "Delete" (Inbox) or "Remove" (folder page);
  /// hidden when [onSecondary] is null. Disabled while nothing is ticked.
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final none = count == 0;
    final onBar = scheme.onInverseSurface;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        AppSpace.md,
        0,
        AppSpace.md,
        AppSpace.md,
      ),
      child: Material(
        color: scheme.inverseSurface,
        elevation: 3,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xs),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Cancel',
                onPressed: onCancel,
                color: onBar,
                icon: const Icon(Icons.close),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    '$count selected',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(color: onBar),
                  ),
                ),
              ),
              if (onSecondary != null)
                IconButton(
                  tooltip: secondaryLabel ?? 'Delete',
                  onPressed: none ? null : onSecondary,
                  color: onBar,
                  disabledColor: onBar.withValues(alpha: 0.38),
                  icon: Icon(secondaryIcon ?? Icons.delete_outline),
                ),
              if (onMove != null) ...[
                const SizedBox(width: AppSpace.xs),
                FilledButton.icon(
                  onPressed: none ? null : onMove,
                  icon: const Icon(Icons.drive_file_move_outline),
                  label: const Text('Move to…'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
