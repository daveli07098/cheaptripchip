import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/map_filter.dart';
import '../data/photo_store.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import '../theme/app_theme.dart';
import 'place_card.dart';
import 'place_photo_actions.dart';
import 'score_stars.dart';
import 'show_snack.dart';

/// Roughly how tall [PlacePreviewCard] renders at the default text scale —
/// used to lift other floating map chrome (the attribution button) clear of
/// it. Not a layout constraint: the card still sizes to its content.
const double kPlacePreviewCardApproxHeight = 136;

/// Google-Maps-style floating card for a tapped map pin: the shared
/// [PlaceCard] (thumbnail, name, area · rating · folder tag for [boards],
/// the user's score as its trailing badge) above Details / Maps / photo
/// actions. Tapping the card body opens the details too.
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
      borderRadius: AppRadius.lgAll,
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
                    icon: Icons.map_outlined,
                    label: 'Maps',
                    onPressed: () => _openInMaps(context),
                  ),
                  ValueListenableBuilder<Uint8List?>(
                    valueListenable: PhotoStore.instance.photoFor(place.id),
                    builder: (context, bytes, _) => _CardAction(
                      icon: Icons.add_a_photo_outlined,
                      label: bytes == null ? 'Add photo' : 'Change photo',
                      onPressed: () => showPlacePhotoActions(context, place),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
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
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
      ),
    );
  }
}
