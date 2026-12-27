import 'package:flutter/material.dart';

import '../services/import_service.dart';
import '../services/trip_share.dart';
import '../theme/tokens.dart';
import '../utils/plural.dart';
import 'accessible_emoji.dart';
import 'save_to_picker.dart';

/// Preview of an incoming shared [TripBundle] with Import / Cancel. Confirming
/// runs [ImportService.importBundle]; [show] resolves to its result, or null
/// when the user cancels.
class ImportSheet extends StatefulWidget {
  const ImportSheet({super.key, required this.bundle});

  final TripBundle bundle;

  static Future<ImportResult?> show(BuildContext context, TripBundle bundle) {
    return showModalBottomSheet<ImportResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ImportSheet(bundle: bundle),
    );
  }

  @override
  State<ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<ImportSheet> {
  bool _busy = false;

  /// Inbox unless the user picks a folder (or a new one named after the list).
  ImportDestination _destination = ImportDestination.inbox;

  String get _listName => widget.bundle.title.trim().isEmpty
      ? 'Shared trip'
      : widget.bundle.title.trim();

  Future<void> _changeDestination() async {
    final picked = await pickSaveDestination(
      context,
      current: _destination,
      newFolderName: _listName,
    );
    if (picked != null && mounted) setState(() => _destination = picked);
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final result = await ImportService.importBundle(
        widget.bundle,
        destination: _destination,
      );
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      debugPrint('import failed: $e');
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Import failed')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bundle = widget.bundle;
    final count = bundle.places.length;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.xl - AppSpace.xs,
            AppSpace.sm,
            AppSpace.xl - AppSpace.xs,
            AppSpace.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Import “${bundle.title}” — ${plural(count, 'place')}',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                'Places you already saved are reused, not duplicated.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              SaveToRow(
                destination: _destination,
                onChange: _busy ? null : _changeDestination,
              ),
              const SizedBox(height: AppSpace.sm),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: count,
                  itemBuilder: (context, i) {
                    final place = bundle.places[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: AccessibleEmoji(
                        emoji: place.category.emoji,
                        label: place.category.labelEn,
                        fontSize: 20,
                      ),
                      title: Text(
                        place.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: place.areaLabel.isEmpty
                          ? null
                          : Text(place.areaLabel),
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy || count == 0 ? null : _import,
                      child: Text(_busy ? 'Importing…' : 'Import'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Import from link" dialog: paste a `cheaptripchip://import` link (or a
/// whole shared message containing one). Resolves to the decoded bundle, or
/// null when cancelled. Works on every platform, including web.
class ImportLinkDialog extends StatefulWidget {
  const ImportLinkDialog({super.key});

  static Future<TripBundle?> show(BuildContext context) {
    return showDialog<TripBundle>(
      context: context,
      builder: (_) => const ImportLinkDialog(),
    );
  }

  @override
  State<ImportLinkDialog> createState() => _ImportLinkDialogState();
}

class _ImportLinkDialogState extends State<ImportLinkDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final bundle = TripShare.fromText(_controller.text);
    if (bundle == null) {
      setState(() => _error = 'That doesn\'t look like a Cheaptripchip link');
    } else {
      Navigator.pop(context, bundle);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import from link'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: 4,
        decoration: InputDecoration(
          hintText: 'Paste a shared link or message',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Continue')),
      ],
    );
  }
}
