import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;

// The parts 08 and 09 are drawn with: the share of a stage left, the
// timer band with nothing known, who may be voted for, the vote's rows.

void main() {
  group('StageShare', () {
    // A recorded vote (120 s from `stage_started_at` to `deadline`).
    final vote = GameMe.fromJson(sheet.recordedMe('me_voting_ten'));
    final start = vote.stageStartedAt!;
    final deadline = vote.deadline!;
    final length = deadline.difference(start).inSeconds;

    test('the seconds left over the length the server set', () {
      expect(
        StageShare.left(
          startedAt: start,
          deadline: deadline,
          secondsLeft: length,
        ),
        1,
      );
      expect(
        StageShare.left(
          startedAt: start,
          deadline: deadline,
          secondsLeft: length ~/ 2,
        ),
        0.5,
      );
      expect(
        StageShare.left(startedAt: start, deadline: deadline, secondsLeft: 0),
        0,
      );
    });

    test('nothing for an untimed stage (the server sends no start and no '
        'deadline): no length is assumed', () {
      for (final name in ['me_talk_untimed', 'me_voting_untimed']) {
        final me = GameMe.fromJson(sheet.recordedMe(name));
        expect((me.stageStartedAt, me.deadline), (null, null), reason: name);
        expect(
          StageShare.left(
            startedAt: me.stageStartedAt,
            deadline: me.deadline,
            secondsLeft: null,
          ),
          isNull,
          reason: name,
        );
      }
    });

    test('clamped to 0..1 (a clock a little off at the ends)', () {
      expect(
        StageShare.left(
          startedAt: start,
          deadline: deadline,
          secondsLeft: length + 5,
        ),
        1,
      );
      expect(
        StageShare.left(startedAt: deadline, deadline: start, secondsLeft: 3),
        0,
      );
    });
  });

  group('ClockBanner', () {
    Future<void> paper(WidgetTester tester, Countdown? countdown) =>
        pumpSkinned(
          tester,
          DressScope(
            dress: Dress.paper,
            child: ClockBanner(countdown: countdown, title: VoteCopy.headline),
          ),
          ground: GroundKind.day,
        );

    testWidgets('no deadline: no number, the title alone, no candle', (
      tester,
    ) async {
      await paper(tester, null);
      expect(find.text(VoteCopy.headline), findsOneWidget);
      expect(find.byType(ClockFigure), findsNothing, reason: 'no number');
      expect(find.byType(ClockCandle), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no share: the number, and no candle', (tester) async {
      await paper(tester, const Countdown.held(72));
      expect(find.text('1:12'), findsOneWidget);
      expect(find.byType(ClockCandle), findsNothing);
    });

    testWidgets('with a share, the candle burnt down to it', (tester) async {
      await paper(tester, const Countdown.held(27, share: 0.3));
      expect(tester.widget<ClockCandle>(find.byType(ClockCandle)).share, 0.3);
      expect(
        find.byType(FractionallySizedBox),
        findsNothing,
        reason: 'no line',
      );
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('the title beside the number, and neither the banner nor '
          'its title moves from "60:00" to "9:59" to "4 s" to none (text '
          'x$scale, 320 wide)', (tester) async {
        Future<(Rect, Rect)> boxes(Countdown? countdown) async {
          await pumpSkinned(
            tester,
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                width: 320,
                child: ClockBanner(
                  countdown: countdown,
                  title: VoteCopy.headline,
                ),
              ),
            ),
            ground: GroundKind.day,
          );
          return (
            tester.getRect(find.byType(ClockBanner)),
            tester.getRect(find.text(VoteCopy.headline)),
          );
        }

        final first = await boxes(const Countdown.held(3600));
        final number = tester.getRect(find.text('60:00'));
        expect(
          first.$2.right,
          lessThanOrEqualTo(number.left),
          reason: 'beside',
        );
        for (final seconds in [599, 4, null]) {
          expect(
            await boxes(seconds == null ? null : Countdown.held(seconds)),
            first,
            reason: '$seconds',
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('who may be voted for', () {
    test('exactly the vote_targets /me/ names, in seat order', () {
      for (final name in [
        'me_voting_unpicked',
        'me_voting_ten',
        'me_voting_untimed',
      ]) {
        final json = sheet.recordedMe(name);
        final me = GameMe.fromJson(json);
        expect(
          VoteView.votable(me).map((s) => s.id),
          (json['vote_targets'] as List).cast<int>(),
          reason: name,
        );
        expect(
          VoteView.votable(me).map((s) => s.id),
          isNot(contains(me.playerId)),
        );
      }
      expect(
        VoteView.votable(GameMe.fromJson(sheet.recordedMe('me_voting_ten'))),
        hasLength(9),
      );
    });
  });

  group("the vote's rows are sized to the room", () {
    final ten = sheet.tableOf(
      sheet.recordedMe('me_voting_unpicked'),
      add: 5,
      rename: const {
        'Ana': 'Christopher',
        'Ben': 'Maximiliano',
        'Seat 33': 'Rosalind Fairweather',
        'Seat 34': 'Bartholomew',
      },
    );
    final me = GameMe.fromJson(ten);

    Future<void> pump(
      WidgetTester tester,
      Size phone,
      double scale, {
      VoteChoice? pick,
    }) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSkinned(
        tester,
        MediaQuery(
          data: MediaQueryData(
            size: phone,
            textScaler: TextScaler.linear(scale),
          ),
          child: SizedBox.fromSize(
            size: phone,
            child: _Learned(
              child: VoteView(
                me: me,
                pick: pick ?? me.myVote?.choice,
                clock: Countdown.held(72),
                onPick: (_) {},
                onLock: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('three: the tall rows', (tester) async {
      final three = GameMe.fromJson(
        sheet.tableOf(
          sheet.recordedMe('me_voting_unpicked'),
          leave: {sheet.dev.name, sheet.esme.name},
        ),
      );
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSkinned(
        tester,
        SizedBox.fromSize(
          size: const Size(320, 568),
          child: _Learned(
            child: VoteView(
              me: three,
              pick: null,
              clock: Countdown.held(72),
              onPick: (_) {},
              onLock: (_) {},
            ),
          ),
        ),
      );
      final rows = tester.widgetList<VoteSlip>(find.byType(VoteSlip));
      // Three at 320 x 568 (the banner and the board's frame take their share):
      // the room holds the tall slips, and what is left over is shared out
      // between them, so the board is not empty.
      expect(rows.every((r) => r.size != PlayerRowSize.compact), isTrue);
      expect(find.byType(FadingScroll), findsNothing);
    });

    testWidgets('ten long names on a 320 x 844 phone: every slip reached '
        '(the board scrolls where they do not all fit), the plaque always '
        'on screen', (tester) async {
      await pump(tester, const Size(320, 844), 1);
      final plaque = find.byType(PrimaryButton).last;
      for (final seat in VoteView.votable(me)) {
        final slip = find.widgetWithText(VoteSlip, seat.name);
        await tester.ensureVisible(slip);
        await tester.pumpAndSettle();
        final rect = tester.getRect(slip);
        expect(rect.bottom, lessThan(tester.getTopLeft(plaque).dy));
        expect(rect.top, greaterThanOrEqualTo(0), reason: seat.name);
        expect(tester.getRect(plaque).bottom, lessThanOrEqualTo(844));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('where nothing fits (320 x 568 at text x2), the rows scroll '
        'with the fade below them', (tester) async {
      await pump(tester, const Size(320, 568), 2);
      expect(find.byType(FadingScroll), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a picked slip, slid out, is whole where the rows scroll, '
        'whichever slip it is', (tester) async {
      final choices = [
        for (final seat in VoteView.votable(me)) VoteChoice.player(seat.id),
        VoteChoice.noOne,
      ];
      for (final pick in choices) {
        await pump(tester, const Size(360, 640), 1, pick: pick);
        await tester.pumpAndSettle();
        expect(find.byType(FadingScroll), findsOneWidget);
        // The one slip with two papers: the amber under it, then its own.
        final slip = find.byWidgetPredicate((w) => w is VoteSlip && w.picked);
        final papers = find.descendant(
          of: slip,
          matching: find.byType(PaperPiece),
        );
        expect(papers, findsNWidgets(2));
        expect(find.byType(PaperMark), findsNothing);
        // In the middle where the rows can scroll so far: at an end of them
        // the slip meets the scroll's own edge.
        await Scrollable.ensureVisible(tester.element(slip), alignment: 0.5);
        await tester.pumpAndSettle();
        final mark = tester.renderObject<RenderBox>(papers.last);
        final drawn = mark.localToGlobal(Offset.zero) & mark.size;
        for (RenderObject at = mark; at.parent != null; at = at.parent!) {
          final cut = at.parent!.describeApproximatePaintClip(at);
          if (cut == null) continue;
          final seen = MatrixUtils.transformRect(
            at.parent!.getTransformTo(null),
            cut,
          ).inflate(0.01);
          expect(
            seen.expandToInclude(drawn),
            seen,
            reason: '${at.parent.runtimeType} cuts the slip of $pick',
          );
        }
      }
    });
  });
}

/// A device that has learned every cue (no nudge).
class _Learned extends StatelessWidget {
  const _Learned({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: learnedOverrides(Cue.values.toSet()),
    child: child,
  );
}
