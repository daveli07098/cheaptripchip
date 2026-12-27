import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, HapticFeedback;
import 'package:image_picker/image_picker.dart';

import '../data/board_store.dart';
import '../data/place_store.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import '../screens/place_detail_sheet.dart';
import '../services/duplicate_matcher.dart';
import '../services/geocoding_service.dart';
import '../services/image_prep.dart';
import '../services/import_service.dart';
import '../services/place_extractor.dart';
import '../theme/tokens.dart';
import '../utils/plural.dart';
import 'accessible_emoji.dart';
import 'place_card.dart';
import 'save_to_picker.dart';
import 'show_snack.dart';

/// What the user chose in the "Already saved" dialog.
enum DuplicateChoice { open, merge, saveAnyway }

/// The "Add a place" sheet: paste a link or caption (or pick a screenshot) →
/// AI extraction → geocode → saved to the store and shown on the
/// map/feed. New places land in the Inbox unless "Save to" picks a folder.
///
/// A post listing several places shows a checklist (all ticked) first; a
/// low-confidence or ambiguous place asks "Which one?" before it is saved;
/// a place that is already saved offers open / merge / save anyway. Saving
/// shows "Saved to …" in the sheet with Add another / Done / Open details.
/// The link field is filled only from [initialText] — the clipboard is read
/// only when the user taps Paste.
class AddFindSheet extends StatefulWidget {
  const AddFindSheet({
    super.key,
    this.initialText = '',
    this.autoExtract = false,
    this.initialImage,
    this.extractor,
    this.pickImage,
    this.onImportList,
  });

  final String initialText;

  /// Starts extracting [initialText] as soon as the sheet opens (web link
  /// intake), instead of waiting for the user to tap the button.
  final bool autoExtract;

  /// An image shared into the app (Android share sheet) — extracted as a
  /// screenshot as soon as the sheet opens.
  final Uint8List? initialImage;

  /// Test seams; default to a real [PlaceExtractor] and the gallery picker.
  final PlaceExtractor? extractor;
  final Future<Uint8List?> Function()? pickImage;

  /// Opens the "Import a list" flow (Google My Maps / a shared trip link);
  /// the sheet shows the option only when this is set.
  final VoidCallback? onImportList;

  @override
  State<AddFindSheet> createState() => _AddFindSheetState();
}

class _AddFindSheetState extends State<AddFindSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  final FocusNode _linkFocus = FocusNode();
  late final PlaceExtractor _extractor = widget.extractor ?? PlaceExtractor();
  bool _busy = false;
  String _busyLabel = _readingPost;
  String? _error;

  static const _readingPost = 'Reading the post…';

  /// Where saved places go: the Inbox unless the user picks a folder.
  ImportDestination _destination = ImportDestination.inbox;

  /// The caption couldn't be read (IG login wall, private post) — offer the
  /// screenshot route instead.
  bool _offerScreenshot = false;

  /// Multi-place review: the extraction and which rows are ticked.
  ExtractionResult? _review;
  final Set<int> _checked = {};

  /// Success state: what was just saved, and where it went.
  List<Place>? _saved;
  int _merged = 0;
  ({String emoji, String name})? _savedTo;

  @override
  void initState() {
    super.initState();
    final image = widget.initialImage;
    if (image != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _extractImage(image);
      });
    } else if (widget.autoExtract && widget.initialText.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _extract();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _linkFocus.dispose();
    // An injected extractor belongs to the caller.
    if (widget.extractor == null) _extractor.dispose();
    super.dispose();
  }

  Future<void> _extract() async {
    final input = _controller.text.trim();
    if (input.isEmpty) return;
    await _run(_readingPost, () => _extractor.extractAll(input));
  }

  /// Fills the field from the clipboard — only ever on a tap, so iOS's paste
  /// banner / the web permission prompt appear when the user asked for it.
  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (e) {
      debugPrint('clipboard read failed: $e');
    }
    if (!mounted) return;
    final pasted = text?.trim() ?? '';
    if (pasted.isEmpty) {
      showSnack(context, 'Nothing to paste — copy a link first.');
      return;
    }
    setState(() {
      _controller.text = pasted;
      _error = null;
    });
  }

  Future<void> _changeDestination() async {
    final picked = await pickSaveDestination(context, current: _destination);
    if (picked != null && mounted) setState(() => _destination = picked);
  }

  void _addAnother() {
    setState(() {
      _saved = null;
      _merged = 0;
      _savedTo = null;
      _review = null;
      _checked.clear();
      _error = null;
      _offerScreenshot = false;
      _controller.clear();
    });
  }

  void _openDetails(Place place) {
    Navigator.pop(context);
    PlaceDetailSheet.show(context, place);
  }

  void _importList() {
    final open = widget.onImportList;
    if (open == null) return;
    Navigator.pop(context);
    open();
  }

  Future<void> _pickScreenshot() async {
    final Uint8List? bytes;
    try {
      bytes = await (widget.pickImage ?? _pickFromGallery)();
    } catch (e) {
      debugPrint('screenshot pick failed: $e');
      if (mounted) setState(() => _error = "Couldn't open your photos.");
      return;
    }
    if (bytes == null || !mounted) return; // cancelled
    await _extractImage(bytes);
  }

  static Future<Uint8List?> _pickFromGallery() async {
    // The platform picker downscales and JPEG-re-encodes, so the result is
    // usually already within ImagePrep's limits.
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: ImagePrep.maxDimension.toDouble(),
      maxHeight: ImagePrep.maxDimension.toDouble(),
      imageQuality: 85,
    );
    return file?.readAsBytes();
  }

  Future<void> _extractImage(Uint8List raw) async {
    await _run('Reading screenshot…', () async {
      final image = await ImagePrep.prepare(raw);
      return _extractor.extractFromImage(
        image.bytes,
        mimeType: image.mimeType,
        hint: _controller.text,
      );
    });
  }

  Future<void> _run(
    String label,
    Future<ExtractionResult> Function() extraction,
  ) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
      _error = null;
      _offerScreenshot = false;
    });
    try {
      final result = await extraction();
      if (!mounted) return;
      if (result.places.length == 1) {
        await _save(result, const [0]);
      } else {
        setState(() {
          _review = result;
          _checked
            ..clear()
            ..addAll(List.generate(result.places.length, (i) => i));
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        debugPrint('extraction error: $e');
        _error = friendlyExtractionMessage(e);
        _offerScreenshot = e is CaptionUnavailableException;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves [indices] of [result]: confirms each low-confidence pick, checks
  /// each against saved places, files new ones into the chosen destination,
  /// then shows the "Saved to …" state — or, when only already-saved places
  /// were hit, closes the sheet and opens the place (one) / reports the
  /// merge count (several).
  Future<void> _save(ExtractionResult result, List<int> indices) async {
    final store = PlaceStore.instance;
    final toSave = <Place>[];
    Place? toOpen;
    var merged = 0;
    for (final i in indices) {
      final item = result.places[i];
      final place = item.needsConfirmation
          ? await _confirmWhich(item)
          : item.place;
      if (!mounted) return;
      if (place == null) continue; // "None of these" / dismissed

      final dup = DuplicateMatcher.findDuplicate(place, [
        ...toSave,
        ...store.places.value,
      ]);
      if (dup != null) {
        final choice = await _askDuplicate(place, dup);
        if (!mounted) return;
        if (choice == null) continue;
        if (choice == DuplicateChoice.open) {
          toOpen ??= dup;
          continue;
        }
        if (choice == DuplicateChoice.merge) {
          if (toSave.contains(dup)) continue; // same place twice in one post
          final note = DuplicateMatcher.mergeNote(
            dup,
            sourceUrl: result.sourceUrl,
            via: place.sourceHandle,
          );
          if (note != null) await store.addNote(dup.id, note);
          merged++;
          toOpen ??= dup;
          continue;
        }
      }
      toSave.add(place);
    }
    if (!mounted) return;

    if (toSave.length == 1) {
      await store.add(toSave.first);
    } else if (toSave.length > 1) {
      await store.addAll(toSave);
    }
    final destination = _destination;
    if (toSave.isNotEmpty && destination is ImportToFolder) {
      await BoardStore.instance.addPlacesToBoard(destination.boardId, [
        for (final p in toSave) p.id,
      ]);
    }
    if (!mounted) return;

    if (toSave.isEmpty && toOpen == null) {
      // Nothing confirmed — stay on the sheet so the user can try again.
      setState(() => _error = 'Nothing saved.');
      return;
    }
    if (toSave.isNotEmpty || merged > 0) HapticFeedback.lightImpact();

    if (toSave.isNotEmpty) {
      setState(() {
        _saved = toSave;
        _merged = merged;
        // A folder deleted in the meantime reads as the Inbox it fell to.
        _savedTo = describeDestination(destination);
      });
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context);
    if (merged <= 1) {
      if (merged == 1) {
        messenger?.showSnackBar(
          SnackBar(content: Text('Added this post to “${toOpen!.name}”')),
        );
      }
      PlaceDetailSheet.show(context, toOpen!);
    } else {
      messenger?.showSnackBar(
        SnackBar(content: Text('Merged $merged into saved places')),
      );
    }
  }

  /// "Which one?" for a low-confidence or ambiguous [item]: the best guess
  /// (or each distinct geocode match), the AI's alternatives, or none.
  Future<Place?> _confirmWhich(ExtractedPlace item) async {
    final base = item.place;
    final geo = item.geocodeAmbiguous
        ? item.geocodeCandidates
        : const <GeocodeCandidate>[];
    final choice = await showDialog<Object>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Which one?'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xl,
              0,
              AppSpace.xl,
              AppSpace.sm,
            ),
            child: Text(
              item.geocodeAmbiguous
                  ? '“${base.name}” matches more than one place.'
                  : 'Not sure about “${base.name}” '
                        '(${(item.confidence * 100).round()}% sure).',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (geo.isEmpty)
            _option(context, base.category, base.name, base.areaDisplay, base)
          else
            for (final c in geo)
              _option(
                context,
                base.category,
                base.name,
                c.displayName.isEmpty ? base.areaDisplay : c.displayName,
                GeocodeCandidateChoice(c),
              ),
          for (final alt in item.alternatives)
            _option(context, base.category, alt.name, alt.subtitle, alt),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Text('None of these — skip'),
            ),
          ),
        ],
      ),
    );
    if (choice is Place) return choice.copyWith(matchConfident: true);
    if (choice is GeocodeCandidateChoice) {
      return _extractor.placeAt(item, choice.candidate);
    }
    if (choice is PlaceAlternative) {
      final resolved = await _extractor.resolveAlternative(item, choice);
      if (resolved == null && mounted) {
        showSnack(context, "Couldn't locate “${choice.name}” — skipped.");
      }
      return resolved;
    }
    return null;
  }

  Widget _option(
    BuildContext context,
    PlaceCategory category,
    String title,
    String subtitle,

    /// What the dialog returns: a [Place], [PlaceAlternative] or
    /// [GeocodeCandidateChoice].
    Object value,
  ) {
    return SimpleDialogOption(
      onPressed: () => Navigator.pop(context, value),
      child: Row(
        children: [
          AccessibleEmoji(
            emoji: category.emoji,
            label: category.labelEn,
            fontSize: 20,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<DuplicateChoice?> _askDuplicate(Place place, Place existing) =>
      showDialog<DuplicateChoice>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Already saved'),
          content: Text(
            '“${existing.name}” (${existing.areaDisplay}) is already in your '
            'places. Merge adds this post to it as a note.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, DuplicateChoice.open),
              child: const Text('Open it'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, DuplicateChoice.saveAnyway),
              child: const Text('Save anyway'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, DuplicateChoice.merge),
              child: const Text('Merge'),
            ),
          ],
        ),
      );

  Widget _busyIcon(BuildContext context) => SizedBox(
    width: 18,
    height: 18,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      color: Theme.of(context).colorScheme.onPrimary,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final saved = _saved;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xl - AppSpace.xs,
          AppSpace.sm,
          AppSpace.xl - AppSpace.xs,
          AppSpace.xl - AppSpace.xs,
        ),
        child: saved != null
            ? _buildSaved(context, saved)
            : review == null
            ? _buildInput(context)
            : _buildReview(review),
      ),
    );
  }

  /// Progress while extracting / saving: the label and a bar.
  Widget _progress(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(_busyLabel, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: AppSpace.sm),
      const LinearProgressIndicator(),
    ],
  );

  Widget _errorText(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      _error!,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.error,
      ),
    );
  }

  Widget _buildInput(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Add a place', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpace.xs),
        Text(
          'Paste a post, share one from Instagram or TikTok, or add a '
          'screenshot.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        TextField(
          controller: _controller,
          focusNode: _linkFocus,
          maxLines: 4,
          minLines: 2,
          enabled: !_busy,
          decoration: const InputDecoration(
            hintText: 'Paste a link, plus its caption for best results',
            alignLabelWithHint: true,
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _busy ? null : _paste,
            icon: const Icon(Icons.content_paste_rounded),
            label: const Text('Paste'),
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        SaveToRow(
          destination: _destination,
          onChange: _busy ? null : _changeDestination,
        ),
        if (_busy) ...[const SizedBox(height: AppSpace.lg), _progress(context)],
        if (_error != null) ...[
          const SizedBox(height: AppSpace.md),
          _errorText(context),
          if (_offerScreenshot) ...[
            const SizedBox(height: AppSpace.sm),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickScreenshot,
              icon: const Icon(Icons.screenshot_outlined),
              label: const Text('Use a screenshot instead'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            ),
          ],
        ],
        const SizedBox(height: AppSpace.lg),
        FilledButton(
          onPressed: _busy ? null : _extract,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 52),
          ),
          child: const Text('Save place'),
        ),
        const SizedBox(height: AppSpace.lg),
        Row(
          children: [
            Expanded(
              child: _WayButton(
                icon: Icons.link,
                label: 'Paste a link',
                onTap: _busy ? null : _linkFocus.requestFocus,
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: _WayButton(
                icon: Icons.image_outlined,
                label: 'Screenshot',
                onTap: _busy ? null : _pickScreenshot,
              ),
            ),
            if (widget.onImportList != null) ...[
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: _WayButton(
                  icon: Icons.file_download_outlined,
                  label: 'Import a list',
                  onTap: _busy ? null : _importList,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Text(
          'Tip: in Instagram or TikTok, tap Share → cheaptripchip to send '
          'a post straight here.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// "✓ Saved to 📥 Inbox", the saved place(s), and what to do next.
  Widget _buildSaved(BuildContext context, List<Place> saved) {
    final theme = Theme.of(context);
    final to = _savedTo ?? describeDestination(ImportDestination.inbox);
    const shown = 3;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle,
              color: AppColors.of(context).success,
              semanticLabel: 'Saved',
            ),
            const SizedBox(width: AppSpace.sm),
            Text('Saved to', style: theme.textTheme.titleMedium),
            const SizedBox(width: AppSpace.sm),
            AccessibleEmoji(
              emoji: to.emoji,
              label: to.name == kInboxName ? 'Inbox' : 'Folder',
              fontSize: 18,
            ),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                to.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        if (saved.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.sm),
            child: Text(plural(saved.length, 'place'), style: muted),
          ),
        for (final place in saved.take(shown))
          Card(
            margin: const EdgeInsets.only(bottom: AppSpace.sm),
            child: PlaceCard(place: place, trailing: const SizedBox.shrink()),
          ),
        if (saved.length > shown)
          Text('+ ${saved.length - shown} more', style: muted),
        if (_merged > 0)
          Text('Merged $_merged into saved places.', style: muted),
        const SizedBox(height: AppSpace.md),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _addAnother,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                child: const Text('Add another'),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                child: const Text('Done'),
              ),
            ),
          ],
        ),
        if (saved.length == 1)
          TextButton(
            onPressed: () => _openDetails(saved.first),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Open details'),
          ),
      ],
    );
  }

  Widget _buildReview(ExtractionResult review) {
    final theme = Theme.of(context);
    final count = _checked.length;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.4;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${review.places.length} places in this post',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          'Untick any you don’t want to save.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: review.places.length,
            itemBuilder: (context, i) {
              final item = review.places[i];
              final p = item.place;
              return CheckboxListTile(
                value: _checked.contains(i),
                onChanged: _busy
                    ? null
                    : (v) => setState(
                        () => v == true ? _checked.add(i) : _checked.remove(i),
                      ),
                secondary: AccessibleEmoji(
                  emoji: p.category.emoji,
                  label: p.category.labelEn,
                  fontSize: 22,
                ),
                title: Text(p.name),
                subtitle: Text(
                  item.needsConfirmation
                      ? '${p.areaDisplay} · not sure — you’ll pick'
                      : p.areaDisplay,
                ),
                contentPadding: EdgeInsets.zero,
              );
            },
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        SaveToRow(
          destination: _destination,
          onChange: _busy ? null : _changeDestination,
        ),
        if (_busy) ...[const SizedBox(height: AppSpace.md), _progress(context)],
        if (_error != null) ...[
          const SizedBox(height: AppSpace.sm),
          _errorText(context),
        ],
        const SizedBox(height: AppSpace.md),
        FilledButton.icon(
          onPressed: _busy || count == 0
              ? null
              : () async {
                  setState(() {
                    _busy = true;
                    _busyLabel = 'Saving…';
                    _error = null;
                  });
                  try {
                    await _save(review, _checked.toList()..sort());
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          icon: _busy
              ? _busyIcon(context)
              : const Icon(Icons.bookmark_add_outlined),
          label: Text('Save ${plural(count, 'place')}'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 52),
          ),
        ),
        TextButton(
          onPressed: _busy ? null : () => setState(() => _review = null),
          style: TextButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
          child: const Text('Back'),
        ),
      ],
    );
  }
}

/// One of the "ways to add" tiles under the Save button: icon over label.
class _WayButton extends StatelessWidget {
  const _WayButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 72),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.xs,
          vertical: AppSpace.sm,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon),
          const SizedBox(height: AppSpace.xs),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium,
          ),
        ],
      ),
    );
  }
}

/// Wraps a [GeocodeCandidate] picked in "Which one?" so the dialog's result
/// type can be told apart from a [Place] or [PlaceAlternative].
class GeocodeCandidateChoice {
  const GeocodeCandidateChoice(this.candidate);

  final GeocodeCandidate candidate;
}

/// What the user sees when extraction fails. The "paste the caption / use a
/// screenshot" guidance is kept for everyone; developer hints (the
/// `--dart-define` flag, Cloud Console steps, raw exception text) only in
/// [debug] builds — a release user can't act on them.
@visibleForTesting
String friendlyExtractionMessage(Object e, {bool debug = kDebugMode}) {
  if (e is CaptionUnavailableException) {
    return "Couldn't read this post's caption (it may be private or behind "
        "Instagram's login). Paste the caption or place name too, or use a "
        'screenshot.';
  }
  if (e is NoPlaceFoundException) {
    return "Couldn't find a place in this post. "
        'Add the place name and try again.';
  }
  if (e is ImageTooLargeException) {
    return 'That image is too large to read. Try cropping the screenshot.';
  }
  if (e is UnsupportedImageException) {
    return "Couldn't read that image. Try a PNG or JPEG screenshot.";
  }
  final msg = e.toString();
  if (msg.contains('AI_API_KEY')) {
    return debug
        ? 'No AI key set. Run with '
              '--dart-define=AI_API_KEY=your_key to enable extraction.'
        : _unavailableMessage;
  }
  if (msg.contains('413')) {
    return 'That screenshot is too large to send. Try cropping it.';
  }
  if (msg.contains('403') ||
      msg.contains('API_KEY_SERVICE_BLOCKED') ||
      msg.contains('are blocked')) {
    return debug
        ? 'The AI key was rejected (403). Check AI_API_KEY and that the '
              'OpenCode workspace allows the model\'s region.'
        : _unavailableMessage;
  }
  if (e is TimeoutException ||
      msg.contains('SocketException') ||
      msg.contains('ClientException') ||
      msg.contains('Failed host lookup')) {
    return "Couldn't connect — check your connection and try again.";
  }
  if (!debug) {
    return "Couldn't read this post — try again. If it keeps failing, paste "
        'the caption or place name, or use a screenshot.';
  }
  // Strip the leading `Exception: ` prefix `Exception.toString()` adds,
  // so the developer sees the underlying message, not Dart plumbing.
  final stripped = msg.startsWith('Exception: ')
      ? msg.substring('Exception: '.length)
      : msg;
  return 'Extraction failed: $stripped';
}

/// Release-build wording for a misconfigured or blocked AI key —
/// nothing the user can fix, so no developer steps.
const String _unavailableMessage =
    "Finding places isn't available right now — try again later.";
