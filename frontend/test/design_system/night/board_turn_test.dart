import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/finger.dart';
import '../../helpers/screen_sweep.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';

// The night board through a whole turn on the short phones: the button's label
// takes a second line, a choose is not sent and is sent again, and the
// Doppelganger's look gives way to the turn of her copy. The seats stay what
// they were, where they were.

const _widest = {
  'Ana': 'Christopherina Woods',
  'Ben': 'Maximiliano',
  'Cleo': 'Philippa Ravenscroft',
  'Dev': 'Esmeralda',
  'Esme': 'Bartholomew Longname',
  'Hana': 'Rosalind Fairweather',
  'Ida': 'Wilhelmina Thornbury',
};

/// [me]'s table at [seats], its players renamed by [names].
Map<String, dynamic> _table(
  Map<String, dynamic> me,
  int seats,
  Map<String, String> names,
) => tableOf(me, add: seats - NightSeat.seatsOf(me).length, rename: names);

Future<BoardHarness> _pump(
  WidgetTester tester,
  Map<String, dynamic> me, {
  required Size phone,
  double text = 1,
}) async {
  final board = BoardHarness(me, dress: Dress.paper);
  await board.pump(tester);
  sweepPhone(tester, phone);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pump();
  await tester.pump();
  return board;
}

/// The friends on the board, top to bottom.
List<FaceDownCard> _friends(WidgetTester tester) => [
  for (final c in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (c.ownerName != null && c.ownerName != NightCopy.you) c,
];

/// What the friends are drawn as, and how many to a row.
String _seats(WidgetTester tester) {
  final rows = <double, int>{};
  for (final c in _friends(tester)) {
    final top = tester.getTopLeft(find.byWidget(c)).dy.roundToDouble();
    rows[top] = (rows[top] ?? 0) + 1;
  }
  final kinds = {
    for (final c in _friends(tester)) c.signOnly ? 'signs' : 'cards',
  };
  return '${kinds.join(' and ')} in ${rows.values.join(' + ')}';
}

void main() {
  for (final (phone, seats, named, names) in const [
    (Size(375, 553), 10, 'long', longNames),
    (Size(360, 600), 10, 'the widest', _widest),
    (Size(360, 560), 9, 'long', longNames),
    (Size(320, 568), 9, 'the widest', _widest),
  ]) {
    for (final text in const [1.0, 1.3]) {
      for (final (viewer, picks) in const [
        (Viewer.seer, 1),
        (Viewer.robber, 1),
        (Viewer.troublemaker, 2),
        (Viewer.doppelganger, 1),
      ]) {
        testWidgets('${viewer.name}, $seats $named names on a '
            '${phone.width.round()} x ${phone.height.round()} phone, text '
            'x$text: signs or cards and their rows are the same all turn', (
          tester,
        ) async {
          final board = await _pump(
            tester,
            _table(viewer.nightMe, seats, names),
            phone: phone,
            text: text,
          );
          final atRest = _seats(tester);
          void same(String when) =>
              expect(_seats(tester), atRest, reason: '${viewer.name}, $when');

          Future<void> turn(String whose, int picks) async {
            same('$whose board at rest');
            final longest = [for (final c in _friends(tester)) c.ownerName!]
              ..sort((a, b) => b.length - a.length);
            for (final name in longest.take(picks)) {
              await pressLikeAFinger(tester, card(name));
              await tester.pump();
              same('$whose pick of $name');
            }
            board.answer = () async => ChooseAnswer.notSent;
            await pressLikeAFinger(tester, find.byType(PrimaryButton));
            await tester.pump();
            expect(find.text(BannerCopy.tryAgain), findsOneWidget);
            same('$whose choose not sent');
            board.answer = () async => ChooseAnswer.taken;
            await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
            await tester.pump();
            expect(find.text(BannerCopy.tryAgain), findsNothing);
            same('$whose choose sent again');
          }

          await turn('the', picks);
          if (viewer == Viewer.doppelganger) {
            final title = board.prompt.kind.title;
            board.show(
              _table(Viewer.doppelgangerFollowUp.nightMe, seats, names),
            );
            expect(board.prompt.kind.title, isNot(title));
            await tester.pumpWidget(board.build());
            await tester.pump();
            await pressAtLikeAFinger(tester, const Offset(10, 300));
            await tester.pump();
            await turn("her copy's", 1);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('"You" held is read at the phone\'s own text size, on a board '
      'whose words had to be smaller as on one with room', (tester) async {
    const text = 1.3;

    /// The sizes the held face's words are drawn at, and the board's names.
    Future<(Set<double>, double)> held(int seats, Map<String, String> names) =>
        _held(tester, _table(Viewer.robber.nightMe, seats, names), text);
    final (roomy, _) = await held(7, const {});
    final (full, name) = await held(10, longNames);
    expect(
      name,
      lessThan(text),
      reason: 'the board had room for the larger words: this proves nothing',
    );
    expect(roomy, isNotEmpty);
    expect(full, roomy);
  });
}

/// On a short phone with [text]: the sizes "You" held is written in, and how
/// much larger the friends' names are than the phone's own text.
Future<(Set<double>, double)> _held(
  WidgetTester tester,
  Map<String, dynamic> me,
  double text,
) async {
  const phone = Size(375, 553);
  await _pump(tester, me, phone: phone, text: text);
  Iterable<RenderParagraph> words(Finder of) => tester.renderObjectList(
    find.descendant(of: of, matching: find.byType(RichText)),
  );
  final friend = words(find.byWidget(_friends(tester).first)).first;
  final hold = await tester.startGesture(
    tester.getCenter(find.byKey(OwnNightCard.boardKey)),
  );
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(seconds: 1));
  final sizes = {
    for (final p in words(find.byType(HeldFace)))
      if (p.text.style?.fontSize case final size?) p.textScaler.scale(size),
  };
  await hold.up();
  await tester.pump(const Duration(seconds: 1));
  return (sizes, friend.textScaler.scale(1));
}
