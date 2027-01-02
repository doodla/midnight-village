import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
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

class _Local extends StatefulWidget {
  const _Local();

  @override
  State<_Local> createState() => _LocalState();
}

class _LocalState extends State<_Local> with RetainedDrawing<_Local> {
  var number = 0;

  void count() => setState(() => number++);

  @override
  bool sameDrawing(_Local previous) => true;

  @override
  Widget draw(BuildContext context) => Text('$number');
}

void main() {
  testWidgets('local state changes and hot reload invalidate a drawing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: _Local()),
    );
    tester.state<_LocalState>(find.byType(_Local)).count();
    await tester.pump();
    final first = tester.widget(find.text('1'));
    tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
    await tester.pump();
    expect(tester.widget(find.text('1')), isNot(same(first)));
  });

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

  testWidgets('the clock line draws a small line that comes or goes alone', (
    tester,
  ) async {
    Future<void> show(String? over) async {
      await pumpSkinned(
        tester,
        ClockBanner(title: 'Take a card?', over: over, countdown: null),
      );
      await tester.pumpAndSettle();
    }

    await show(null);
    expect(find.text('You were the Robber'), findsNothing);
    await show('You were the Robber');
    expect(find.text('You were the Robber'), findsOneWidget);
    await show(null);
    expect(find.text('You were the Robber'), findsNothing);
  });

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
