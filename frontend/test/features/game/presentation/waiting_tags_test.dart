import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/phone_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/square_foot.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/text_backing.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';

import '../../../../test_screens/shell_fixtures.dart';
import '../../../helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';
import '../../../helpers/truncated_text.dart';

const _small = Size(360, 640);

/// [sample] at ten with long names and [count] of them still to go: none;
/// one other; or everyone but one other, this phone's player among them.
Map<String, dynamic> _withPending(String sample, int count) {
  final me = sheet.tenLong(sheet.recordedMe(sample));
  final names = [for (final (name, _) in sheet.tenNames) name];
  final pending = switch (count) {
    0 => <String>{},
    1 => {names[1]},
    _ => {names.first, ...names.skip(2).take(count - 1)},
  };
  return sheet.pendingOnly(me, pending);
}

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Rect _part(WidgetTester tester, Object name) => tester.getRect(
  find.byWidgetPredicate((w) => w is ChangePart && w.name == name).first,
);

List<NameTag> _tags(WidgetTester tester) =>
    tester.widgetList<NameTag>(find.byType(NameTag)).toList();

Rect _rectOf(WidgetTester tester, Widget widget) =>
    tester.getRect(find.byWidget(widget));

/// The hourglass on [tag], whatever its state.
Rect _signOn(WidgetTester tester, NameTag tag) => tester.getRect(
  find.descendant(of: find.byWidget(tag), matching: find.byType(WaitingMark)),
);

Rect _nameOn(WidgetTester tester, NameTag tag) => tester.getRect(
  find.descendant(of: find.byWidget(tag), matching: find.text(tag.name)),
);

Future<(Rect, Rect)> _placesOf(
  WidgetTester tester,
  Map<String, dynamic> me,
  double textScale,
) async {
  final shell = await ShellSetup.pump(tester, me, textScale: textScale);
  await shell.settle(tester);
  final places = (
    _part(tester, ScreenPart.board),
    tester.getRect(find.byType(PrimaryButton)),
  );
  await shell.close(tester);
  return places;
}

/// Every clip above [piece] that takes some of it away.
List<String> _cutOff(WidgetTester tester, Finder piece) {
  final box = tester.renderObject<RenderBox>(piece);
  final cuts = <String>[];
  RenderObject child = box;
  for (var up = child.parent; up != null; up = up.parent) {
    final clip = up.describeApproximatePaintClip(child);
    if (clip != null) {
      final drawn = MatrixUtils.transformRect(
        box.getTransformTo(up),
        Offset.zero & box.size,
      );
      if (clip.intersect(drawn) != drawn) cuts.add('${up.runtimeType} $clip');
    }
    child = up;
  }
  return cuts;
}

void main() {
  // What the tags take is the whole table's from a stage's first frame, so the
  // card or the board and the button never move as players finish. The one
  // step is on 09, whose ballot does not fit here: once this phone has voted
  // and those still to vote fit on two lines, their tags take the board's
  // lower end (vote_last_waited_for_test.dart: once, not at every vote).
  const screens = {
    '04': ['me_look_stage', 'me_look_ready'],
    '08': ['me_discussion_choose_seer', 'me_talk_ready'],
    '09': ['me_voting_unpicked', 'me_voting_locked'],
  };
  for (final MapEntry(key: screen, value: samples) in screens.entries) {
    for (final textScale in [1.0, 1.6]) {
      testWidgets('$screen at text x$textScale: the board and the button '
          'stay put with 0, 1 and 9 still to go, before and after this '
          'phone is done', (tester) async {
        _phone(tester, _small);
        final places = <String, (Rect, Rect)>{};
        for (final sample in samples) {
          for (final count in [0, 1, 9]) {
            places['$sample, $count to go'] = await _placesOf(
              tester,
              _withPending(sample, count),
              textScale,
            );
          }
        }
        final (board, button) = places.values.first;
        for (final MapEntry(:key, value: (b, p)) in places.entries) {
          if (key == 'me_voting_locked, 1 to go') {
            expect(b.topLeft, board.topLeft, reason: '$key: the board');
            expect(b.bottom, lessThan(board.bottom), reason: key);
          } else {
            expect(b, board, reason: '$key: the board');
          }
          expect(p.bottom, button.bottom, reason: '$key: the button');
        }
      });
    }
  }

  // The hard case: ten long names on the smallest phone at the largest text.
  // Whoever is still to go is on the screen with no scroll and no tap: the
  // whole name, the hourglass off it, no two tags touching, clear of the deck
  // over them and of My night, which is whole too.
  for (final textScale in [1.0, 1.3, 1.6]) {
    testWidgets('08 at ten long names at 360x640 and text x$textScale: every '
        'tag and My night whole on the screen, nothing over a name', (
      tester,
    ) async {
      _phone(tester, _small);
      final shell = await ShellSetup.pump(
        tester,
        _withPending('me_talk_ready', 9),
        textScale: textScale,
      );
      await shell.settle(tester);
      final button = tester.getRect(find.byType(PrimaryButton));
      final note = tester.getRect(find.byType(SealedNote));
      final board = _part(tester, ScreenPart.board);
      expect(note.bottom, lessThan(board.bottom));
      final deck = tester.getRect(find.byType(SquareBoard));
      final piles = find.byType(DeckPile);
      for (final e in piles.evaluate()) {
        final pile = _rectOf(tester, e.widget);
        expect(deck.intersect(pile), pile, reason: 'the whole deck in view');
      }
      expect(
        find.descendant(
          of: find.byType(SquareBoard),
          matching: find.byType(Scrollable),
        ),
        findsNothing,
      );
      expect(board.bottom, lessThanOrEqualTo(button.top));
      final tags = _tags(tester);
      expect(
        {for (final t in tags) t.name},
        {for (final (name, _) in sheet.tenNames) name},
      );
      expect(truncatedText(tester), isEmpty);
      final drawn = [for (final t in tags) _rectOf(tester, t)];
      for (final (i, tag) in tags.indexed) {
        expect(board.intersect(drawn[i]), drawn[i], reason: tag.name);
        expect(drawn[i].bottom, lessThan(note.top), reason: tag.name);
        expect(tag.size, greaterThanOrEqualTo(ReadingFloor.act));
        for (var j = 0; j < i; j++) {
          expect(
            drawn[i].overlaps(drawn[j]),
            isFalse,
            reason: '${tag.name} and ${tags[j].name}',
          );
        }
        // Whatever its state, so also as it turns.
        expect(
          _signOn(tester, tag).left,
          greaterThan(_nameOn(tester, tag).right),
          reason: 'the hourglass on ${tag.name}',
        );
      }
      await shell.close(tester);
    });
  }

  testWidgets('08 at five: the tags read in seat order, over My night', (
    tester,
  ) async {
    _phone(tester, _small);
    final me = sheet.recordedMe('me_discussion_choose_seer');
    final shell = await ShellSetup.pump(tester, me);
    await shell.settle(tester);
    final rects = {for (final t in _tags(tester)) t.name: _rectOf(tester, t)};
    final read = rects.keys.toList()
      ..sort((a, b) {
        final top = rects[a]!.bottom - rects[b]!.bottom;
        return top.abs() > Space.sm
            ? top.sign.toInt()
            : rects[a]!.left.compareTo(rects[b]!.left);
      });
    expect(read, [for (final seat in sheet.fiveSeats) seat.name]);
    await shell.close(tester);
  });

  testWidgets('08: a tag keeps its place and its size whoever is ready or '
      'has left', (tester) async {
    _phone(tester, _small);
    Map<String, Rect> places() => {
      for (final t in _tags(tester)) t.name: _rectOf(tester, t),
    };
    await pumpTalkReady(tester);
    final open = places();
    await tester.pumpWidget(const SizedBox());
    await pumpTalkLastGone(tester);
    expect(places(), open);
    final states = {for (final t in _tags(tester)) t.name: t.state};
    expect(states[sheet.esme.name], TagState.gone);
    expect(states[sheet.dev.name], TagState.pending);
    expect(states[sheet.ben.name], TagState.done);
    final away = find.byWidgetPredicate(
      (w) => w is NameTag && w.state == TagState.gone,
    );
    Finder on(Type part) =>
        find.descendant(of: away, matching: find.byType(part));
    expect(on(PhoneMark), findsOneWidget);
    expect(on(ArtPicture), findsOneWidget, reason: 'they keep their sigil');
    expect(find.text('Away'), findsNothing);
  });

  testWidgets('04 at five: a tag with the hourglass for each player still to '
      'look, no other; a finished one goes and the rest keep their row', (
    tester,
  ) async {
    _phone(tester, _small);
    final me = sheet.pendingOnly(sheet.recordedMe('me_look_ready'), {
      sheet.ben.name,
      sheet.cleo.name,
      sheet.esme.name,
    });
    final shell = await ShellSetup.pump(tester, me);
    await shell.settle(tester);
    expect({for (final t in _tags(tester)) t.name}, {'Ben', 'Cleo', 'Esme'});
    for (final tag in _tags(tester)) {
      expect(tag.state, TagState.pending);
    }
    final row = {for (final t in _tags(tester)) t.name: _rectOf(tester, t).top};
    shell.ws.addServerEvent(
      withValues(ContractSamples.map('ws/game/progress_talk_gone'), {
        'stage': 'look',
        'done': 3,
        'needed': 5,
        'pending': [sheet.ben.id, sheet.esme.id],
        'gone': <int>[],
      }),
    );
    await shell.settle(tester);
    expect({for (final t in _tags(tester)) t.name}, {'Ben', 'Esme'});
    for (final tag in _tags(tester)) {
      expect(_rectOf(tester, tag).top, row[tag.name], reason: tag.name);
    }
    await shell.close(tester);
  });

  testWidgets('04: once you are ready, the tags of the others from the first', (
    tester,
  ) async {
    _phone(tester, _small);
    await pumpYourCardReady(tester);
    expect(
      {for (final t in _tags(tester)) t.name},
      {
        for (final seat in sheet.fiveSeats)
          if (seat.id != sheet.ana.id) seat.name,
      },
    );
    await tester.pumpWidget(const SizedBox());
    await pumpYourCardReadyOneLeft(tester);
    expect(_tags(tester).single.name, sheet.esme.name);
  });

  // One tag on every screen: the whole sign is on its paper, never over an
  // edge, and off every letter.
  for (final (screen, pump) in [
    ('04', pumpYourCard),
    ('08', pumpTalkYouLast),
  ]) {
    testWidgets(
      '$screen: the hourglass is whole on the tag\'s paper, after the '
      'name',
      (tester) async {
        _phone(tester, _small);
        await pump(tester);
        for (final tag in _tags(tester)) {
          final paper = _rectOf(tester, tag);
          final sign = _signOn(tester, tag);
          expect(paper.intersect(sign), sign, reason: tag.name);
          expect(sign.left, greaterThan(_nameOn(tester, tag).right));
        }
      },
    );
  }

  for (final textScale in [1.0, 1.6]) {
    testWidgets('04 at ten long names at 360x640 and text x$textScale: every '
        'tag whole under the button, none touching another', (tester) async {
      _phone(tester, _small);
      final shell = await ShellSetup.pump(
        tester,
        _withPending('me_look_stage', 9),
        textScale: textScale,
      );
      await shell.settle(tester);
      final button = tester.getRect(find.byType(PrimaryButton));
      final tags = _tags(tester);
      expect(tags, hasLength(9));
      expect(truncatedText(tester), isEmpty);
      final drawn = [for (final t in tags) _rectOf(tester, t)];
      for (final (i, tag) in tags.indexed) {
        expect(
          (Offset.zero & _small).intersect(drawn[i]),
          drawn[i],
          reason: tag.name,
        );
        expect(drawn[i].top, greaterThanOrEqualTo(button.bottom));
        for (var j = 0; j < i; j++) {
          expect(drawn[i].overlaps(drawn[j]), isFalse, reason: tag.name);
        }
      }
      await shell.close(tester);
    });
  }

  // The tags leave the card low on a small phone: held, it comes down over them
  // far enough to be read, and the page under it stays as it was.
  for (final textScale in [1.0, 1.6]) {
    testWidgets(
      '04 at ten long names at 360x640 and text x$textScale: the held '
      'card is tall enough to read, whole on the screen, one height whatever '
      'the role, and moves nothing',
      (tester) async {
        _phone(tester, _small);
        final heights = <double>{};
        for (final role in ['Minion', 'Villager']) {
          final me = _withPending('me_look_stage', 9);
          (me['your_role'] as Map<String, dynamic>)['original_role'] = role;
          final shell = await ShellSetup.pump(tester, me, textScale: textScale);
          await shell.settle(tester);
          final button = tester.getRect(find.byType(PrimaryButton));
          final card = tester.getRect(find.byType(FaceDownCard));
          final held = await holdDown(tester, find.byType(FaceDownCard));
          final face = tester.getRect(find.byType(HeldFace));
          expect(face.top, card.top);
          expect(face.height, greaterThanOrEqualTo(388), reason: role);
          expect((Offset.zero & _small).intersect(face), face, reason: role);
          expect(tester.getRect(find.byType(PrimaryButton)), button);
          expect(face.bottom, greaterThan(button.top));
          expect(_cutOff(tester, find.byType(HeldFace)), isEmpty, reason: role);
          heights.add(face.height);
          await held.up();
          await shell.settle(tester);
          expect(find.byType(HeldFace), findsNothing);
          await shell.close(tester);
        }
        expect(heights, hasLength(1));
      },
    );
  }

  // Your own tag says so, on the talk and under your card.
  for (final (screen, pump) in [
    ('04', pumpYourCard),
    ('08', pumpTalkYouLast),
  ]) {
    testWidgets('$screen: your own tag, still to go, says "You"', (
      tester,
    ) async {
      _phone(tester, _small);
      await pump(tester);
      final mine = _tags(tester).where((t) => t.you).single;
      expect(mine.name, sheet.ana.name);
      expect(mine.state, TagState.pending);
      expect(
        find.descendant(
          of: find.byWidget(mine),
          matching: find.text(NightCopy.you),
        ),
        findsOneWidget,
      );
      final plate = tester.getRect(
        find.descendant(
          of: find.descendant(
            of: find.byWidget(mine),
            matching: find.byType(TextBacking),
          ),
          matching: find.byType(PaperPiece),
        ),
      );
      expect(
        plate.right,
        lessThan(_nameOn(tester, mine).left - 1),
        reason: 'the plate is off the name',
      );
    });
  }

  // A new phone size or text size slides no tag: each is in its new place in
  // the next frame.
  for (final (screen, sample) in [
    ('04', 'me_look_stage'),
    ('08', 'me_discussion_choose_seer'),
    ('09', 'me_voting_unpicked'),
  ]) {
    testWidgets('$screen at ten: a new phone size or text size puts every '
        'tag or row in its place at once', (tester) async {
      _phone(tester, const Size(412, 915));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final shell = await ShellSetup.pump(
        tester,
        _withPending(sample, 9),
        // No row nudges.
        learned: Cue.values.toSet(),
      );
      await shell.settle(tester);
      Map<String, Rect> places() => {
        for (final t in _tags(tester)) t.name: _rectOf(tester, t),
        for (final s in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
          s.name: _rectOf(tester, s),
      };
      tester.view.physicalSize = _small;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pump();
      await tester.pump();
      final next = places();
      expect(next, isNotEmpty);
      await shell.settle(tester);
      expect(places(), next);
      await shell.close(tester);
    });
  }

  // 09: the ballot keeps room to choose in at the narrowest phone and the
  // largest text: four rows whole at least.
  testWidgets('09 at ten at 360x640 and text x1.6: at least four ballot '
      'rows whole on the screen', (tester) async {
    _phone(tester, _small);
    final shell = await ShellSetup.pump(
      tester,
      _withPending('me_voting_unpicked', 9),
      textScale: 1.6,
    );
    await shell.settle(tester);
    final slips = find.byType(VoteSlip);
    final window = tester.getRect(
      find.ancestor(of: slips.first, matching: find.byType(Scrollable)).first,
    );
    final whole = [
      for (final slip in slips.evaluate())
        if (tester.getRect(find.byWidget(slip.widget)) case final row
            when row.top >= window.top - 0.5 &&
                row.bottom <= window.bottom + 0.5)
          row,
    ];
    expect(whole.length, greaterThanOrEqualTo(4));
    await shell.close(tester);
  });

  // 09: the sign at a row's end has room of its own, so a row keeps its size,
  // its place and its name's place whoever has voted; nothing on a row says
  // more than that its player is still to go, or left.
  testWidgets('09 at ten with long names: every row and name where it was, '
      'whoever has voted, the sign clear of the name', (tester) async {
    _phone(tester, _small);
    final names = {for (final (name, _) in sheet.tenNames) name};
    Future<Map<String, (Rect, Rect)>> rows(Set<String> pending) async {
      final shell = await ShellSetup.pump(
        tester,
        sheet.pendingOnly(
          sheet.tenLong(sheet.recordedMe('me_voting_unpicked')),
          pending,
        ),
      );
      await shell.settle(tester);
      final slips = <String, (Rect, Rect)>{};
      for (final slip in tester.widgetList<VoteSlip>(find.byType(VoteSlip))) {
        final on = find.byWidget(slip);
        final mark = find.descendant(
          of: on,
          matching: find.byType(WaitingMark),
        );
        if (slip.noOne) {
          expect(mark, findsNothing);
          continue;
        }
        final name = tester.getRect(
          find.descendant(of: on, matching: find.text(slip.name)),
        );
        expect(
          tester
              .widget<AnimatedOpacity>(
                find
                    .ancestor(of: mark, matching: find.byType(AnimatedOpacity))
                    .first,
              )
              .opacity,
          pending.contains(slip.name) ? 1 : 0,
          reason: slip.name,
        );
        expect(
          tester.getRect(mark).left,
          greaterThan(name.right),
          reason: slip.name,
        );
        slips[slip.name] = (tester.getRect(on), name);
      }
      await shell.close(tester);
      return slips;
    }

    final open = await rows(names);
    final half = await rows({sheet.tenNames[1].$1});
    expect(half, open);
  });

  testWidgets(
    '09: a player whose phone is silent has a phone at their row\'s end, no '
    'hourglass; with only yours to give there is none',
    (tester) async {
      _phone(tester, _small);
      await pumpVoteTenOneGone(tester);
      final left = tester
          .widgetList<VoteSlip>(find.byType(VoteSlip))
          .singleWhere((s) => s.state == TagState.gone);
      expect(left.name, sheet.tenNames[7].$1);
      final row = find.byWidget(left);
      expect(
        find.descendant(of: row, matching: find.byType(PhoneMark)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byType(WaitingMark)),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await pumpVoteYouLast(tester);
      expect(
        find.descendant(
          of: find.byType(SquareFoot),
          matching: find.byType(WaitingMark),
        ),
        findsNothing,
        reason: 'the button says it is your turn',
      );
    },
  );

  // Nothing on a tag or a row moves sideways, and none changes its size, as its
  // player's phone falls silent (one still to go lies raised, as ever): your
  // own, one with no sigil this app knows, and the red row your vote is on.
  testWidgets('the phone lies in the hourglass\'s room on every tag and row', (
    tester,
  ) async {
    _phone(tester, _small);
    Future<(Size, double)> at(
      Widget Function(TagState) part,
      TagState s,
    ) async {
      await pumpSkinned(
        tester,
        DressScope(
          dress: Dress.paper,
          child: Center(child: part(s)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(PhoneMark),
        s == TagState.gone ? findsOneWidget : findsNothing,
      );
      return (
        tester.getSize(find.byType(PaperPiece).first),
        tester.getTopLeft(find.text('Esme')).dx,
      );
    }

    for (final part in <Widget Function(TagState)>[
      (s) => NameTag(name: 'Esme', token: null, size: 18, state: s),
      (s) => NameTag(name: 'Esme', token: null, size: 18, state: s, you: true),
      (s) => SizedBox(
        width: 300,
        child: VoteSlip(token: null, name: 'Esme', state: s, sealed: true),
      ),
    ]) {
      expect(await at(part, TagState.gone), await at(part, TagState.pending));
    }
  });

  // The server says whose phone is away, whatever their phone did before: one that never
  // opened the game was never still to go here, and has the phone all the same.
  for (final (screen, sample) in [
    ('08', 'me_talk_ready'),
    ('09', 'me_voting_locked'),
  ]) {
    testWidgets('$screen: a player whose phone never opened the game has '
        'the phone sign from the first frame, and is waited for if they come', (
      tester,
    ) async {
      _phone(tester, _small);
      final me = sheet.pendingOnly(sheet.tableOf(sheet.recordedMe(sample)), {
        'Dev',
        'Esme',
      });
      final progress = me['progress'] as Map<String, dynamic>;
      final [dev, esme] = progress['pending'] as List;
      GameMe told({required bool left}) => GameMe.fromJson(
        withValues(me, {
          'progress': withValues(progress, {
            'needed': (progress['needed'] as int) - (left ? 1 : 0),
            'pending': [dev, if (!left) esme],
            'gone': [if (left) esme],
          }),
        }),
      );
      Future<Map<String, TagState>> states({required bool left}) async {
        await pumpSkinned(
          tester,
          ProviderScope(
            overrides: learnedOverrides({...Cue.values}),
            child: screen == '08'
                ? TalkView(
                    me: told(left: left),
                    clock: null,
                    onReady: () {},
                  )
                : VoteView(
                    me: told(left: left),
                    pick: told(left: left).myVote?.choice,
                    clock: null,
                    onPick: (_) {},
                    onLock: (_) {},
                  ),
          ),
        );
        return screen == '08'
            ? {for (final t in _tags(tester)) t.name: t.state}
            : {
                for (final s in tester.widgetList<VoteSlip>(
                  find.byType(VoteSlip),
                ))
                  s.name: s.state,
              };
      }

      final without = await states(left: true);
      expect(without['Esme'], TagState.gone);
      expect(without['Dev'], TagState.pending);
      expect(find.byType(PhoneMark), findsOneWidget);
      final back = await states(left: false);
      expect(back['Esme'], TagState.pending);
      await tester.pumpAndSettle();
      expect(find.byType(PhoneMark), findsNothing);
    });
  }

  // The hourglass is a shape; a screen reader hears it.
  testWidgets(
    'a screen reader hears who is still to go and whose phone is away',
    (tester) async {
      final handle = tester.ensureSemantics();
      _phone(tester, _small);
      await pumpTalkLastGone(tester);
      String said(Widget w) => tester.getSemantics(find.byWidget(w)).value;
      expect(
        {for (final t in _tags(tester)) t.name: said(t)},
        {
          'Ana': NightCopy.you,
          'Ben': '',
          'Cleo': '',
          'Dev': SpokenCopy.stillToGo,
          'Esme': SpokenCopy.away,
        },
      );
      await tester.pumpWidget(const SizedBox());
      await pumpVoteLastGone(tester);
      final slips = {
        for (final s in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
          s.name: said(s),
      };
      expect(slips['Ben'], '');
      expect(slips['Dev'], SpokenCopy.stillToGo);
      expect(slips['Esme'], SpokenCopy.away);
      handle.dispose();
    },
  );

  group('TagPlan', () {
    final skin = SkinId.fallback.skin;
    TagPlan plan(Map<String, dynamic> me, double width, double room) =>
        TagPlan.of(
          skin,
          GameMe.fromJson(me).seats,
          most: 20,
          width: width,
          room: room,
        );

    test('every row fits, every seat is on one row once', () {
      for (final me in [
        sheet.recordedMe('me_talk_ready'),
        sheet.tenLong(sheet.recordedMe('me_talk_ready')),
      ]) {
        for (final width in [288.0, 306.0, 340.0, 380.0]) {
          final p = plan(me, width, 200);
          for (final row in p.rows) {
            expect(p.rowWidth(row), lessThanOrEqualTo(width));
          }
          expect(
            [for (final row in p.rows) ...row.map((s) => s.id)]..sort(),
            [for (final s in GameMe.fromJson(me).seats) s.id]..sort(),
          );
        }
      }
    });

    test('is the same whoever is done', () {
      final open = plan(_withPending('me_talk_ready', 9), 306, 200);
      final done = plan(_withPending('me_talk_ready', 0), 306, 200);
      expect(done.size, open.size);
      expect(done.widths, open.widths);
      expect(done.height, open.height);
    });

    test('a short room sets the names smaller, never under the floor', () {
      final me = _withPending('me_talk_ready', 9);
      final roomy = plan(me, 380, 1000);
      final short = plan(me, 380, 60);
      expect(roomy.size, 20);
      expect(short.size, ReadingFloor.act);
    });
  });
}
