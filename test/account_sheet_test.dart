// The account sheet: the app's settings (Appearance, food-type rescan) and the
// guest caveat shown before signing in.
import 'package:cheaptripchip/data/board_store.dart';
import 'package:cheaptripchip/data/local_repositories.dart';
import 'package:cheaptripchip/data/place_store.dart';
import 'package:cheaptripchip/screens/account_sheet.dart';
import 'package:cheaptripchip/screens/home_shell.dart';
import 'package:cheaptripchip/theme/theme_controller.dart';
import 'package:cheaptripchip/theme/theme_toggle_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PlaceStore.instance.bindRepository(LocalPlaceRepository());
    BoardStore.instance.bindRepository(LocalBoardRepository());
    await Future<void>.delayed(Duration.zero);
  });

  // ThemeController is a singleton — don't leak a mode into other tests.
  tearDown(() => ThemeController.instance.value = ThemeMode.system);

  Future<void> openAccountSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: HomeShell(showFirstRunPrompts: false)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomAppBar),
        matching: find.text('Folders'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
  }

  testWidgets('Appearance picks System / Light / Dark and persists it', (
    tester,
  ) async {
    await openAccountSheet(tester);
    expect(find.text('Appearance'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(ThemeController.instance.value, ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_mode'), 'dark');

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(ThemeController.instance.value, ThemeMode.system);
  });

  testWidgets(
    'no theme toggle in the app bar or a Settings section in the Filters drawer',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: HomeShell(showFirstRunPrompts: false)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomAppBar),
          matching: find.text('Folders'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ThemeToggleButton), findsNothing);

      // The Folders tab has no Filters drawer; the map's drawer holds filters
      // only — no Settings footer, no theme toggle.
      await tester.tap(
        find.descendant(
          of: find.byType(BottomAppBar),
          matching: find.text('Map'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsNothing);
      expect(find.text('Re-scan food types'), findsNothing);
      expect(find.byType(ThemeToggleButton), findsNothing);
    },
  );

  testWidgets('Settings: "Re-scan food types" lives in the account sheet', (
    tester,
  ) async {
    await openAccountSheet(tester);
    await tester.ensureVisible(find.text('Re-scan food types'));
    await tester.tap(find.text('Re-scan food types'));
    await tester.pump();
    await tester.pump();
    // Mock data's only restaurant has no stored type — nothing to refine.
    expect(find.text('Food types are up to date'), findsOneWidget);
  });

  testWidgets('guest caveat shows before sign-in', (tester) async {
    await openAccountSheet(tester);
    // Firebase isn't configured under test: the not-set-up state, which is
    // still signed out.
    expect(find.text(kGuestFindsCaveat), findsOneWidget);
  });
}
