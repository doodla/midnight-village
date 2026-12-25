import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rebuilt_for_nothing.dart';

/// [RebuiltForNothing] tells a part that changed from one that did not.
void main() {
  Widget words(String text) => Text(text, textDirection: TextDirection.ltr);
  const sized = Size.square(10);

  for (final (what, before, after, nothing) in [
    ('the same words', words('a'), words('a'), true),
    ('other words', words('a'), words('b'), false),
    (
      'the same colour',
      Container(color: const Color(0xFF000000)),
      Container(color: const Color(0xFF000000)),
      true,
    ),
    (
      'another colour',
      Container(color: const Color(0xFF000000)),
      Container(color: const Color(0xFFFF0000)),
      false,
    ),
    (
      'another picture',
      const Image(image: AssetImage('a'), errorBuilder: _none),
      const Image(image: AssetImage('b'), errorBuilder: _none),
      false,
    ),
    (
      'another size',
      Center(child: Container(width: 1)),
      Center(child: Container(width: 2)),
      false,
    ),
  ]) {
    testWidgets('$what: ${nothing ? 'for nothing' : 'not for nothing'}', (
      tester,
    ) async {
      final count = RebuiltForNothing()..start();
      addTearDown(count.stop);
      final shows = ValueNotifier(before);
      addTearDown(shows.dispose);
      await tester.pumpWidget(
        SizedBox.fromSize(
          size: sized,
          child: ValueListenableBuilder(
            valueListenable: shows,
            builder: (_, child, _) => child,
          ),
        ),
      );
      count.take();
      shows.value = after;
      await tester.pump();
      final taken = count.take();
      expect(taken.built, greaterThan(0));
      expect(taken.nothing, nothing ? taken.built : 0);
    });
  }
}

Widget _none(BuildContext _, Object _, StackTrace? _) => const SizedBox();
