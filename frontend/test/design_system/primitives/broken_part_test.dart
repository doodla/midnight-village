import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/broken_part.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';

class _Breaks extends StatelessWidget {
  const _Breaks();

  @override
  Widget build(BuildContext context) => throw StateError('broken');
}

void main() {
  late int startedOver;
  late ErrorWidgetBuilder before;

  setUp(() {
    startedOver = 0;
    before = ErrorWidget.builder;
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    ErrorWidget.builder = (_) => BrokenPart(startOver: () => startedOver++);
    await pumpSkinned(tester, child);
    expect(tester.takeException(), isStateError);
    await tester.pump(const Duration(seconds: 1));
    ErrorWidget.builder = before;
  }

  testWidgets('a screen that broke offers "Try again", and nothing is tried by '
      'itself', (tester) async {
    await pump(tester, const SizedBox.expand(child: _Breaks()));
    await tester.pump(const Duration(minutes: 5));
    expect(startedOver, 0);

    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await tester.pump(const Duration(seconds: 1));
    expect(startedOver, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a small part that broke is left out; the rest goes on', (
    tester,
  ) async {
    await pump(
      tester,
      const Column(
        children: [
          Text('Ana'),
          SizedBox(height: 40, child: _Breaks()),
          Text('Ben'),
        ],
      ),
    );
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
  });

  testWidgets('a sign that cannot be drawn either draws nothing, once', (
    tester,
  ) async {
    var signs = 0;
    ErrorWidget.builder = (_) {
      signs++;
      return BrokenPart(startOver: () {});
    };
    // No skin above it: its lantern and its scrap throw.
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: _Breaks()),
    );
    await tester.pump(const Duration(seconds: 1));
    ErrorWidget.builder = before;
    expect(tester.takeException(), isNotNull);
    expect(signs, inInclusiveRange(2, 4));
    expect(find.text(BannerCopy.tryAgain), findsNothing);
  });
}
