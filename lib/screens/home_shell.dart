import 'dart:async';
import 'dart:io' show File;

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../data/board_store.dart';
import '../data/map_focus.dart';
import '../data/place_filter_controller.dart';
import '../data/place_store.dart';
import '../models/inbox.dart';
import '../models/place.dart';
import '../services/auth_service.dart';
import '../services/board_invite_link.dart';
import '../services/import_service.dart';
import '../services/my_maps_import.dart';
import '../services/trip_share.dart';
import '../services/web_share_intake.dart';
import '../theme/tokens.dart';
import '../utils/replace_browser_url.dart';
import '../widgets/account_button.dart';
import '../widgets/add_find_sheet.dart';
import '../widgets/board_invite_flow.dart';
import '../widgets/install_hint.dart';
import '../widgets/import_sheet.dart';
import '../widgets/my_maps_import_sheet.dart';
import '../widgets/onboarding_sheet.dart';
import '../widgets/show_place_on_map.dart';
import 'boards_screen.dart';
import 'map_screen.dart';

/// App shell: Map and Folders tabs around a centre ＋ that opens the add
/// sheet (ANALYSIS.md §§3,5,6).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.showFirstRunPrompts = true});

  /// The first-launch "How it works" sheet and the web "Add to Home Screen"
  /// hint, each shown until dismissed once. Off in widget tests that aren't
  /// about them (prefs that can't be read also keep them hidden).
  final bool showFirstRunPrompts;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  StreamSubscription<List<SharedMediaFile>>? _shareSub;
  StreamSubscription<Uri>? _linkSub;

  /// Guards against the same import arriving twice (receive_sharing_intent
  /// and app_links both see Android VIEW intents) and stacked prompts.
  String? _lastImportKey;
  DateTime? _lastImportAt;
  bool _importInProgress = false;

  /// Same duplicate-delivery guard for shared-board invite links.
  String? _lastInviteKey;
  DateTime? _lastInviteAt;

  /// Folders tab → "Show on map" → the map applies that folder's filter; a
  /// place's "Show on map" (place page, card, folder row) → the map flies
  /// to it.
  final _mapFocus = MapFocusController();

  /// Filters + search for the map.
  final _filters = PlaceFilterController();

  /// Tab indices.
  static const _mapTab = 0;
  static const _foldersTab = 1;

  /// iPhone Safari, not installed, hint not dismissed (see
  /// [shouldShowInstallHint]).
  bool _showInstallHint = false;

  bool get _shareIntakeSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_shareIntakeSupported) {
      _initShareIntake();
      _initAppLinks();
    }
    final sharedOnLaunch = kIsWeb && _initWebShareIntake();
    if (widget.showFirstRunPrompts) {
      // A post shared in on launch opens "Add a place" — the welcome sheet
      // would cover it, so it waits for a later launch.
      if (!sharedOnLaunch) _maybeShowOnboarding();
      _initInstallHint();
    }
  }

  /// First launch: the "How it works" sheet, once. Skipped (until a later
  /// launch) when something — e.g. a share-intake "Add a place" sheet — is
  /// already open on top of the shell.
  Future<void> _maybeShowOnboarding() async {
    if (await OnboardingPrefs.seen() || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      showOnboardingSheet(context);
    });
  }

  Future<void> _initInstallHint() async {
    final wanted = await installHintWanted();
    if (wanted && mounted) setState(() => _showInstallHint = true);
  }

  void _dismissInstallHint() {
    setState(() => _showInstallHint = false);
    InstallHintPrefs.dismiss();
  }

  /// Web stand-in for share intake: a start URL like `/?add=<post link>`
  /// (Apple Shortcut) or `/?text=…&url=…` (Android Web Share Target) opens
  /// "Add a place" with the link and starts extracting right away. The query
  /// is removed from the address bar first, so a reload doesn't re-add it.
  /// Returns whether the start URL carried a share.
  bool _initWebShareIntake() {
    final shared = sharedTextFromQuery(Uri.base.queryParameters);
    if (shared == null) return false;
    replaceBrowserUrl(withoutShareParams(Uri.base));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Let a signed-in session restore first, so the find is saved to the
      // account rather than to guest storage. Guests proceed after the wait.
      await AuthService.instance.ready.timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
      if (!mounted) return;
      _openAddSheet(initialText: shared, autoExtract: true);
    });
    return true;
  }

  /// `cheaptripchip://import?...` links (see [TripShare.toAppLink]) and
  /// shared-board invites (`https://…/b/{id}?c=…` App Links and
  /// `cheaptripchip://board/{id}?c=…`, see [BoardInviteLink]). The
  /// app_links stream emits the cold-start link too, so there is no separate
  /// getInitialLink() call — that would prompt twice. Mobile only.
  void _initAppLinks() {
    try {
      _linkSub = AppLinks().uriLinkStream.listen((uri) {
        final invite = BoardInviteLink.parse(uri);
        if (invite != null) {
          _openInvite(invite);
          return;
        }
        final bundle = TripShare.fromAppLink(uri);
        if (bundle != null) _promptImport(bundle, key: uri.toString());
      }, onError: (Object e) => debugPrint('app link error: $e'));
    } catch (e) {
      // Native plugin not available (e.g. test harness) — links are optional.
      debugPrint('app links unavailable: $e');
    }
  }

  /// Share-sheet intake (ANALYSIS.md §1): a reel/post shared into the app opens
  /// the "Add a place" sheet pre-filled with the link. Mobile only.
  void _initShareIntake() {
    try {
      // While the app is running.
      _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(
        _handleShared,
        onError: (Object e) => debugPrint('share intake error: $e'),
      );
      // Cold-start: app launched from a share.
      ReceiveSharingIntent.instance
          .getInitialMedia()
          .then((files) {
            _handleShared(files);
            ReceiveSharingIntent.instance.reset();
          })
          .catchError((Object e) {
            // Block body (not `=>`) so this returns `null`, not `void` — the
            // onError callback must return `FutureOr<Null>`.
            debugPrint('share intake init error: $e');
          });
    } catch (e) {
      // Native plugin not available (e.g. test harness) — share intake is optional.
      debugPrint('share intake unavailable: $e');
    }
  }

  Future<void> _handleShared(List<SharedMediaFile> files) async {
    if (files.isEmpty || !mounted) return;
    // A shared screenshot/photo (Android "Share → cheaptripchip" from the
    // gallery or a screenshot preview) is read with AI vision.
    final image = files
        .where((f) => f.type == SharedMediaType.image)
        .firstOrNull;
    if (image != null) {
      await _openAddSheetWithImage(image.path);
      return;
    }
    // For text/URL shares the content arrives in `path`.
    final shared = files
        .map((f) => f.path)
        .where((p) => p.trim().isNotEmpty)
        .join('\n');
    if (shared.isEmpty) return;

    // A shared-board invite link joins the board rather than importing.
    final invite = BoardInviteLink.fromText(shared);
    if (invite != null) {
      _openInvite(invite);
      return;
    }

    // A shared trip (app link in text, or a .cheaptrip.json file) imports
    // directly instead of going through AI extraction.
    final bundle =
        TripShare.fromText(shared) ?? await _bundleFromSharedFiles(files);
    if (!mounted) return;
    if (bundle != null) {
      _promptImport(bundle, key: shared);
      return;
    }
    // A shared Google My Maps link imports the whole map. Only the URL form
    // counts here (not a bare id), so ordinary shares never land in it.
    final mid = shared.contains('/maps/d/') ? parseMyMapsId(shared) : null;
    if (mid != null) {
      _promptMyMapsImport(mid, key: shared);
    } else {
      _openAddSheet(initialText: shared);
    }
  }

  Future<TripBundle?> _bundleFromSharedFiles(
    List<SharedMediaFile> files,
  ) async {
    if (kIsWeb) return null;
    for (final file in files) {
      final isJson =
          file.path.toLowerCase().endsWith('.json') ||
          file.mimeType == 'application/json';
      if (!isJson) continue;
      try {
        final bundle = TripShare.fromFileJson(
          await File(file.path).readAsString(),
        );
        if (bundle != null) return bundle;
      } catch (e) {
        debugPrint('shared file unreadable: $e');
      }
    }
    return null;
  }

  /// Joins the board behind [invite] (signing in first if needed), ignoring
  /// a duplicate delivery of the same link within a few seconds —
  /// receive_sharing_intent and app_links can both see one VIEW intent.
  Future<void> _openInvite(BoardInvite invite) async {
    if (!mounted) return;
    final key = '${invite.boardId}?${invite.code}';
    final now = DateTime.now();
    if (key == _lastInviteKey &&
        _lastInviteAt != null &&
        now.difference(_lastInviteAt!) < const Duration(seconds: 5)) {
      return;
    }
    _lastInviteKey = key;
    _lastInviteAt = now;
    await openBoardInvite(
      context,
      invite,
      onShowBoards: () {
        if (mounted) setState(() => _index = _foldersTab);
      },
    );
  }

  /// Shows the import preview for [bundle]; on confirm switches to Folders and
  /// reports what was added. [key] identifies the source so a duplicate
  /// delivery of the same link within a few seconds is ignored.
  Future<void> _promptImport(TripBundle bundle, {String? key}) {
    return _runImport(
      key: key,
      open: () => ImportSheet.show(context, bundle),
      describe: (result, places) =>
          'Imported ${result.added} $places into “${result.board.name}” '
          '(${result.alreadySaved} already saved)',
    );
  }

  /// Same flow for a Google My Maps map [mid]: load → preview → import.
  Future<void> _promptMyMapsImport(String mid, {String? key}) {
    return _runImport(
      key: key,
      open: () => MyMapsImportSheet.show(context, mid),
      describe: (result, places) =>
          'Imported ${result.added} $places into “${result.board.name}” '
          '(${result.alreadySaved} already saved)',
    );
  }

  /// Shared guard + result handling for both import sheets: ignores a
  /// duplicate delivery of [key] within a few seconds and stacked prompts;
  /// on success switches to Folders and shows [describe]'s SnackBar.
  Future<void> _runImport({
    required String? key,
    required Future<ImportResult?> Function() open,
    required String Function(ImportResult result, String places) describe,
  }) async {
    if (!mounted) return;
    final now = DateTime.now();
    if (_importInProgress) return;
    if (key != null &&
        key == _lastImportKey &&
        _lastImportAt != null &&
        now.difference(_lastImportAt!) < const Duration(seconds: 5)) {
      return;
    }
    _lastImportKey = key;
    _lastImportAt = now;
    _importInProgress = true;
    // Captured before the sheet opens so the SnackBar has a valid messenger.
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await open();
      if (result == null || !mounted) return;
      setState(() => _index = _foldersTab);
      final places = result.added == 1 ? 'place' : 'places';
      messenger.showSnackBar(SnackBar(content: Text(describe(result, places))));
    } finally {
      _importInProgress = false;
    }
  }

  /// Manual fallback (works on web too): paste a shared link or message.
  Future<void> _importFromLinkDialog() async {
    final bundle = await ImportLinkDialog.show(context);
    if (bundle != null && mounted) await _promptImport(bundle);
  }

  /// ＋ sheet → Import a list → From Google My Maps: paste a link, then preview.
  Future<void> _importFromMyMapsDialog() async {
    final mid = await MyMapsLinkDialog.show(context);
    if (mid != null && mounted) await _promptMyMapsImport(mid);
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    _linkSub?.cancel();
    _mapFocus.dispose();
    _filters.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Every tab (and the place pages opened from them) reaches the map's
    // per-place "Show on map" through this scope.
    return ShowPlaceOnMap(
      onShow: _showPlaceOnMap,
      child: _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final showAppBar = _index != _mapTab;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: !showAppBar,
      appBar: showAppBar
          ? AppBar(
              title: const Text('Folders'),
              actions: const [
                // The theme picker lives in the account sheet (Appearance).
                AccountButton(),
                SizedBox(width: AppSpace.xs),
              ],
            )
          : null,
      // The install hint sits just above the tab bar: visible on every tab
      // and clear of the map's search pill at the top.
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _index,
              children: [
                MapScreen(
                  onAddFind: _openAddFind,
                  focus: _mapFocus,
                  filters: _filters,
                ),
                BoardsScreen(
                  onShowOnMap: _showBoardOnMap,
                  onImportTripLink: _importFromLinkDialog,
                  onImportMyMaps: _importFromMyMapsDialog,
                  onAddFind: _openAddFind,
                ),
              ],
            ),
          ),
          if (_showInstallHint)
            InstallHintBanner(onDismiss: _dismissInstallHint),
        ],
      ),
      // One add entry for the whole app: it never changes the selected tab.
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: SizedBox(
        width: 60,
        height: 60,
        child: FloatingActionButton(
          tooltip: 'Add a place',
          onPressed: _openAddFind,
          elevation: 4,
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          child: const Icon(Icons.add, size: 28),
        ),
      ),
      bottomNavigationBar: _bottomBar(context),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BottomAppBar(
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      height: 72,
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Expanded(
            child: _NavTab(
              label: 'Map',
              icon: Icons.map_outlined,
              selectedIcon: Icons.map,
              selected: _index == _mapTab,
              onTap: () => setState(() => _index = _mapTab),
            ),
          ),
          // Room for the docked ＋.
          const SizedBox(width: 88),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                PlaceStore.instance.places,
                BoardStore.instance.boards,
              ]),
              builder: (context, _) => _NavTab(
                label: 'Folders',
                icon: Icons.folder_outlined,
                selectedIcon: Icons.folder,
                selected: _index == _foldersTab,
                badgeCount: _inboxCount(),
                onTap: () => setState(() => _index = _foldersTab),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Places that sit in no folder (the Inbox), shown as the Folders badge.
  int _inboxCount() {
    final inbox = inboxBoard(
      PlaceStore.instance.places.value,
      BoardStore.instance.boards.value,
    );
    if (inbox == null) return 0;
    return {for (final section in inbox.sections) ...section.placeIds}.length;
  }

  /// Switches to the map tab, then asks it to show folder [boardKey].
  void _showBoardOnMap(String boardKey) {
    setState(() => _index = _mapTab);
    _mapFocus.showBoard(boardKey);
  }

  /// Switches to the map tab, then asks it to fly to [place] and open its
  /// preview card.
  void _showPlaceOnMap(Place place) {
    setState(() => _index = _mapTab);
    _mapFocus.showPlace(
      placeId: place.id,
      name: place.name,
      location: place.location,
    );
  }

  /// Zero-arg wrapper so [MapScreen]'s `VoidCallback onAddFind` can call
  /// [_openAddSheet], which takes an optional `initialText` (used by the
  /// share-intake flow above).
  void _openAddFind() => _openAddSheet();

  Future<void> _openAddSheetWithImage(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      if (mounted) _openAddSheet(initialImage: bytes);
    } catch (e) {
      debugPrint('shared image unreadable: $e');
    }
  }

  /// The ＋ sheet's "Import a list": trip link or Google My Maps.
  Future<void> _openImport() async {
    final source = await showModalBottomSheet<_ImportSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('From a shared trip link'),
              onTap: () => Navigator.pop(context, _ImportSource.tripLink),
            ),
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: const Text('From Google My Maps'),
              onTap: () => Navigator.pop(context, _ImportSource.myMaps),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    switch (source) {
      case _ImportSource.tripLink:
        await _importFromLinkDialog();
      case _ImportSource.myMaps:
        await _importFromMyMapsDialog();
    }
  }

  void _openAddSheet({
    String initialText = '',
    bool autoExtract = false,
    Uint8List? initialImage,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: AddFindSheet(
          initialText: initialText,
          autoExtract: autoExtract,
          initialImage: initialImage,
          onImportList: _openImport,
        ),
      ),
    );
  }
}

/// Entries of the ＋ sheet's "Import a list" chooser.
enum _ImportSource { tripLink, myMaps }

/// One bottom-bar destination: an icon in a pill indicator (filled when
/// selected) over a 12sp label, with an optional count [Badge].
class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    Widget glyph = Icon(
      selected ? selectedIcon : icon,
      color: selected ? scheme.primary : color,
    );
    if (badgeCount > 0) {
      glyph = Badge(label: Text('$badgeCount'), child: glyph);
    }
    return Semantics(
      button: true,
      selected: selected,
      label: badgeCount > 0 ? '$label, $badgeCount in Inbox' : label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        // Shaped ink: the web build otherwise leaves a hard grey rectangle
        // (hover/focus) over half the bar after a click.
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? scheme.primaryContainer : null,
                  borderRadius: AppRadius.mdAll,
                ),
                child: glyph,
              ),
              const SizedBox(height: AppSpace.xs / 2),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
