// The talk opens with My night sealed, for every role (owner, 29 November
// 2026: "Hide it until I hold"): from the dawn's first frame to rest, nobody
// beside the phone can read its night from it. Held, it shows; let go, it
// hides; the first hold is the ack. Nothing on it at rest tells a role that
// woke from one that slept: the seal stirs for the unlearned hold alone.
//
// Its four comparisons (the hold learned or not, on two phones) are long, so
// each is a part, one test file each (`talk_opens_sealed_1of4_test.dart` ...),
// which run side by side; the first part has the rest too. A comparison is
// never cut: its roles share one recording of what they are compared with.
// talk_opens_sealed_all.dart is every part in one file, for a deliberate
// break to run one named test of it.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_light.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/you_tag.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart'
    show MyNightPanel;

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/same_for_every_role.dart';
import '../../../helpers/screen_sweep.dart' show sweepScales, sweepSizes;
import '../../../helpers/shell_setup.dart';

/// Every recorded `/me/` of the talk as a night ends: one per role and
/// night the server records.
final _talks = recordedRoles('me_discussion_');

/// A role the server gives no night results: it slept.
const _slept = 'me_discussion_choose_villager';

/// The night's ack as recorded, and "Ready to vote" answered as this phone
/// would hear it: done, with every other seat still to go but those its
/// `/me/` says left.
void _answerAck(ShellSetup s) {
  s.answerPost('/night-results/seen/', 'game/night_results_seen');
  final me = s.me['player_id'];
  final gone =
      (s.me['progress'] as Map<String, dynamic>?)?['gone'] as List? ?? const [];
  final seats = [
    for (final p in s.me['players'] as List)
      if (!gone.contains(p['player_id'])) p['player_id'],
  ];
  final ready = ContractSamples.map('http/game/ready_talk');
  final progress = ready['progress'] as Map<String, dynamic>;
  s.http.answer('POST', '/onuw/games/${s.gameId}/ready/', {
    ...ready,
    'progress': {
      ...progress,
      'done': 1,
      'needed': seats.length,
      'pending': [
        for (final id in seats)
          if (id != me) id,
      ],
      'gone': gone,
    },
  });
}

void _expectSealed(String why) {
  expect(find.byType(NightStoryView), findsNothing, reason: why);
  expect(find.byType(MyNightPanel), findsNothing, reason: why);
}

TalkView? _talkAt(Element? at) => at?.widget as TalkView?;

Element? get _talk => find.byType(TalkView).evaluate().firstOrNull;

/// 08 before a hold or a tap on My night, under each recorded night against another seat at its
/// table (one that slept, when the table has one): the same in every frame,
/// and after a short tap or a hold on any other part (owner, 29 November 2026:
/// "Hide it until I hold").
final _sealed = SameForEveryRole(
  what: '08 before a hold',
  slept: (role) => (recordedMe(role)['night_results'] as List).isEmpty,
  fix:
      'the opening may read learned cues only, never the report or the ack '
      'count',
  volatile: {
    'their sigil': Volatile(
      'the player\'s own token on their tag: whose phone it is, which the '
      'table knows, not what their night was',
      read: () {
        final me = _talkAt(_talk)?.me;
        final token = me?.seats
            .where((s) => s.id == me.playerId)
            .firstOrNull
            ?.token;
        return token == null ? null : _talk!.skin.art.token(token).path;
      },
      drawnFor: (w) => w is ArtPicture ? w.image.path : null,
    ),
    'their seat': Volatile(
      'the player\'s own tag, "You" on it and pressed flat once they are '
      'ready, sits in their seat: whose phone it is, where they sit at the '
      'table',
      read: () {
        final me = _talkAt(_talk)?.me;
        return me?.seats.where((s) => s.id == me.playerId).firstOrNull?.name;
      },
      drawnFor: (w) => w is NameTag ? w.name : null,
      // Still to go, "You" alone is masked (another's sigil is there); done,
      // the whole tag, turned: which one differs by seat, not role.
      shownBy: (w) =>
          w is YouTag || (w is NameTag && w.you && w.state == TagState.done),
      cast: (e) => switch (e.widget) {
        NameTag() => _reachOver(e, 0),
        final YouTag you => _reachOver(e, you.bleed?.distance ?? 0),
        _ => EdgeInsets.zero,
      },
    ),
  },
  noHold: const {
    HoldToReveal:
        'holding My night is the reveal: what it shows is the night itself '
        '(held by the tests above)',
  },
  noTap: const {
    HoldToReveal:
        'a tap on My night is the reveal too, for a moment (the owner\'s rule '
        'on secrets; held by the tests above)',
  },
);

/// How far the raised paper at [e] paints past its box, where a part of it
/// ([hang]: "You"'s plate) reaches past it too.
EdgeInsets _reachOver(Element e, double hang) =>
    _reach(e.ground.elevation.selected.litBy(e), PaperPiece.lift) +
    EdgeInsets.all(hang);

/// How far a paper lifted by [lift] and casting [shadows] paints past its
/// place.
EdgeInsets _reach(List<BoxShadow> shadows, Offset lift) {
  var reach = EdgeInsets.only(top: -lift.dy);
  for (final s in shadows) {
    final blur = s.blurRadius + s.spreadRadius;
    reach = EdgeInsets.fromLTRB(
      math.max(reach.left, blur - s.offset.dx),
      math.max(reach.top, blur - s.offset.dy),
      math.max(reach.right, blur + s.offset.dx),
      math.max(reach.bottom, blur + s.offset.dy),
    );
  }
  return reach;
}

/// A phone and its text size.
typedef _Phone = ({Size size, double text});

/// A large phone (412 wide), so the board's plan is a large phone's; and the
/// smallest at the largest text, where the note is low and the deck is names.
final _Phone _large = (
  size: sweepSizes.firstWhere((s) => s.width == 412),
  text: 1,
);
final _Phone _small = (size: sweepSizes.first, text: sweepScales.last);

/// Puts [tester]'s view at [size]; what it returns puts it back.
void Function() _onPhone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  return tester.view.resetPhysicalSize;
}

/// [name]'s talk on [phone], which has [learned], from its first frame.
PumpRole _talkOf(Set<Cue> learned, _Phone phone) => (tester, name) async {
  final back = _onPhone(tester, phone.size);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(name),
    learned: learned,
    textScale: phone.text,
    before: _answerAck,
  );
  return () async {
    await s.close(tester);
    back();
  };
};

/// Every frame from now until [length] has gone by, sealed.
Future<void> _sealedThrough(WidgetTester tester, Duration length) async {
  const frame = Duration(milliseconds: 16);
  for (var t = Duration.zero; t < length; t += frame) {
    await tester.pump(frame);
    _sealedNow(t);
  }
}

void _sealedNow(Duration t) {
  if (find.byType(TalkView).evaluate().isNotEmpty) _expectSealed('at $t');
}

/// How many parts the comparisons are dealt over.
const talkOpensSealedParts = 4;

/// The `main` of part [part] (1 to [talkOpensSealedParts]), or of every part (null).
void runTalkOpensSealed(int? part) {
  test('every role has a recorded talk', () {
    expect(_talks.length, greaterThan(20));
    expect(_talks, contains(_slept));
  });

  if (part == null || part == 1) {
    _everyRoleSealed();
    _fromTheNightBoard();
  }
  var dealt = 0;
  bool mine() => dealt++ % talkOpensSealedParts == part! - 1;
  for (final (cues, learned) in [
    ('learned', Cue.values.toSet()),
    ('not learned', <Cue>{}),
  ]) {
    for (final (at, phone) in [
      ('', _large),
      (', the smallest phone and largest text', _small),
    ]) {
      if (part != null && !mine()) continue;
      sameForEveryRole(
        _sealed,
        label: ', the hold $cues$at',
        roles: _talks,
        pump: _talkOf(learned, phone),
        everyFrame: _sealedNow,
      );
    }
  }
}

void _everyRoleSealed() {
  for (final name in _talks) {
    testWidgets('$name: sealed from the first frame and at rest; held it '
        'shows and acknowledges; let go it hides', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe(name),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      _expectSealed('the first frame');
      await _sealedThrough(tester, SealedNote.stirTime + Motion.scene);
      await s.settle(tester);
      _expectSealed('at rest');
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0, reason: 'nothing seen yet');

      final finger = await holdDown(tester, find.byType(SealedNote));
      expect(find.byType(NightStoryView), findsOneWidget, reason: 'held');
      await finger.up();
      await tester.pump();
      _expectSealed('let go');
      await s.settle(tester);
      expect(s.posts('/night-results/seen/'), 1, reason: 'the first hold');

      await pressLikeAFinger(tester, find.byType(SealedNote));
      await tester.pump();
      expect(find.byType(NightStoryView), findsOneWidget, reason: 'tapped');
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      _expectSealed('it covers by itself');
      await s.close(tester);
    });

    testWidgets('$name: the first tap on My night shows it, taught or not', (
      tester,
    ) async {
      for (final learned in [Cue.values.toSet(), <Cue>{}]) {
        final s = await ShellSetup.pump(
          tester,
          recordedMe(name),
          learned: learned,
          before: _answerAck,
        );
        await s.settle(tester);
        await pressLikeAFinger(tester, find.byType(SealedNote));
        await tester.pump();
        await tester.pump();
        expect(
          find.byType(NightStoryView),
          findsOneWidget,
          reason: learned.isEmpty ? 'not taught' : 'taught',
        );
        await tester.pump(const Duration(seconds: 30));
        await tester.pump();
        _expectSealed('it covers by itself');
        await s.close(tester);
      }
    });
  }
}

void _fromTheNightBoard() {
  const seer = 'me_discussion_choose_seer';
  sameForEveryRole(
    _sealed.narrowed(
      const Narrowed(
        TalkScreen,
        'the night board leaving is 06\'s own, and differs by role by design '
        '(the sweep\'s own card rule holds it, sweep_run.dart)',
        leaving: NightScreen,
      ),
    ),
    label: ', the dawn from the night board',
    roles: const [_slept, seer],
    pump: (tester, talk) async {
      final back = _onPhone(tester, _large.size);
      final s = await ShellSetup.pump(
        tester,
        recordedMe(
          talk == seer ? 'me_choose_chosen' : 'me_choose_prompt_villager',
        ),
        learned: Cue.values.toSet(),
        before: _answerAck,
      );
      await s.settle(tester);
      s.answerMe(recordedMe(talk));
      s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      return () async {
        await s.settle(tester);
        expect(find.byType(TalkScreen), findsOneWidget);
        _expectSealed('at rest');
        expect(s.posts('/night-results/seen/'), 0);
        await s.close(tester);
        back();
      };
    },
    everyFrame: _sealedNow,
  );
}
