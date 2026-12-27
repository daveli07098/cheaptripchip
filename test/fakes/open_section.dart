import 'package:flutter_test/flutter_test.dart';

/// Expands the place page's collapsible section titled [title] (About is
/// open by default; Details, My review / Ratings and Original caption
/// start collapsed).
Future<void> openSection(WidgetTester tester, String title) async {
  final header = find.text(title);
  await tester.ensureVisible(header);
  await tester.pumpAndSettle();
  await tester.tap(header);
  await tester.pumpAndSettle();
}
