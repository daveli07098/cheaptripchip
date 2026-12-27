import 'package:flutter/material.dart';

import '../data/map_filter.dart';
import '../models/board.dart';
import '../models/place.dart';
import '../theme/app_theme.dart';
import '../utils/folders.dart';
import '../utils/plural.dart';
import 'accessible_emoji.dart';
import 'place_photo.dart';

/// The pinned Inbox card at the top of Folders: "N new places to sort" with
/// a "Sort" button, or "All sorted" once everything is filed.
class InboxCard extends StatelessWidget {
  const InboxCard({super.key, required this.count, required this.onTap});

  /// Places in no folder.
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final subtitle = count == 0
        ? 'All sorted — nice!'
        : '${plural(count, 'new place')} to sort';
    return Semantics(
      button: true,
      label: 'Inbox, $subtitle',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: colors.inboxContainer,
        borderRadius: AppRadius.lgAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: colors.inbox,
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Icon(
                    Icons.inbox_outlined,
                    color: colors.onInbox,
                    size: 26,
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Inbox', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (count > 0)
                  FilledButton(
                    onPressed: onTap,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.inbox,
                      foregroundColor: colors.onInbox,
                    ),
                    child: const Text('Sort'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One folder in the Folders grid: a 2×2 cover of its first places, the
/// emoji + name, "N places" and, for shared folders, a badge.
class FolderTile extends StatelessWidget {
  const FolderTile({
    super.key,
    required this.board,
    required this.placesById,
    required this.onTap,
    this.sharedBadge,
    this.sharedCopies = false,
  });

  final Board board;

  /// Resolves the folder's place ids (see [folderCover]).
  final Map<String, Place> placesById;
  final VoidCallback onTap;

  /// "Shared · 3 people" / "Shared by Ann"; null for a personal folder.
  final String? sharedBadge;

  /// The places are a shared board's copies: covers use their photo URLs
  /// only, never the user's own photo store.
  final bool sharedCopies;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = folderPlaceIds(board).length;
    final countLabel = plural(count, 'place');
    return Semantics(
      button: true,
      label: ['Folder ${board.name}', countLabel, ?sharedBadge].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _FolderCover(
                    places: folderCover(board, placesById),
                    sharedCopies: sharedCopies,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  '${board.emoji} ${board.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (sharedBadge != null) ...[
                      Icon(
                        Icons.group_outlined,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: AppSpace.xs),
                    ],
                    Expanded(
                      child: Text(
                        sharedBadge == null
                            ? countLabel
                            : '$countLabel · shared',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 2×2 cover: each cell a place's photo, else its marker emoji on the
/// category tint; empty cells take a neutral surface.
class _FolderCover extends StatelessWidget {
  const _FolderCover({required this.places, required this.sharedCopies});

  final List<Place> places;
  final bool sharedCopies;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget cell(int i) {
      if (i >= places.length) {
        return ColoredBox(color: scheme.surfaceContainerHighest);
      }
      final place = places[i];
      final tint = AppTheme.categoryColor(
        place.category,
        Theme.of(context).brightness,
      );
      final fallback = ColoredBox(
        color: tint.withValues(alpha: 0.18),
        child: Center(
          child: AccessibleEmoji(
            emoji: placeMarkerEmoji(place),
            label: placeMarkerLabel(place),
            fontSize: 20,
            height: 1,
          ),
        ),
      );
      if (sharedCopies) {
        return place.photoUrls.isEmpty
            ? fallback
            : PlacePhoto.network(
                place.photoUrls.first,
                fallback: fallback,
                cacheWidth: 240,
              );
      }
      return PlacePhoto(place: place, fallback: fallback, cacheWidth: 240);
    }

    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: AppRadius.smAll,
        child: Column(
          children: [
            for (final row in const [0, 2]) ...[
              if (row > 0) const SizedBox(height: 2),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: SizedBox.expand(child: cell(row))),
                    const SizedBox(width: 2),
                    Expanded(child: SizedBox.expand(child: cell(row + 1))),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The grid's last tile: "New folder" (dashed in the design; an outlined
/// card here).
class NewFolderTile extends StatelessWidget {
  const NewFolderTile({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: 'New folder',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.mdAll,
          side: BorderSide(color: scheme.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: scheme.surfaceContainerHighest,
                  foregroundColor: scheme.onSurfaceVariant,
                  child: const Icon(Icons.add),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  'New folder',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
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
