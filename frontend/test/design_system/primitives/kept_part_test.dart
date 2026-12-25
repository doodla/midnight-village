import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/kept_part.dart';

/// A kept part is built when what it shows changes, and only then.
void main() {
  var built = 0;
  Widget words(BuildContext context, Object? shows) {
    built++;
    return Text('$shows', textDirection: TextDirection.ltr);
  }

  setUp(() => built = 0);

  Future<void> show(
    WidgetTester tester,
    Object? shows, {
    DrawPart<Object?>? by,
  }) => tester.pumpWidget(KeptPart<Object?>(shows: shows, build: by ?? words));

  testWidgets('the same value, even a new one, builds nothing', (tester) async {
    for (final (one, same) in [
      ('a', String.fromCharCode(97)),
      ((1, 'a'), (1, 'a')),
      ([1, 2], [1, 2]),
      ({1, 2}, {2, 1}),
      ({'a': 1}, {'a': 1}),
      (null, null),
    ]) {
      await show(tester, one);
      final before = built;
      await show(tester, same);
      expect(built, before, reason: '$one');
    }
  });

  testWidgets('another value is on the screen at once', (tester) async {
    for (final (one, other) in [
      ('a', 'b'),
      ((1, 'a'), (1, 'b')),
      ([1, 2], [2, 1]),
      ({1, 2}, {1, 3}),
      ({'a': 1}, {'a': 2}),
      (null, 1),
    ]) {
      await show(tester, one);
      await show(tester, other);
      expect(find.text('$other'), findsOneWidget);
    }
  });

  testWidgets('a list inside a record is the same only when it is that list', (
    tester,
  ) async {
    await show(tester, ([1], 'a'));
    await show(tester, ([1], 'a'));
    expect(built, 2);
  });

  testWidgets('another way of drawing the same value draws it anew', (
    tester,
  ) async {
    await show(tester, 'a');
    await show(
      tester,
      'a',
      by: (_, shows) => Text('not $shows', textDirection: TextDirection.ltr),
    );
    expect(find.text('not a'), findsOneWidget);
  });

  testWidgets('what a part reads of its surroundings still reaches it', (
    tester,
  ) async {
    Widget wide(BuildContext context, Object? shows) => Text(
      '$shows ${MediaQuery.sizeOf(context).width}',
      textDirection: TextDirection.ltr,
    );
    final part = KeptPart<Object?>(shows: 'a', build: wide);
    for (final width in [10.0, 20.0]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: Size(width, 1)),
          child: part,
        ),
      );
      expect(find.text('a $width'), findsOneWidget);
    }
  });

  testWidgets('a page builds the parts that show what changed, and nothing '
      'between them', (tester) async {
    var between = 0;
    final page = Builder(
      builder: (_) {
        between++;
        return Column(
          children: [
            PartOf(read: ((int, int) page) => page.$1, build: words),
            PartOf(
              read: ((int, int) page) => page.$2,
              build: (_, shows) =>
                  Text('second $shows', textDirection: TextDirection.ltr),
            ),
          ],
        );
      },
    );
    await tester.pumpWidget(PageOf(page: (1, 1), child: page));
    await tester.pumpWidget(PageOf(page: (1, 2), child: page));
    expect((between, built), (1, 1));
    expect(find.text('second 2'), findsOneWidget);
    await tester.pumpWidget(PageOf(page: (3, 2), child: page));
    expect(find.text('3'), findsOneWidget);
    expect((between, built), (1, 2));
  });
}
