import 'package:flutter/material.dart';

import '../data/place_store.dart';
import '../services/auth_service.dart';
import '../theme/theme_controller.dart';
import '../theme/tokens.dart';
import '../widgets/app_version_label.dart';
import '../widgets/onboarding_sheet.dart';
import '../widgets/user_avatar.dart';

/// Modal bottom sheet with the three [AuthService] states: Firebase not
/// configured, signed out, and signed in — plus, in every state, the app's
/// settings: Appearance (theme), "Re-scan food types", "How it works" and
/// the build version. See [_AccountSheetBody].
Future<void> showAccountSheet(BuildContext context) {
  // Captured from the *caller's* context, before the sheet exists, so the
  // sign-in error SnackBar still has a valid ScaffoldMessenger to show on
  // after the sheet (and its own context) has closed.
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet(
    context: context,
    // Taller than the default 9/16 cap when needed; the body scrolls. The
    // theme's bottom sheet style supplies the shape and the drag handle.
    isScrollControlled: true,
    builder: (context) => _AccountSheetBody(messenger: messenger),
  );
}

/// Shown in every auth state, so a guest knows before signing in that their
/// finds won't follow them into the account (see CLAUDE.md, guest mode).
const kGuestFindsCaveat =
    "Guest places stay on this device and aren't uploaded when you sign in.";

/// The name an account's avatar initial comes from (the sheet's header and
/// AccountButton): the display name, else the email, else empty (→ "?").
String accountNameOf(AppUser user) {
  final name = user.displayName?.trim() ?? '';
  return name.isNotEmpty ? name : (user.email?.trim() ?? '');
}

class _AccountSheetBody extends StatefulWidget {
  const _AccountSheetBody({required this.messenger});

  final ScaffoldMessengerState messenger;

  @override
  State<_AccountSheetBody> createState() => _AccountSheetBodyState();
}

class _AccountSheetBodyState extends State<_AccountSheetBody> {
  bool _busy = false;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    try {
      await AuthService.instance.signInWithGoogle();
      if (!mounted) return;
      Navigator.pop(context);
    } on AuthException catch (e) {
      widget.messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await AuthService.instance.signOut();
      if (!mounted) return;
      Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.lg,
          AppSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<AppUser?>(
              valueListenable: AuthService.instance.user,
              builder: (context, user, _) {
                if (!AuthService.instance.isConfigured) {
                  return _unconfigured(context);
                }
                if (user == null) return _signedOut(context);
                return _signedIn(context, user);
              },
            ),
            const Divider(height: AppSpace.xxl),
            const _AppearancePicker(),
            const SizedBox(height: AppSpace.lg),
            const _SectionTitle('Settings'),
            // Manual trigger for the rescan that also runs automatically
            // after a detection-keyword update (restaurant_type_rescan.dart).
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.manage_search),
              title: const Text('Re-scan food types'),
              onTap: _rescanFoodTypes,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.help_outline),
              title: const Text('How it works'),
              onTap: _showHowItWorks,
            ),
            const SizedBox(height: AppSpace.sm),
            // Which build is installed — for checking a device has the latest.
            const AppVersionLabel(),
          ],
        ),
      ),
    );
  }

  Future<void> _rescanFoodTypes() async {
    // Captured before the await so the result still shows if the sheet is
    // closed mid-scan.
    final messenger = widget.messenger;
    final changed = await PlaceStore.instance.rescanRestaurantTypes();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          changed == 0
              ? 'Food types are up to date'
              : 'Updated the food type of $changed '
                    '${changed == 1 ? 'place' : 'places'}',
        ),
      ),
    );
  }

  /// Closes this sheet and opens the onboarding sheet in its place — on the
  /// navigator, since this sheet's context is gone once it's popped.
  void _showHowItWorks() {
    final navigator = Navigator.of(context);
    navigator.pop();
    showOnboardingSheet(navigator.context);
  }

  Widget _caveat(BuildContext context) => Text(
    kGuestFindsCaveat,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  Widget _unconfigured(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Sign in isn't set up yet",
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          "Firebase isn't configured in this build. "
          'See docs/firebase-setup.md.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpace.md),
        _caveat(context),
      ],
    );
  }

  Widget _signedOut(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // FilledButton.icon already exposes button role + its `label` Text
        // as the accessible name — no extra Semantics wrapper needed.
        FilledButton.icon(
          onPressed: _busy ? null : _signIn,
          icon: _busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.login, size: 18),
          label: Text(_busy ? 'Signing in…' : 'Sign in with Google'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        Text(
          'Sync your places and folders across devices.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        // Said before sign-in, not just after: signing in starts an empty
        // account rather than uploading what's saved here.
        _caveat(context),
      ],
    );
  }

  Widget _signedIn(BuildContext context, AppUser user) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            UserAvatar(
              photoUrl: user.photoUrl,
              name: accountNameOf(user),
              radius: 24,
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.displayName ?? 'Google account',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (user.email != null) ...[
                    const SizedBox(height: AppSpace.xs / 2),
                    Text(
                      user.email!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.lg),
        // Same as the sign-in button above — no extra Semantics wrapper.
        OutlinedButton(
          onPressed: _busy ? null : _signOut,
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.onSurface,
            side: BorderSide(color: scheme.outline),
            minimumSize: const Size(double.infinity, 48),
          ),
          child: _busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onSurface,
                  ),
                )
              : const Text('Sign out'),
        ),
        const SizedBox(height: AppSpace.md),
        _caveat(context),
      ],
    );
  }
}

/// Small section heading inside the sheet ("Appearance", "Settings").
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// "Appearance": System / Light / Dark — the app's one theme control.
/// Writes through [ThemeController.set], which persists the choice.
class _AppearancePicker extends StatelessWidget {
  const _AppearancePicker();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Appearance'),
        const SizedBox(height: AppSpace.xs),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeController.instance,
          builder: (context, mode, _) => SizedBox(
            width: double.infinity,
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto),
                  label: Text('System'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode),
                  label: Text('Light'),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode),
                  label: Text('Dark'),
                ),
              ],
              selected: {mode},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  ThemeController.instance.set(selection.single),
            ),
          ),
        ),
      ],
    );
  }
}
