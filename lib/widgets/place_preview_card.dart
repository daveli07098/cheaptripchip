import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/board_store.dart';
import '../data/map_filter.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import '../theme/tokens.dart';
import 'move_to_folder.dart';
import 'place_card.dart';
import 'score_stars.dart';
import 'show_snack.dart';

/// Roughly how tall [PlacePreviewCard] renders at the default text scale —
/// used to lift other floating map chrome (the attribution button) clear of
/// it. Not a layout constraint: the card still sizes to its content.
const double kPlacePreviewCardApproxHeight = 152;

/// Google-Maps-style floating card for a tapped map pin: the shared
/// [PlaceCard] (thumbnail, name, area · rating · folder tag for [boards],
/// the user's score as its trailing badge) above Details / Directions /
/// Move to… actions. Tapping the card body opens the details too.
class PlacePreviewCard extends StatelessWidget {
  const PlacePreviewCard({
    super.key,
    required this.place,
    required this.onOpenDetails,
    this.boards,
  });

  final Place place;
  final VoidCallback onOpenDetails;

  /// The boards [place] is on (personal and shared), from the map's
  /// [BoardIndex]. null hides the folder tag; empty or only the auto Inbox
  /// board shows the Inbox tag.
  final List<BoardRef>? boards;

  /// The folder tag for [boards]: the real boards' names, or the Inbox
  /// when the place is only on the auto board (or on none).
  (String, bool)? get _folder {
    final boards = this.boards;
    if (boards == null) return null;
    final names = [
      for (final board in boards)
        if (!board.isAuto) board.name,
    ];
    return names.isEmpty ? (kInboxName, true) : (names.join(' · '), false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final folder = _folder;

    return Material(
      color: scheme.surface,
      elevation: 6,
      // Outline keeps the card's edge visible in dark mode, where the
      // elevation shadow disappears against the map.
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.lgAll,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpace.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlaceCard(
              place: place,
              onTap: onOpenDetails,
              folderLabel: folder?.$1,
              folderIsInbox: folder?.$2 ?? false,
              trailing: place.myScore == null
                  ? null
                  : ScoreBadge(score: place.myScore!),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
              child: Row(
                children: [
                  _CardAction(
                    icon: Icons.info_outline,
                    label: 'Details',
                    onPressed: onOpenDetails,
                  ),
                  _CardAction(
                    icon: Icons.directions_outlined,
                    label: 'Directions',
                    onPressed: () => _openInMaps(context),
                  ),
                  _CardAction(
                    icon: Icons.drive_file_move_outlined,
                    label: 'Move to…',
                    onPressed: () => _moveToFolder(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Move to…": files the place into a folder. When it is in exactly one
  /// folder, that is the move's source, so it leaves it; otherwise (Inbox,
  /// or several folders) it is simply added to the picked one.
  Future<void> _moveToFolder(BuildContext context) {
    final holding = [
      for (final board in BoardStore.instance.boards.value)
        if (board.sections.any((s) => s.placeIds.contains(place.id))) board,
    ];
    return moveToFolder(context, [
      place.id,
    ], fromBoardId: holding.length == 1 ? holding.single.id : null);
  }

  Future<void> _openInMaps(BuildContext context) async {
    // Same deep link as the detail sheet's "Open in Google Maps" — just a
    // URL, no API key.
    final ok = await launchUrl(
      place.googleMapsUrl,
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      showSnack(context, 'Could not open Google Maps');
    }
  }
}

class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
        ),
      ),
    );
  }
}
