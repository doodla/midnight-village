import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/kept.dart';

import '../../helpers/finger.dart';

void main() {
  testWidgets('it builds again only for what it says or what it reads above '
      'it, and always calls the newest', (tester) async {
    var built = 0;
    final called = <String>[];
    Future<void> show(
      String says,
      String from, {
      TextDirection way = TextDirection.ltr,
    }) => tester.pumpWidget(
      Directionality(
        textDirection: way,
        child: Kept<String>(
          says: says,
          from: from,
          builder: (context, now) {
            built++;
            return GestureDetector(
              onTap: () => called.add(now()),
              child: Text(says, textDirection: Directionality.of(context)),
            );
          },
        ),
      ),
    );

    await show('five players', 'first');
    await show('five players', 'second');
    expect(built, 1);
    await pressLikeAFinger(tester, find.byType(GestureDetector));
    expect(called, ['second']);

    await show('six players', 'third');
    expect(built, 2);
    expect(find.text('six players'), findsOneWidget);

    await show('six players', 'third', way: TextDirection.rtl);
    expect(built, 3);
    await pressLikeAFinger(tester, find.byType(GestureDetector));
    expect(called, ['second', 'third']);
  });
}
