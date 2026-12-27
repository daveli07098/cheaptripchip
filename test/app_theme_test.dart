import 'package:cheaptripchip/models/place.dart';
import 'package:cheaptripchip/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no text style below 12 px, in either theme', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final t = theme.textTheme;
      for (final style in [
        t.displaySmall,
        t.headlineSmall,
        t.titleLarge,
        t.titleMedium,
        t.titleSmall,
        t.bodyLarge,
        t.bodyMedium,
        t.bodySmall,
        t.labelLarge,
        t.labelMedium,
        t.labelSmall,
      ]) {
        expect(style!.fontSize, greaterThanOrEqualTo(12));
      }
    }
  });

  test('primary per brightness; AppColors registered on both themes', () {
    expect(AppTheme.light.colorScheme.primary, AppTheme.coral);
    expect(AppTheme.dark.colorScheme.primary, AppTheme.coralOnDark);
    expect(AppTheme.light.extension<AppColors>(), AppColors.light);
    expect(AppTheme.dark.extension<AppColors>(), AppColors.dark);
  });

  test('food and cafe have distinct category icons', () {
    expect(AppTheme.categoryIcon(PlaceCategory.food), Icons.restaurant);
    expect(AppTheme.categoryIcon(PlaceCategory.cafe), Icons.local_cafe);
  });

  testWidgets('AppColors.of falls back by brightness without the extension', (
    tester,
  ) async {
    late AppColors colors;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(
          builder: (context) {
            colors = AppColors.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(colors, AppColors.dark);
  });

  testWidgets('chips are 36 px tall', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: FilterChip(label: const Text('Cafe'), onSelected: (_) {}),
          ),
        ),
      ),
    );
    final chipSurface = find
        .descendant(
          of: find.byType(FilterChip),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getSize(chipSurface).height, 36);
  });
}
