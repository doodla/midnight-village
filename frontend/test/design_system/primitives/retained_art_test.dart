import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/retained_art.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';

class _Label extends RetainedArt {
  const _Label(this.name);

  final String name;

  @override
  bool sameDrawing(_Label previous) => previous.name == name;

  @override
  Widget draw(BuildContext context) =>
      Text('$name ${Directionality.of(context).name}');
}

void main() {
  testWidgets(
    'same inputs reuse the drawing until inherited or own data changes',
    (tester) async {
      Future<Widget> show(String name, TextDirection direction) async {
        await tester.pumpWidget(
          Directionality(textDirection: direction, child: _Label(name)),
        );
        return tester.widget(find.byType(Text));
      }

      final first = await show('Ana', TextDirection.ltr);
      expect(await show('Ana', TextDirection.ltr), same(first));
      await show('Ana', TextDirection.rtl);
      expect(find.text('Ana rtl'), findsOneWidget);
      await show('Ben', TextDirection.rtl);
      expect(find.text('Ben rtl'), findsOneWidget);
      expect(find.text('Ana rtl'), findsNothing);
    },
  );

  testWidgets('retained night card uses the latest tap, then disables it', (
    tester,
  ) async {
    final taps = <int>[];
    Future<void> show(int? turn) async {
      await pumpSkinned(
        tester,
        FaceDownCard(
          ownerName: 'Ana',
          semanticLabel: 'Ana',
          onTap: turn == null ? null : () => taps.add(turn),
        ),
      );
      await tester.pump();
    }

    await show(1);
    await show(2);
    await pressLikeAFinger(tester, find.byType(FaceDownCard));
    await tester.pump();
    expect(taps, [2]);
    await show(null);
    await pressLikeAFinger(tester, find.byType(FaceDownCard));
    await tester.pump();
    expect(taps, [2]);
  });
}
