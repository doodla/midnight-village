import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/board/pick_card.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart'
    show BoardKeep;
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../helpers/finger.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

final _own = find.byKey(BoldNight.ownKey);
final _front = find.byType(OwnFront);

Finder _card(String name) => find.byWidgetPredicate(
  (widget) => widget is BoardTouch && widget.name == name,
  description: 'the card of $name',
);

int _friend(Map<String, dynamic> me, String name) =>
    NightSeat.seatsOf(me).firstWhere((seat) => seat.name == name).id;

Map<String, dynamic> _turn(String role) =>
    tenLong(recordedMe('me_choose_prompt_$role'));

Future<BoldHarness> _up(
  WidgetTester tester,
  String role, {
  Size size = const Size(411, 915),
  bool? told,
}) async {
  final board = BoldHarness(_turn(role), hour: BoardHour.night, told: told);
  await board.pump(tester, size: size);
  return board;
}

/// A press in the middle of the card itself, above its sign.
Finder _piece(String name) =>
    find.descendant(of: _card(name), matching: find.byType(BoardPiece)).first;

Future<void> _tap(WidgetTester tester, String name) async {
  final at = tester.getRect(_piece(name));
  await pressAtLikeAFinger(tester, at.topCenter + const Offset(0, 24));
  await tester.pumpAndSettle();
}

void main() {
  const roles = [
    'seer',
    'robber',
    'troublemaker',
    'drunk',
    'doppelganger_look',
    'werewolf_lone',
    'villager',
  ];
  for (final role in roles) {
    testWidgets('$role: the same taps are the same choice as on today\'s '
        'board', (tester) async {
      final told = <bool, (List<List<NightPick>>, List<List<NightPick>>)>{};
      final lifted = <bool, List<int>>{true: [], false: []};
      for (final today in [true, false]) {
        final board = BoldHarness(_turn(role), hour: BoardHour.night)
          ..today = today;
        final prompt = ChoosePrompt.fromMe(board.me);
        final names = [
          for (final seat in NightSeat.seatsOf(board.me))
            if (seat.id != selfIn(board.me)) seat.name,
          for (var i = 0; i < 3; i++) centerName(i),
          // A sleeper's tap on their own card only looks at it.
          if (!prompt.sleeps) NightCopy.you,
        ];
        await board.first(tester);
        await board.unpack(tester, away: today);
        final random = Random(7);
        for (var i = 0; i < 25; i++) {
          final name = names[random.nextInt(names.length)];
          if (!today && name != NightCopy.you) {
            await _tap(tester, name);
          } else {
            await pressLikeAFinger(tester, switch ((name, today)) {
              (NightCopy.you, true) => find.byType(OwnNightCard),
              (NightCopy.you, false) => _own,
              _ => find.byWidgetPredicate(
                (w) => w is FaceDownCard && w.semanticLabel == name,
              ),
            });
            await tester.pumpAndSettle();
          }
          lifted[today]!.add(
            today
                ? tester
                      .widgetList<FaceDownCard>(find.byType(FaceDownCard))
                      .where((card) => card.selected)
                      .length
                : tester
                      .widgetList<PickCard>(find.byType(PickCard))
                      .where((card) => card.picked)
                      .length,
          );
        }
        final button = find.byType(PrimaryButton);
        if (button.evaluate().isNotEmpty) {
          await pressLikeAFinger(tester, button);
          await tester.pumpAndSettle();
        }
        told[today] = ([...board.tapped], [...board.sent]);
        await tester.pumpWidget(const SizedBox());
        await away(tester);
      }
      // A sleeper's taps only make the card bob.
      expect(told[true]!.$1.isEmpty, role == 'villager');
      expect('${told[false]}', '${told[true]}');
      expect(lifted[false], lifted[true]);
    });
  }

  List<String> said(WidgetTester tester) => [
    for (final text in tester.widgetList<RichText>(
      find.descendant(
        of: find.byType(HeldFace),
        matching: find.byType(RichText),
      ),
    ))
      text.text.toPlainText(),
  ];

  /// What today's board says on the own card, and the painted one, each held
  /// after what [then] tells a board that stands.
  Future<(List<String>, List<String>)> heldOnBoth(
    WidgetTester tester,
    String role,
    void Function(BoldHarness board) then,
  ) async {
    final words = <List<String>>[];
    for (final today in [true, false]) {
      final board = BoldHarness(_turn(role), hour: BoardHour.night)
        ..today = today;
      await board.first(tester);
      await board.unpack(tester, away: today);
      // The choice goes first: what it changes must not hide an old face.
      await board.tell(tester, () => board.choose = ChooseState.sending);
      await tester.pump(const Duration(seconds: 1));
      await board.tell(tester, () => then(board));
      await tester.pump(const Duration(seconds: 1));
      final finger = await tester.startGesture(
        tester.getCenter(today ? find.byType(OwnNightCard) : _own),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      words.add(said(tester));
      await finger.up();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
      await away(tester);
    }
    return (words.first, words.last);
  }

  testWidgets('a Robber who keeps reads on the held card what today\'s board '
      'says, not the instructions of before', (tester) async {
    final (today, painted) = await heldOnBoth(tester, 'robber', (board) {
      board.choose = ChooseState.landed;
      board.took = const {};
      board.me = {
        ...board.me,
        'night_results': [
          {
            'wave': 2,
            'action_type': 'skip',
            'revealed_info': {'nothing_chosen': true},
          },
        ],
      };
    });
    expect(today, isNotEmpty);
    expect(painted, today);
  });

  testWidgets('a board that begins with the whole choice made stays for its '
      'result', (tester) async {
    final me = _turn('robber');
    final board = BoldHarness({
      ...me,
      'action_prompt': {
        ...me['action_prompt'] as Map<String, dynamic>,
        'picks': [
          {'player_id': _friend(me, 'Jo')},
        ],
      },
    }, hour: BoardHour.night);
    await board.pump(tester);
    expect(board.keeps, [BoardKeep.coming]);
  });

  testWidgets('a picked card wears the tick, and the ones that cannot join it '
      'step back; the own card never does', (tester) async {
    await _up(tester, 'seer');
    expect(find.byType(PaperMark), findsNothing);
    await _tap(tester, 'Jo');
    expect(
      find.descendant(of: _card('Jo'), matching: find.byType(PaperMark)),
      findsOneWidget,
    );
    Shade shade(Finder within) => tester
        .widget<BoardPiece>(
          find.descendant(of: within, matching: find.byType(BoardPiece)).first,
        )
        .shade;
    expect(shade(_card('Jo')), Shade.none);
    expect(shade(_card('Gus')), Shade.instead, reason: 'a tap switches');
    expect(shade(_card(centerName(0))), Shade.instead);
    expect(shade(find.byType(HandCard)), Shade.none);
  });

  testWidgets('a card no tap can take is darker than one a tap switches to', (
    tester,
  ) async {
    await _up(tester, 'troublemaker');
    Shade shade(String name) => tester.widget<BoardPiece>(_piece(name)).shade;
    expect(shade(centerName(1)), Shade.none, reason: 'nothing before a pick');
    await _tap(tester, 'Jo');
    expect(shade(centerName(1)), Shade.shut);
    expect(shade('Gus'), Shade.none);
    await _tap(tester, 'Gus');
    expect(shade('Ida'), Shade.instead);
  });

  for (final size in const [Size(320, 568), Size(360, 640), Size(411, 915)]) {
    testWidgets('a finger on either end of a name takes that friend, on '
        '${size.width.round()}', (tester) async {
      final board = await _up(tester, 'robber', size: size);
      for (final seat in NightSeat.seatsOf(board.me)) {
        if (seat.id == selfIn(board.me)) continue;
        final paper = tester.getRect(
          find.descendant(
            of: _card(seat.name),
            matching: find.byType(BoardSign),
          ),
        );
        for (final at in [
          paper.centerLeft + const Offset(6, 0),
          paper.centerRight - const Offset(6, 0),
        ]) {
          board.tapped.clear();
          await pressAtLikeAFinger(tester, at);
          await tester.pumpAndSettle();
          expect(board.tapped, hasLength(1), reason: '${seat.name} at $at');
          final picks = board.tapped.single;
          if (picks.isNotEmpty) expect(picks, [PlayerPick(seat.id)]);
        }
      }
    });
  }

  testWidgets('a card told to a player is put away by a tap anywhere, which '
      'picks nobody; the next tap does', (tester) async {
    final board = await _up(tester, 'seer', told: false);
    await board.tell(tester, () => board.told = true);
    await tester.pumpAndSettle();
    expect(_front, findsOneWidget);
    expect(board.keeps.last, BoardKeep.open);
    await _tap(tester, 'Ida');
    expect(_front, findsNothing);
    expect(board.tapped, isEmpty);
    await _tap(tester, 'Ida');
    expect(board.tapped, [
      [PlayerPick(_friend(board.me, 'Ida'))],
    ]);
  });

  testWidgets('an open card takes the finger on it, and goes', (tester) async {
    final board = await _up(tester, 'villager');
    await pressLikeAFinger(tester, _own);
    await tester.pump(HandCard.way);
    expect(_front, findsOneWidget);
    // Right over Jo's card.
    await pressAtLikeAFinger(tester, tester.getCenter(_piece('Jo')));
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    expect(find.byKey(const ValueKey(1)), findsNothing, reason: 'Jo is still');

    // One in sight beside it answers itself, and the open one goes.
    await pressLikeAFinger(tester, _own);
    await tester.pump(HandCard.way);
    await _tap(tester, 'Ida');
    expect(_front, findsNothing);
    expect(
      find.descendant(
        of: _card('Ida'),
        matching: find.byKey(const ValueKey(1)),
      ),
      findsOneWidget,
    );
    expect(board.tapped, isEmpty);
  });

  testWidgets('a finger that rests on the board keeps the card being read', (
    tester,
  ) async {
    await _up(tester, 'villager');
    await pressLikeAFinger(tester, _own);
    await tester.pump(HandCard.way);
    final finger = await tester.startGesture(const Offset(205, 800));
    await tester.pump(const Duration(seconds: 60));
    expect(_front, findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
  });

  testWidgets('a card looked at goes by itself in the next turn: a late tap '
      'picks nobody, the next one does', (tester) async {
    final board = await _up(tester, 'window1_sleeper');
    await pressLikeAFinger(tester, _own);
    await tester.pump(HandCard.way);
    await board.tell(tester, () => board.me = _turn('robber'));
    expect(_front, findsOneWidget);
    bool put() =>
        tester.widget<HandCard>(find.byType(HandCard)).open.status ==
        AnimationStatus.reverse;
    for (var i = 0; !put(); i++) {
      if (i == 6000) fail('it never went');
      await tester.pump(const Duration(milliseconds: 10));
    }
    final ida = tester.getRect(_piece('Ida')).topCenter + const Offset(0, 24);
    await pressAtLikeAFinger(tester, ida);
    expect(board.tapped, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    await pressAtLikeAFinger(tester, ida);
    expect(board.tapped, [
      [PlayerPick(_friend(board.me, 'Ida'))],
    ]);
  });

  testWidgets('a screen reader hears each card, and which is picked', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _up(tester, 'seer');
    SemanticsFinder node(String name) => find.semantics.byLabel(name);
    expect(
      node('Jo'),
      isSemantics(isButton: true, isSelected: false, hasTapAction: true),
    );
    tester.semantics.tap(node('Jo'));
    await tester.pumpAndSettle();
    expect(
      node('Jo'),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('"My night" is read out, and with a screen reader it stays until '
      'it is put away', (tester) async {
    final handle = tester.ensureSemantics();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await BoldHarness(
      recordedMe('me_choose_prompt_mason'),
      hour: BoardHour.night,
    ).pump(tester);
    tester.semantics.tap(find.semantics.byLabel(TalkCopy.myNight));
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    final face = tester.widget<OwnFront>(_front).content;
    expect(
      find.semantics.byLabel(face.pages.map((page) => page.spoken).join(' ')),
      findsOne,
    );
    tester.semantics.tap(find.semantics.byLabel(RoleSheetCopy.close));
    await tester.pumpAndSettle();
    expect(_front, findsNothing);
    handle.dispose();
  });
}
