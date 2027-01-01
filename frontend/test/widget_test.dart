import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:midnight_village/app.dart';
import 'package:midnight_village/design_system/feel/lost_fingers.dart';

void main() {
  testWidgets('App initializes smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const ProviderScope(child: App()));

    // Verify that the app renders without crashing.
    expect(find.byType(MaterialApp), findsOneWidget);
    // Every finger in the app is let go when the page goes away.
    expect(find.byType(LostFingers), findsOneWidget);
  });
}
