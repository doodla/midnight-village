import '../../../helpers/finger.dart';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/haptics.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/paper_seal.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/tilted_paper.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/dress_style.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/painted_text.dart' show contrast;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/truncated_text.dart';

// 09 choosing and giving (feel.md, "The micro-interactions"): a finger on a slip sinks it
// the frame it lands, a pick slides it out over amber, a vote stamps a seal on it and the red
// appears on confirmation while the other slips stay as they were, a tick and a light
// knock go with the pick and the vote (the vote is the day's, under its night
// sky: `OpenDay`), reduce motion cuts every move, and a name is whole at ten
// players on the narrowest phone.

/// The vote as a phone holds it: a tap changes what it shows at once.
class _Host extends StatefulWidget {
  const _Host({
    required this.me,
    this.onPick,
    this.onLock,
    this.accepts = VoteRows.defaultAccepts,
  });

  final GameMe me;
  final ValueChanged<VoteChoice>? onPick;
  final ValueChanged<VoteChoice>? onLock;
  final bool Function() accepts;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late GameMe _me = widget.me;
  var _seconds = 72;

  /// The screen's timer ticking: a rebuild of everything under it.
  void tick() => setState(() => _seconds--);

  void heard(GameMe me) => setState(() => _me = me);

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: learnedOverrides(Cue.values.toSet()),
    child: VoteView(
      me: _me,
      pick: _me.myVote?.choice,
      clock: Countdown.held(_seconds),
      accepts: widget.accepts,
      onPick: (choice) {
        widget.onPick?.call(choice);
        setState(
          () =>
              _me = _me.withVote(MyVote.local(choice.playerId, locked: false)),
        );
      },
      onLock: (choice) {
        widget.onLock?.call(choice);
        setState(
          () => _me = _me.withVote(MyVote.local(choice.playerId, locked: true)),
        );
      },
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Size phone = const Size(360, 740),
  bool reduce = false,
  double textScale = 1,
  ValueChanged<VoteChoice>? onPick,
  ValueChanged<VoteChoice>? onLock,
  bool Function() accepts = VoteRows.defaultAccepts,
}) async {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpSkinned(
    tester,
    MediaQuery(
      data: MediaQueryData(
        size: phone,
        disableAnimations: reduce,
        textScaler: TextScaler.linear(textScale),
      ),
      child: SizedBox.fromSize(
        size: phone,
        child: _Host(
          me: GameMe.fromJson(me),
          onPick: onPick,
          onLock: onLock,
          accepts: accepts,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Game 7 with [more] seats (each one this phone may vote for: `tableOf`).
Map<String, dynamic> _tableOf(int more, Map<String, String> rename) => sheet
    .tableOf(sheet.recordedMe('me_voting_unpicked'), add: more, rename: rename);

Finder _row(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(VoteSlip));

VoteSlip _rowOf(WidgetTester tester, String name) =>
    tester.widget<VoteSlip>(_row(name));

/// The slip's own paper, not the amber sheet under a picked one.
Finder _paper(String name) => find
    .descendant(
      of: _row(name),
      matching: find.byElementPredicate(
        (e) =>
            e.widget is TiltedPaper &&
            e.findAncestorWidgetOfExactType<PaperPiece>()?.key !=
                VoteSlip.under,
      ),
    )
    .first;

/// Where the slip's paper is drawn (a press sinks it, a pick lifts it).
double _paperTop(WidgetTester tester, String name) =>
    tester.getTopLeft(_paper(name)).dy;

/// The colour the slip's paper is painted in on this frame.
Color _paintedPaper(WidgetTester tester, String name) =>
    (tester.widget<TiltedPaper>(_paper(name)).decoration as ShapeDecoration)
        .color!;

Ground _groundOf(WidgetTester tester, String name) =>
    tester.element(_paper(name)).ground;

final _rowSeal = find.descendant(
  of: find.byType(VoteSlip),
  matching: find.byType(PaperSeal),
);

double _sealOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.descendant(of: _rowSeal, matching: find.byType(FadeTransition)),
    )
    .opacity
    .value;

Rect _bounds(Iterable<Offset> points) {
  final xs = points.map((p) => p.dx), ys = points.map((p) => p.dy);
  return Rect.fromLTRB(
    xs.reduce(math.min),
    ys.reduce(math.min),
    xs.reduce(math.max),
    ys.reduce(math.max),
  );
}

/// Allow the seal and paper to settle after the answer.
final _stampLength = Motion.press + Motion.quick + Motion.press;

Future<void> _stampDone(WidgetTester tester) async {
  for (var t = Duration.zero; t <= _stampLength; t += fingerFrame) {
    await tester.pump(fingerFrame);
  }
}

/// The seal's four corners as drawn this frame (its tilt and scale in),
/// as the box that holds them.
Rect _sealBox(WidgetTester tester) {
  final seal = find.descendant(
    of: find.byType(PaperSeal),
    matching: find.byType(CustomPaint),
  );
  return _bounds([
    tester.getTopLeft(seal),
    tester.getTopRight(seal),
    tester.getBottomLeft(seal),
    tester.getBottomRight(seal),
  ]);
}

void main() {
  testWidgets('a pick lies out over amber until the server has the vote', (
    tester,
  ) async {
    final s = await ShellSetup.pump(
      tester,
      sheet.recordedMe('me_voting_unpicked'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    double left() => tester.getTopLeft(_paper(sheet.cleo.name)).dx;
    final rest = left();
    s.answerPost('/vote/', 'game/vote_repicked');
    await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
    await s.settle(tester);
    expect(left(), rest + 8, reason: 'slid out over the amber');
    expect(find.byKey(VoteSlip.under), findsOneWidget);
    s.answerPost('/vote/', 'game/vote_locked');
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await tester.pump();
    expect(left(), rest + 8, reason: 'out until the server has it');
    await s.settle(tester);
    expect(left(), rest, reason: 'given');
    expect(find.byKey(VoteSlip.under), findsNothing);
    await s.close(tester);
  });

  final unpicked = sheet.recordedMe('me_voting_unpicked');
  final cleo = sheet.cleo.name;
  final ben = sheet.fiveSeats[1].name;
  final ana = sheet.fiveSeats.first.name;

  testWidgets('only changed slips rebuild on picks and clock ticks', (
    tester,
  ) async {
    final before = VoteRows.measured;
    await _pump(tester, _tableOf(3, {}));
    final asked = VoteRows.measured - before;
    debugPrint('vote measurements for 8 players: $asked');
    expect(asked, lessThanOrEqualTo(8 * VoteRows.sizes.length));
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is VoteSlip) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);

    await pressLikeAFinger(tester, _row(ben));
    await tester.pump();
    final first = builds;
    builds = 0;
    await pressLikeAFinger(tester, _row(cleo));
    await tester.pump();
    final moved = builds;
    builds = 0;
    tester.state<_HostState>(find.byType(_Host)).tick();
    await tester.pump();
    expect([first, moved, builds], [1, 2, 0]);
    expect(_rowOf(tester, cleo).picked, isTrue);
  });

  group('choosing', () {
    testWidgets('a finger sinks the slip the frame it lands, and it comes '
        'back when the finger lifts', (tester) async {
      await _pump(tester, unpicked);
      final rest = _paperTop(tester, ben);
      final other = _paperTop(tester, cleo);
      final finger = await tester.startGesture(tester.getCenter(_row(ben)));
      await tester.pump();
      await tester.pump(Motion.press);
      expect(_paperTop(tester, ben), greaterThan(rest), reason: 'sunk');
      expect(_paperTop(tester, cleo), other, reason: 'nothing else moves');
      await finger.up();
      await tester.pump();
      await tester.pump(Motion.quick);
      // It is the pick now: lifted, above where it lay.
      expect(_paperTop(tester, ben), lessThan(rest));
    });

    testWidgets('sliding off a slip cancels the press, with no pick', (
      tester,
    ) async {
      final picks = <VoteChoice>[];
      await _pump(tester, unpicked, onPick: picks.add);
      final rest = _paperTop(tester, ben);
      final finger = await tester.startGesture(tester.getCenter(_row(ben)));
      await tester.pump(Motion.press);
      await finger.moveTo(tester.getCenter(find.byType(PrimaryButton).last));
      await tester.pump();
      await tester.pump(Motion.quick);
      expect(_paperTop(tester, ben), rest, reason: 'off the slip: not sunk');
      await finger.up();
      await tester.pump(Motion.quick);
      expect(_paperTop(tester, ben), rest);
      expect(picks, isEmpty);
    });

    testWidgets('a tap picks: the slip slides out over amber, and a tap '
        'on another moves the pick; your own name is not listed', (
      tester,
    ) async {
      final picks = <VoteChoice>[];
      await _pump(tester, unpicked, onPick: picks.add);
      expect(_row(ana), findsNothing, reason: 'this phone is never listed');
      await pressLikeAFinger(tester, _row(cleo));
      await tester.pump(Motion.quick);
      expect(_rowOf(tester, cleo).picked, isTrue);
      expect(_rowOf(tester, ben).picked, isFalse);
      expect(find.text(VoteCopy.voteFor.fill({'name': cleo})), findsOneWidget);
      await pressLikeAFinger(tester, _row(ben));
      await tester.pump(Motion.quick);
      expect(_rowOf(tester, ben).picked, isTrue);
      expect(_rowOf(tester, cleo).picked, isFalse);
      expect(picks, hasLength(2));
    });

    testWidgets('reduce motion: the pick is at its place in one frame', (
      tester,
    ) async {
      await _pump(tester, unpicked, reduce: true);
      final rest = _paperTop(tester, ben);
      final finger = await tester.startGesture(tester.getCenter(_row(ben)));
      await tester.pump();
      await finger.up();
      await tester.pump(Duration.zero);
      expect(_paperTop(tester, ben), lessThan(rest), reason: 'one frame');
    });

    testWidgets('"Pick a name" is the locked plaque, and a tap on it nudges '
        'the slips', (tester) async {
      await _pump(tester, unpicked);
      final plaque = tester.widget<PrimaryButton>(
        find.byType(PrimaryButton).last,
      );
      expect(plaque.phase, ButtonPhase.locked);
      expect(plaque.label, VoteCopy.pickName);
      final rest = tester.getTopLeft(_paper(cleo)).dy;
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      var moved = false;
      for (var i = 0; i < 20 && !moved; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        moved = tester.getTopLeft(_paper(cleo)).dy != rest;
      }
      expect(moved, isTrue, reason: 'the slips nudge');
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('giving', () {
    Future<void> lock(WidgetTester tester) async {
      await pressLikeAFinger(tester, _row(cleo));
      await tester.pump(Motion.quick);
      await plainTap(
        tester,
        find.byType(PrimaryButton).last,
        why: 'the seal\'s frames are counted from the tap',
      );
    }

    testWidgets('a vote stamps a seal on the pick, the rest stay as they '
        'were; the plaque rests as a check and the count, never red', (
      tester,
    ) async {
      await _pump(tester, unpicked);
      expect(_rowSeal, findsNothing);
      await lock(tester);
      await _stampDone(tester);
      expect(_rowSeal, findsOneWidget);
      expect(
        find.descendant(of: _row(cleo), matching: _rowSeal),
        findsOneWidget,
      );
      expect(_rowOf(tester, cleo).sealed, isTrue);
      expect(_rowOf(tester, cleo).picked, isTrue, reason: 'stays lifted');
      // The lock turns the pick's paper dried-blood red.
      expect(_paintedPaper(tester, cleo), _groundOf(tester, cleo).danger);
      expect(_rowOf(tester, ben).dimmed, isFalse);
      expect(_rowOf(tester, ben).sealed, isFalse);
      expect(_rowOf(tester, ben).onTap, isNotNull);
      final plaque = tester.widget<PrimaryButton>(
        find.byType(PrimaryButton).last,
      );
      expect(plaque.phase, ButtonPhase.done);
      expect(
        find.descendant(
          of: find.byWidget(plaque),
          matching: find.byType(PaperSeal),
        ),
        findsNothing,
        reason: "the seal is the row's: red is never the plaque's",
      );
      await tester.pump(Motion.settle);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the words read on the paper on every frame '
        'of the lock (4.5:1 at least)', (tester) async {
      await _pump(tester, unpicked);
      await pressLikeAFinger(tester, _row(cleo));
      await tester.pump(Motion.quick);
      final before = contrast(
        tester.widget<Text>(voteRow(cleo)).style!.color!,
        _paintedPaper(tester, cleo),
      );
      expect(before, greaterThanOrEqualTo(4.5), reason: 'before the lock');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      var frames = 0;
      // The tap's own frame, then a frame every 17 ms until it settles.
      for (var t = 0; t <= _stampLength.inMilliseconds; t += 17) {
        await tester.pump(
          t == 0 ? Duration.zero : const Duration(milliseconds: 17),
        );
        // One opaque paper with the matching ink, even on the first frame;
        // the amber sheet under it has no words.
        final papers = find.descendant(
          of: _row(cleo),
          matching: find.byWidgetPredicate(
            (w) => w is PaperPiece && w.key != VoteSlip.under,
          ),
        );
        expect(papers, findsOneWidget);
        expect(_paintedPaper(tester, cleo), _groundOf(tester, cleo).danger);
        for (final piece in papers.evaluate()) {
          final on = find.byElementPredicate((e) => e == piece);
          final ink = tester
              .widget<Text>(find.descendant(of: on, matching: find.text(cleo)))
              .style!
              .color!;
          final paper =
              (tester
                          .widget<TiltedPaper>(
                            find
                                .descendant(
                                  of: on,
                                  matching: find.byType(TiltedPaper),
                                )
                                .first,
                          )
                          .decoration
                      as ShapeDecoration)
                  .color!;
          expect(
            contrast(ink, paper),
            greaterThanOrEqualTo(4.5),
            reason: 'frame $frames: $ink on $paper',
          );
        }
        frames++;
      }
      expect(frames, greaterThan(10));
    });

    testWidgets('reduce motion: the lock is the end state in one frame', (
      tester,
    ) async {
      await _pump(tester, unpicked, reduce: true);
      await lock(tester);
      await tester.pump(Duration.zero);
      expect(_paintedPaper(tester, cleo), _groundOf(tester, cleo).danger);
      expect(_sealOpacity(tester), 1);
    });

    testWidgets('the seal lands: it comes down large and settles, over '
        '`press`', (tester) async {
      await _pump(tester, unpicked);
      await lock(tester);
      await tester.pump(const Duration(milliseconds: 20));
      double scale() => tester
          .renderObject(
            find.descendant(of: _rowSeal, matching: find.byType(CustomPaint)),
          )
          .getTransformTo(tester.renderObject(_rowSeal))
          .getMaxScaleOnAxis();
      final early = scale();
      expect(early, greaterThan(1.2));
      expect(early, lessThanOrEqualTo(PaperSeal.landFrom));
      await tester.pump(Motion.press);
      expect(scale(), closeTo(1, 0.001));
    });

    testWidgets('a screen that opens with the vote given has the seal in '
        'place, '
        'no stamp', (tester) async {
      await _pump(tester, sheet.recordedMe('me_voting_locked'));
      expect(_rowSeal, findsOneWidget);
      expect(tester.widget<PaperSeal>(_rowSeal).landing?.value, 1);
      expect(_sealOpacity(tester), 1);
    });

    testWidgets('after the vote a tap on another slip lifts it and sends '
        'nothing; "Change to" moves the seal', (tester) async {
      final picks = <VoteChoice>[];
      final votes = <VoteChoice>[];
      await _pump(tester, unpicked, onPick: picks.add, onLock: votes.add);
      await lock(tester);
      await _stampDone(tester);
      picks.clear();
      votes.clear();
      final rest = _paperTop(tester, ben);
      final board = tester.getRect(find.byType(VoteRows));
      await pressLikeAFinger(tester, _row(ben));
      await tester.pump(Motion.quick);
      expect(_paperTop(tester, ben), lessThan(rest), reason: 'lifted');
      expect(
        tester.getRect(find.byType(VoteRows)),
        board,
        reason: 'the plaque keeps its height, so the rows do not move',
      );
      expect(_rowOf(tester, cleo).sealed, isTrue, reason: 'the seal stays');
      expect(picks, isEmpty, reason: 'nothing sent');
      expect(find.text(VoteCopy.changeTo.fill({'name': ben})), findsOneWidget);
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await _stampDone(tester);
      expect(votes, [VoteChoice.player(sheet.fiveSeats[1].id)]);
      expect(_rowOf(tester, ben).sealed, isTrue);
      expect(_rowOf(tester, cleo).sealed, isFalse);
      expect(_rowOf(tester, cleo).picked, isFalse);
    });

    testWidgets('the slip picked to change to leaves the seats mid-vote: the '
        'pick is let go and the plaque rests again', (tester) async {
      final me = sheet.recordedMe('me_voting_locked');
      await _pump(tester, me);
      await pressLikeAFinger(tester, _row(ben));
      await tester.pump(Motion.quick);
      expect(find.text(VoteCopy.changeTo.fill({'name': ben})), findsOneWidget);
      final gone = sheet.fiveSeats[1].id;
      me['vote_targets'] = [
        for (final id in (me['vote_targets'] as List).cast<int>())
          if (id != gone) id,
      ];
      tester.state<_HostState>(find.byType(_Host)).heard(GameMe.fromJson(me));
      await tester.pump(Motion.settle);
      expect(tester.takeException(), isNull);
      expect(_row(ben), findsNothing);
      final plaque = tester.widget<PrimaryButton>(
        find.byType(PrimaryButton).last,
      );
      expect(plaque.phase, ButtonPhase.done);
      expect(_rowOf(tester, cleo).sealed, isTrue);
    });
  });

  group('the seal', () {
    for (final size in [
      PlayerRowSize.compact,
      PlayerRowSize.large,
      PlayerRowSize.grand,
    ]) {
      for (final name in [sheet.cleo.name, 'Rosalind Fairweather-Okonkwo']) {
        testWidgets('${size.name}, "$name": stays inside the sigil at rest '
            'and never touches the name while it lands', (tester) async {
          tester.view.physicalSize = const Size(360, 400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          late StateSetter flip;
          var sealed = false;
          await pumpSkinned(
            tester,
            DressScope(
              dress: Dress.paper,
              child: StatefulBuilder(
                builder: (context, set) {
                  flip = set;
                  return Padding(
                    padding: const EdgeInsets.all(Space.gutter),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: VoteSlip(
                        token: sheet.cleo.token,
                        name: name,
                        size: size,
                        picked: true,
                        sealed: sealed,
                      ),
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pump();
          flip(() => sealed = true);
          Rect nameBox() => tester.getRect(find.text(name).first);
          Rect token() => tester.getRect(find.byType(PlayerToken).first);
          Rect paper() => tester.getRect(find.byType(TiltedPaper).first);
          var frames = 0;
          for (var t = 0; t <= Motion.settle.inMilliseconds; t += 17) {
            await tester.pump(
              t == 0 ? Duration.zero : const Duration(milliseconds: 17),
            );
            final seal = _sealBox(tester);
            expect(
              seal.right,
              lessThan(nameBox().left),
              reason: 'frame $frames: $seal against the name ${nameBox()}',
            );
            expect(seal.overlaps(nameBox()), isFalse, reason: 'frame $frames');
            expect(
              seal.bottom,
              lessThanOrEqualTo(paper().bottom),
              reason: 'frame $frames: $seal below the paper ${paper()}',
            );
            frames++;
          }
          expect(frames, greaterThan(10));
          // At rest: the disc, tilt and shadow all inside the sigil.
          final seal = _sealBox(tester);
          final at = token();
          expect(seal.left, greaterThanOrEqualTo(at.left));
          expect(seal.top, greaterThanOrEqualTo(at.top));
          expect(seal.right, lessThanOrEqualTo(at.right + 0.5));
          expect(
            seal.bottom + PaperSeal.drop,
            lessThanOrEqualTo(at.bottom + 0.5),
          );
        });
      }
    }
  });

  group('a lock that is not taken', () {
    Future<ShellSetup> picked(WidgetTester tester) async {
      final s = await ShellSetup.pump(
        tester,
        sheet.recordedMe('me_voting_unpicked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_repicked');
      await pressLikeAFinger(tester, voteRow(cleo));
      await tester.pump(Motion.quick);
      return s;
    }

    void expectChoosable(WidgetTester tester) {
      expect(_rowSeal, findsNothing, reason: 'no seal');
      for (final seat in sheet.fiveSeats.skip(1)) {
        final row = _rowOf(tester, seat.name);
        expect(row.sealed, isFalse, reason: '${seat.name} not sealed');
        expect(row.dimmed, isFalse, reason: '${seat.name} not dimmed');
        expect(row.onTap, isNotNull, reason: '${seat.name} can be tapped');
        expect(
          _paintedPaper(tester, seat.name),
          PaperPiece.fillOf(tester.element(_paper(seat.name)), PaperPart.scrap),
        );
      }
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).phase,
        isNot(ButtonPhase.done),
      );
    }

    testWidgets('refused by the server: the slips are choosable again, no '
        'seal, no fill', (tester) async {
      final s = await picked(tester);
      s.answerPost('/vote/', 'game/vote_self', status: 400);
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expectChoosable(tester);
      await s.close(tester);
    });

    testWidgets('no answer at all: no seal, "Try again" on the button, and '
        'the slips are choosable when the server then refuses it', (
      tester,
    ) async {
      final s = await picked(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(_rowSeal, findsNothing);
      expect(_rowOf(tester, cleo).picked, isTrue);
      s.answerPost('/vote/', 'game/vote_self', status: 400);
      await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
      await s.settle(tester);
      expectChoosable(tester);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });
  });

  group('names', () {
    const long = {
      'Seat 32': 'Rosalind Fairweather-Okonkwo',
      'Seat 33': 'Maximiliano Bartholomew',
      'Seat 34': 'Esmeralda',
      'Seat 35': 'Wolfgang Penelope',
      'Seat 36': 'Christopher Jo',
    };

    for (final locked in [false, true]) {
      testWidgets('ten players at 360 x 640: every name whole, nothing '
          'overflows, the plaque on screen${locked ? ', given' : ''}', (
        tester,
      ) async {
        await _pump(tester, _tableOf(5, long), phone: const Size(360, 640));
        final far = _row('Rosalind Fairweather-Okonkwo');
        await tester.ensureVisible(far);
        await tester.pumpAndSettle();
        await pressLikeAFinger(tester, far);
        await tester.pump(Motion.quick);
        if (locked) {
          await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
          await _stampDone(tester);
        }
        for (final name in long.values) {
          expect(_row(name), findsOneWidget, reason: name);
        }
        final plaque = tester.getRect(find.byType(PrimaryButton).last);
        expect(plaque.bottom, lessThanOrEqualTo(640), reason: 'on screen');
        expect(truncatedText(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('five at 360 wide: the slips use the board, no empty foot', (
      tester,
    ) async {
      await _pump(tester, unpicked);
      final rows = tester.getRect(find.byType(VoteRows));
      final first = tester.getRect(find.byType(VoteSlip).first).top;
      final last = tester.getRect(find.byType(VoteSlip).last).bottom;
      // The slips are capped at VoteRows.maxRowHeight, so on a tall phone the
      // rest of the room is shared above and below them: they stand in its
      // middle, the room under the last no more than two gaps.
      expect(rows.bottom - last, closeTo(first - rows.top, Space.md));
      expect(rows.bottom - last, lessThan(Space.xxl + Space.xl));
      expect(tester.takeException(), isNull);
    });
  });

  group('the slips share the room', () {
    for (final players in [2, 3, 4, 6, 10]) {
      testWidgets('$players at 360 wide: no slip past the cap, none past '
          '30% of its size, the rest of the room above and below', (
        tester,
      ) async {
        final more = players - 5;
        final me = more >= 0
            ? _tableOf(more, const {})
            : sheet.recordedMe('me_voting_unpicked');
        if (more < 0) {
          // A smaller table: fewer seats this phone may vote for.
          final targets = (me['vote_targets'] as List).cast<int>();
          me['vote_targets'] = targets.take(players).toList();
        }
        await _pump(tester, me);
        final rows = tester.widgetList<VoteSlip>(find.byType(VoteSlip));
        expect(rows, isNotEmpty);
        for (final row in rows) {
          final height = tester.getSize(find.byWidget(row)).height;
          expect(height, lessThanOrEqualTo(VoteRows.maxRowHeight + 0.5));
          expect(
            row.stretch,
            lessThanOrEqualTo(row.size.height * VoteRows.maxStretch + 0.01),
          );
        }
      });
    }

    testWidgets('the timer ticking does not measure the names again', (
      tester,
    ) async {
      await _pump(tester, unpicked);
      final after = VoteRows.measured;
      expect(after, greaterThan(0));
      final host = tester.state<_HostState>(find.byType(_Host));
      for (var i = 0; i < 5; i++) {
        host.tick();
        await tester.pump(const Duration(seconds: 1));
      }
      expect(VoteRows.measured, after);
      // A change of the text size does measure again.
      await _pump(tester, unpicked, textScale: 1.5);
      expect(VoteRows.measured, greaterThan(after));
    });
  });

  group('touch feedback', () {
    late List<String> buzzes;

    setUp(() => buzzes = []);

    void listen(WidgetTester tester) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            buzzes.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    testWidgets('the vote: a tick for each pick, a light knock for the lock '
        'on the tap', (tester) async {
      listen(tester);
      final s = await ShellSetup.pump(
        tester,
        sheet.recordedMe('me_voting_unpicked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      expect(buzzes, isEmpty);
      s.answerPost('/vote/', 'game/vote_repicked');
      await pressLikeAFinger(tester, voteRow(cleo));
      await tester.pump();
      expect(buzzes, ['HapticFeedbackType.selectionClick']);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(buzzes.last, 'HapticFeedbackType.lightImpact');
      expect(buzzes, hasLength(2), reason: 'on the tap, once');
      await s.settle(tester);
      expect(buzzes, hasLength(2), reason: 'not again on the answer');
      await s.close(tester);
    });

    testWidgets('a tap the phone declines makes no tick and no knock', (
      tester,
    ) async {
      listen(tester);
      final picks = <VoteChoice>[];
      final locks = <VoteChoice>[];
      await _pump(
        tester,
        sheet.recordedMe('me_voting_unpicked'),
        onPick: picks.add,
        onLock: locks.add,
        accepts: () => false,
      );
      await pressLikeAFinger(tester, voteRow(cleo));
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump(Duration.zero);
      expect(picks, hasLength(1), reason: 'the tap still goes to the phone');
      expect(locks, hasLength(1));
      expect(buzzes, isEmpty);
    });

    testWidgets('nothing buzzes on the night\'s ground, whoever asks', (
      tester,
    ) async {
      listen(tester);
      late BuildContext context;
      await pumpSkinned(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      Haptics.tick(context);
      Haptics.light(context);
      Haptics.thud(context);
      await tester.pump();
      expect(buzzes, isEmpty);
    });

    testWidgets('on the day the three names are the three light ones', (
      tester,
    ) async {
      listen(tester);
      late BuildContext context;
      await pumpSkinned(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
        ground: GroundKind.day,
      );
      Haptics.tick(context);
      Haptics.light(context);
      Haptics.thud(context);
      await tester.pump();
      expect(buzzes, [
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.mediumImpact',
      ]);
    });
  });
}
