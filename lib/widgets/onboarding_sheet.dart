import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

/// What an iPhone Shortcut opens to hand a post link to the web app — the
/// link, URL-encoded, goes right after it (see web_share_intake.dart).
const kShortcutAddUrl = 'https://cheaptripchip.vercel.app/?add=';

/// One step of the first-run "How it works" sheet.
@immutable
class OnboardingStep {
  const OnboardingStep({
    required this.icon,
    required this.title,
    required this.body,
    this.substeps = const [],
    this.copyText,
  });

  final IconData icon;
  final String title;
  final String body;

  /// Numbered sub-steps (the iPhone Shortcut setup).
  final List<String> substeps;

  /// Text offered with a "Copy" button (the Shortcut's URL).
  final String? copyText;
}

/// The three steps — tap ＋ or share a post in, it lands in the Inbox pinned
/// on the map, file it into folders and plan trips — with the "share in" step worded for what this build can do:
/// the Android app receives shares; the iPhone web app needs a Shortcut;
/// the Android web app receives shares once installed; elsewhere it's paste
/// a link or add a screenshot. Pure, so each variant is unit-testable.
List<OnboardingStep> onboardingSteps({
  required bool isWeb,
  required TargetPlatform platform,
}) {
  const pasteOrScreenshot =
      'Or tap ＋ and paste a post link, or add a screenshot.';
  final share = switch ((isWeb, platform)) {
    (false, TargetPlatform.android) => const OnboardingStep(
      icon: Icons.ios_share,
      title: 'Tap ＋ or share a post',
      body:
          'In Instagram or TikTok, tap Share, then cheaptripchip. '
          '$pasteOrScreenshot',
    ),
    (true, TargetPlatform.iOS) => const OnboardingStep(
      icon: Icons.ios_share,
      title: 'Tap ＋ or share a post',
      body:
          'On iPhone, add a Shortcut once, then share a post from Instagram '
          'or TikTok to it. $pasteOrScreenshot',
      substeps: [
        'Open the Shortcuts app and tap + to make a new shortcut.',
        'In its details (the i button), turn on "Show in Share Sheet".',
        'Add the action "URL Encode" with Shortcut Input.',
        'Add "Open URLs" with the address below, followed by the '
            'URL Encoded Text.',
        'In Instagram or TikTok, tap Share, then your shortcut.',
      ],
      copyText: kShortcutAddUrl,
    ),
    (true, TargetPlatform.android) => const OnboardingStep(
      icon: Icons.ios_share,
      title: 'Tap ＋ or share a post',
      body:
          'Install this web app (browser menu → Add to Home screen), then '
          'in Instagram or TikTok tap Share, then cheaptripchip. '
          '$pasteOrScreenshot',
    ),
    _ => const OnboardingStep(
      icon: Icons.add_link,
      title: 'Tap ＋ to add a post',
      body:
          'Copy an Instagram or TikTok post link, tap ＋ and paste it — or '
          'add a screenshot.',
    ),
  };
  return [
    share,
    const OnboardingStep(
      icon: Icons.inbox_outlined,
      title: 'It lands in Inbox, pinned on the map',
      body:
          'We read the post, find the place and pin it. New places wait in '
          'your Inbox until you file them.',
    ),
    const OnboardingStep(
      icon: Icons.folder_outlined,
      title: 'File into folders & plan trips',
      body:
          'Sort places into folders, then plan a day-by-day trip from a '
          'folder.',
    ),
  ];
}

/// Remembers that the first-run sheet has been seen, under [_prefsKey].
abstract final class OnboardingPrefs {
  static const _prefsKey = 'onboarding_seen';

  /// Unreadable prefs count as seen: a welcome sheet that can't be
  /// dismissed for good would reappear on every launch.
  static Future<bool> seen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefsKey) ?? false;
    } catch (_) {
      return true;
    }
  }

  static Future<void> markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, true);
    } catch (_) {
      // Shown again next launch — harmless.
    }
  }
}

/// Opens the "How it works" sheet (first launch, the empty states and the
/// account sheet). Marks it seen however it's closed.
Future<void> showOnboardingSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => OnboardingSheet(
      steps: onboardingSteps(isWeb: kIsWeb, platform: defaultTargetPlatform),
    ),
  );
  await OnboardingPrefs.markSeen();
}

/// The "How it works" sheet's content: a title, the numbered [steps] and a
/// "Got it" button.
class OnboardingSheet extends StatelessWidget {
  const OnboardingSheet({super.key, required this.steps});

  final List<OnboardingStep> steps;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.lg,
          AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'How cheaptripchip works',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'Save places from your feed onto one map.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            for (final (i, step) in steps.indexed) ...[
              _StepTile(number: i + 1, step: step),
              const SizedBox(height: AppSpace.lg),
            ],
            FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({required this.number, required this.step});

  final int number;
  final OnboardingStep step;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: AppTheme.coral.withValues(alpha: 0.15),
          child: Icon(step.icon, size: 20, color: AppTheme.coral),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$number. ${step.title}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpace.xs),
              Text(step.body, style: muted),
              if (step.substeps.isNotEmpty) ...[
                const SizedBox(height: AppSpace.sm),
                for (final (i, substep) in step.substeps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpace.xs),
                    child: Text('${i + 1}) $substep', style: muted),
                  ),
              ],
              if (step.copyText case final text?) ...[
                const SizedBox(height: AppSpace.sm),
                _CopyField(text: text),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// [text] in a monospace box with a Copy button.
class _CopyField extends StatelessWidget {
  const _CopyField({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.only(left: AppSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: AppRadius.smAll,
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          TextButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              await Clipboard.setData(ClipboardData(text: text));
              messenger?.showSnackBar(
                const SnackBar(content: Text('Address copied')),
              );
            },
            child: const Text('Copy'),
          ),
        ],
      ),
    );
  }
}
