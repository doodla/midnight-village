// The restless table: random fingers on every stage of recorded games while
// the game moves on under them, on phones that stall and lines that lose taps.
// Half the time the hands do what hands do: press, press twice, press and look,
// hold with one finger and touch with another; each has its own rule.
// The seed says it all: FROM=.. COUNT=1 plays the same evening again.
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../helpers/game_events.dart';
import '../helpers/mock_http_client.dart';
import '../helpers/shell_setup.dart';

const seats = {
  'seer': [
    'me_look_stage', 'me_choose_prompt_seer', 'me_discussion_choose_seer',
    'me_voting_unpicked', 'me_results', //
  ],
  'robber': ['me_choose_prompt_robber', 'me_discussion_choose_robber'],
  'troublemaker': [
    'me_choose_prompt_troublemaker', 'me_discussion_choose_troublemaker', //
  ],
  'pack': [
    'me_choose_prompt_window1_sleeper', 'me_choose_prompt_werewolf_pack',
    'me_discussion_choose_werewolf_pack', //
  ],
  'doppelganger': [
    'me_choose_prompt_doppelganger_look', 'me_choose_doppelganger_followup',
    'me_window_2_doppelganger_acted', 'me_discussion_choose_doppelganger', //
  ],
  'drunk': ['me_choose_prompt_drunk', 'me_discussion_choose_drunk'],
  'changer': ['me_talk_ready', 'me_voting_locked', 'me_results'],
  'ten': ['me_talk_ten', 'me_voting_ten'],
};

/// Quicker than this nobody answers what they see.
const seen = 300;

String where(FlutterErrorDetails d) {
  final lines = '${d.stack}'
      .split('\n')
      .where((l) => l.contains('package:midnight_village/'));
  final what = '${d.exception}'.split('\n').first;
  return 'CRASH ${what.replaceAll(RegExp(r'#[0-9a-f]{5}'), '')} @ '
      '${lines.isEmpty ? '?' : lines.first.replaceFirst(RegExp(r'^#\d+\s+'), '')}';
}

bool _inside(RenderObject o, RenderObject of) {
  for (RenderObject? at = o; at != null; at = at.parent) {
    if (identical(at, of)) return true;
  }
  return false;
}

String _plain(String label) =>
    label.replaceAll(RegExp(r'(for|to|Choose) .*'), '..');

String feet() => [
  for (final e in find.byType(PrimaryButton).evaluate())
    if (e.widget case final PrimaryButton b) '${b.label} ${b.tap} ${b.phase}',
].join('|');

class Finger {
  Finger(this.gesture, this.at, this.landed, this.strange, this.card);
  final TestGesture gesture;
  final Offset at;

  /// When it touched the glass, and whether the button under it was not
  /// there [seen] ms before.
  final int landed;
  final String? strange;

  /// The card it rests on, and whether a face has been drawn since.
  final Element? card;
  bool face = false, moved = false;
}

typedef Buttons = List<(Rect, String)>;

void main() {
  final from = int.parse(Platform.environment['FROM'] ?? '0');
  final count = int.parse(Platform.environment['COUNT'] ?? '40');
  final found = <String, List<String>>{};
  var holds = 0;
  tearDownAll(() {
    // ignore: avoid_print
    print('EVENINGS $count from $from; holds $holds, kinds: ${found.length}');
    for (final e in found.entries) {
      // ignore: avoid_print
      print(
        'FOUND ${e.value.length}x ${e.key}\n   first: '
        '${(e.value..sort((a, b) => a.length - b.length)).first}',
      );
    }
  });
  for (var seed = from; seed < from + count; seed++) {
    testWidgets('evening $seed', (tester) async {
      final rnd = Random(seed);
      T any<T>(List<T> of) => of[rnd.nextInt(of.length)];
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(411, 915);
      addTearDown(tester.view.reset);
      final who = any(seats.keys.toList());
      final stages = [for (final s in seats[who]!) recordedMe(s)];
      final line = any(['takes', 'fails', 'hangs']);
      var slow = rnd.nextInt(2) == 0;
      final log = <String>['$seed $who line-$line${slow ? ' slow' : ''}'];
      void fault(String what) => (found[what] ??= []).add(log.join(' '));
      final old = FlutterError.onError;
      FlutterError.onError = (d) => fault(where(d));
      const posts = ['/ready/', '/action/', '/vote/', '/night-results/seen/'];
      final cues = rnd.nextInt(3) > 0 ? Cue.values.toSet() : <Cue>{};
      void lineOf(ShellSetup s) {
        final table = '/lobbies/${s.me['lobby_code']}';
        for (final (m, p) in [
          ('POST', 'play-again'),
          ('POST', 'again'),
          ('POST', 'leave'),
        ]) {
          s.http.answer(m, '$table/$p/', 'Server Error', status: 503);
        }
        s.answerHome();
        for (final p in posts) {
          s.failPost(p);
          if (line == 'hangs') {
            s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}$p');
          }
        }
        // A Ready that lands; all else is lost, so the end can be compared.
        if (line == 'takes') s.answerPost('/ready/', 'game/ready_talk');
      }

      try {
        var setup = await ShellSetup.pump(
          tester,
          stages.first,
          learned: cues,
          before: lineOf,
        );
        var now = 300000; // the glass's own clock, ms
        final drawn = <(int, Buttons)>[];
        final fingers = <Finger>[];
        var lastOwn = 0, faceSince = 0, beat = now;
        var stage = stages.first;
        // The hold says itself when what it covers is up, wherever that is.
        bool faceUp() => find
            .byWidgetPredicate((w) => w is PressHandedOver && w.took)
            .evaluate()
            .isNotEmpty;
        Buttons buttons() => [
          for (final e in find.byType(PrimaryButton).evaluate())
            if ((e.widget as PrimaryButton).onPressed != null)
              if (e.renderObject case final RenderBox b when b.hasSize)
                (
                  b.localToGlobal(Offset.zero) & b.size,
                  (e.widget as PrimaryButton).label.toString(),
                ),
        ];
        String? under(Offset at, Buttons of) => [
          for (final (r, l) in of)
            if (r.contains(at)) l,
        ].lastOrNull;
        Buttons? at(int t) => [
          for (final (drew, b) in drawn)
            if (drew <= t) b,
        ].lastOrNull;
        Future<void> frame(int ms) async {
          if (slow && ms >= 100) {
            // The page stands still: no timer runs, nothing is drawn, then
            // everything at once.
            (tester.binding as AutomatedTestWidgetsFlutterBinding)
                .elapseBlocking(Duration(milliseconds: ms));
            await tester.pump();
          } else {
            await tester.pump(Duration(milliseconds: ms));
          }
          now += ms;
          if (now - beat >= 5000) {
            beat = now;
            setup.ws.addServerEvent(
              GameEvents.beat(
                every: 5.0,
                phase: stage['phase'] as String,
                window: stage['current_wave'] as int,
              ),
            );
          }
          drawn.add((now, buttons()));
          if (drawn.length > 80) drawn.removeAt(0);
          final face = faceUp();
          for (final f in fingers) {
            f.face |= face;
          }
          faceSince = face && fingers.isEmpty
              ? (faceSince == 0 ? now : faceSince)
              : 0;
        }

        Future<void> wait(int ms) async {
          for (var left = ms; left > 0;) {
            final d = min(left, slow ? any([40, 120, 350]) : 40);
            await frame(d);
            left -= d;
          }
        }

        /// Frames as they come, with whole stalls in between on a slow phone.
        Future<void> pass() async {
          final ms = any([20, 60, 130, 200, 400, 1100]);
          log.add('${ms}ms');
          if (slow && ms > 100 && rnd.nextBool()) {
            log.add('still');
            final part = min(ms, any([200, 450, 800]));
            await frame(part);
            await wait(ms - part);
          } else {
            await wait(ms);
          }
        }

        Offset spot() {
          final targets = [
            for (final e
                in find
                    .byWidgetPredicate(
                      (w) => w is PrimaryButton || w is HoldToReveal,
                    )
                    .hitTestable()
                    .evaluate())
              (e.renderObject! as RenderBox).localToGlobal(
                (e.renderObject! as RenderBox).size.center(Offset.zero),
              ),
          ];
          final feet = [for (final (r, _) in drawn.last.$2) r.center];
          return switch (rnd.nextInt(4)) {
            0 when targets.isNotEmpty => any(targets),
            1 when feet.isNotEmpty => any(feet),
            2 => const Offset(205, 850),
            _ => Offset(rnd.nextDouble() * 411, 60 + rnd.nextDouble() * 850),
          };
        }

        final sent = <int>[0];
        int postCount() => setup.http.requests
            .where((r) => r.method == 'POST' && !r.path.endsWith('/seen/'))
            .length;
        Future<void> down({int late = 0}) async {
          final p = spot();
          final landed = now - late;
          final open = find.byType(HeldFace).evaluate().isNotEmpty;
          final button = under(p, buttons());
          final before = under(p, at(landed - seen) ?? const []);
          log.add(
            'down${p.dx.round()},${p.dy.round()}${late > 0 ? '(-$late)' : ''}',
          );
          // What the finger really touches: a sheet may lie over a card.
          final touched = {
            for (final hit in tester.hitTestOnBinding(p).path) hit.target,
          };
          final cards = [
            for (final e in find.byType(HoldToReveal).evaluate())
              if (touched.contains(e.renderObject)) e,
          ];
          final g = await tester.createGesture();
          await g.down(p, timeStamp: Duration(milliseconds: landed));
          fingers.add(
            Finger(
              g,
              p,
              landed,
              button != null &&
                      before != button &&
                      landed - lastOwn > 1500 &&
                      drawn.length > 20
                  ? '"$button" where ${before == null ? 'nothing' : '"$before"'} was'
                  : null,
              // The touch that puts an opened card away is no hold.
              fingers.isEmpty && !open ? cards.lastOrNull : null,
            ),
          );
        }

        Future<void> up(Finger f) async {
          fingers.remove(f);
          log.add('up');
          final held = now - f.landed;
          final mine = f.card;
          final before = postCount();
          await f.gesture.up(timeStamp: Duration(milliseconds: now));
          await frame(slow ? 90 : 20);
          await frame(slow ? 90 : 20);
          if (postCount() > before && f.strange != null) {
            fault(
              'UNSEEN a press sent ${setup.http.requests.last.path.split('/').reversed.elementAt(1)}: ${f.strange}',
            );
          }
          if (postCount() > before) sent.add(now);
          lastOwn = now;
          final shown = f.face || faceUp();
          // (A card that went under the finger is no hold to judge.)
          if (mine != null &&
              mine.mounted &&
              held >= 600 &&
              !f.moved &&
              !shown) {
            if (Platform.environment['SAY'] != null) {
              final b = mine.renderObject;
              final hits = tester
                  .hitTestOnBinding(f.at)
                  .path
                  .map((h) => h.target.runtimeType)
                  .take(14);
              // ignore: avoid_print
              print(
                'BLIND ${f.at} on ${mine.mounted ? (b! as RenderBox).localToGlobal(Offset.zero) & (b as RenderBox).size : 'gone'} ${(mine.widget as HoldToReveal).target} hits $hits',
              );
            }
            fault(
              'BLIND a still hold (0.6 s and more) on a card showed nothing',
            );
          }
        }

        // ---- What hands do, each with its own rule. ----
        List<(String, Map<Object?, Object?>)> postsFrom(int n) => [
          for (final q
              in setup.http.requests
                  .where(
                    (r) => r.method == 'POST' && !r.path.endsWith('/seen/'),
                  )
                  .skip(n))
            (q.path, q.data is Map ? q.data as Map : const {}),
        ];
        String nameOf(Object? id) =>
            [
              for (final p in stage['players'] as List)
                if ((p as Map)['player_id'] == id) p['display_name'] as String,
            ].firstOrNull ??
            '?';

        /// The button a finger at its middle really touches, unchanged for a
        /// second: a fair target.
        (Offset, String)? fair() {
          final old = at(now - 1000);
          if (old == null) return null;
          for (final (r, l) in buttons().reversed) {
            final hit = {
              for (final h in tester.hitTestOnBinding(r.center).path) h.target,
            };
            final reached = find
                .byType(PrimaryButton)
                .evaluate()
                .any(
                  (e) =>
                      !(e.widget as PrimaryButton).tap.held &&
                      '${(e.widget as PrimaryButton).label}' == l &&
                      hit.any(
                        (t) => t is RenderObject && _inside(t, e.renderObject!),
                      ),
                );
            if (reached && old.any((o) => o.$2 == l && o.$1 == r)) {
              return (r.center, l);
            }
          }
          return null;
        }

        Future<void> touch(Offset p, {int ms = 60, int? stamp}) async {
          final g = await tester.createGesture();
          await g.down(p, timeStamp: Duration(milliseconds: stamp ?? now));
          await frame(ms);
          await g.up(timeStamp: Duration(milliseconds: now));
          lastOwn = now;
        }

        /// One fair press: something goes out, and it is what the button said.
        Future<void> press() async {
          await wait(1100);
          final target = fair();
          if (target == null || faceUp()) return;
          final (p, label) = target;
          final n = postCount();
          final before = feet();
          log.add('press"$label"');
          await touch(p);
          await wait(700);
          final out = postsFrom(n);
          if (out.isNotEmpty) sent.add(now);
          final same = feet() == before;
          if (out.isEmpty && same) {
            fault(
              'MUTE "${_plain(label)}" pressed: nothing sent, nothing changed',
            );
          }
          if (out.isEmpty && label == 'Try again') {
            fault('MUTE "Try again" sent nothing');
          }
          for (final (path, body) in out) {
            final named = path.endsWith('/vote/') && body['lock'] == true
                ? [if (body['target_player_id'] case final id?) nameOf(id)]
                : path.endsWith('/action/')
                ? [
                    for (final k in body['picks']! as List)
                      if ((k as Map)['player_id'] case final id?) nameOf(id),
                  ]
                : const <String>[];
            if (label != 'Try again' && !named.every(label.contains)) {
              fault('OTHER "${_plain(label)}" sent another name');
            }
          }
        }

        /// Two taps as one press: never there and back again.
        Future<void> twice() async {
          await wait(1100);
          final target = fair();
          if (target == null || faceUp()) return;
          final gap = any([80, 140, 200, 260]);
          log.add('twice$gap"${target.$2}"');
          final n = postCount();
          await touch(target.$1, ms: 40);
          await frame(gap - 40);
          await touch(target.$1, ms: 40);
          await wait(800);
          final said = [
            for (final (path, body) in postsFrom(n))
              if (path.endsWith('/ready/')) body['ready'],
          ];
          if (said.isNotEmpty) sent.add(now);
          if (said.toSet().length > 1) {
            fault('TWICE two taps $said: said and taken back');
          }
        }

        Offset? cardSpot() => [
          for (final e in find.byType(HoldToReveal).hitTestable().evaluate())
            (e.renderObject! as RenderBox).localToGlobal(
              (e.renderObject! as RenderBox).size.center(Offset.zero),
            ),
        ].lastOrNull;

        /// Look at a card and let go: it shuts, whatever else is on its way.
        Future<void> look({bool second = false}) async {
          final p = cardSpot();
          if (p == null || find.byType(HeldFace).evaluate().isNotEmpty) return;
          final foot = buttons().map((b) => b.$1.center).lastOrNull;
          final card = find.byType(HoldToReveal).hitTestable().evaluate().last;
          final g = await tester.createGesture();
          final ms = any([500, 700, 1000]);
          log.add('look$ms${second ? '+finger' : ''}');
          await g.down(p, timeStamp: Duration(milliseconds: now));
          await wait(ms);
          // (A result the night opens by itself is put away by any touch.)
          final open =
              faceUp() &&
              find
                  .byWidgetPredicate((w) => w is HoldToReveal && w.open)
                  .evaluate()
                  .isEmpty;
          if (open && second) {
            final q = foot != null && rnd.nextBool() ? foot : p;
            log.add('second${q.dx.round()},${q.dy.round()}');
            final n = postCount();
            await touch(q);
            await wait(300);
            if (postCount() > n) sent.add(now);
            // (On the talk Ready may be pressed beside an open My night.)
            if (postCount() > n && stage['phase'] == 'look') {
              fault('HAND a second finger sent something under an open card');
            }
            // (Unless the stage went on, and the card with it.)
            if (!faceUp() && card.mounted) {
              fault('HAND a second finger shut the card the first one holds');
            }
          }
          await g.up(timeStamp: Duration(milliseconds: now));
          lastOwn = now;
          await wait(1500);
          if (open && faceUp()) {
            fault(
              'SECRET a card looked at stays open after the finger is gone',
            );
          }
        }

        /// Another card or slip after the press: what stands is what was sent.
        Future<void> pick() async {
          final cards = [
            for (final e
                in find
                    .byWidgetPredicate(
                      (w) => w is FaceDownCard || w is VoteSlip,
                    )
                    .hitTestable()
                    .evaluate())
              (e.renderObject! as RenderBox).localToGlobal(
                (e.renderObject! as RenderBox).size.center(Offset.zero),
              ),
          ];
          if (cards.isEmpty) return press();
          log.add('pick');
          await touch(any(cards));
          await wait(any([120, 500]));
          final last = [
            for (final (path, body) in postsFrom(0))
              if (path.endsWith('/action/') && body['stage'] == stage['stage'])
                body,
          ].lastOrNull;
          final chosen = [
            for (final e in find.byType(FaceDownCard).evaluate())
              if ((e.widget as FaceDownCard).selected)
                '${(e.widget as FaceDownCard).ownerName ?? (e.widget as FaceDownCard).caption}',
          ];
          if (last != null && chosen.isNotEmpty) {
            final picks = [
              for (final k in last['picks']! as List)
                if ((k as Map)['player_id'] case final id?)
                  nameOf(id)
                else if (k['center_index'] case final int i)
                  const ['Left', 'Middle', 'Right'][i]
                else
                  'You',
            ];
            if (!chosen.every(picks.contains)) {
              fault('OTHER the board shows other cards than were sent');
            }
          }
        }

        Future<void> hands() async {
          for (final f in [...fingers]) {
            await up(f);
          }
          for (var i = 0, n = 1 + rnd.nextInt(4); i < n; i++) {
            switch (rnd.nextInt(8)) {
              case 0 || 1:
                await pick();
              case 2 || 3 || 4:
                await press();
              case 5:
                await twice();
              case 6:
                await look();
              case _:
                await look(second: true);
            }
          }
        }

        Future<void> step() async {
          if (rnd.nextInt(5) < 2) return hands();
          final k = rnd.nextInt(10);
          if (fingers.isEmpty || k < 2 && fingers.length < 2) {
            await down();
            if (fingers.length == 1 && fingers.last.card != null && k < 6) {
              // The game's own gesture: rest on the card, look, let go.
              final ms = any([600, 900, 1400]);
              log.add('hold$ms');
              holds++;
              await wait(ms);
              return up(fingers.last);
            }
          } else if (k < 5) {
            log.add('slide');
            fingers.last.moved = true;
            await fingers.last.gesture.moveBy(
              Offset(rnd.nextDouble() * 160 - 80, rnd.nextDouble() * 160 - 80),
              timeStamp: Duration(milliseconds: now),
            );
          } else {
            await up(any(fingers));
          }
          await pass();
        }

        await wait(1200);
        for (final next in [...stages.skip(1), null]) {
          for (var i = 0, n = rnd.nextInt(8); i < n; i++) {
            await step();
          }
          if (next == null) break;
          log.add('->${next['phase']}');
          for (final f in fingers) {
            f.moved = true; // the card under it may go: no hold to judge
          }
          setup.answerMe(next);
          if (next['phase'] == 'results') setup.answerResults();
          stage = next;
          // One time in five a word of the server's is lost on the way.
          if (rnd.nextInt(5) > 0) {
            setup.ws.addServerEvent(GameEvents.ownView(next));
          } else {
            log.add('unheard');
          }
          if (next['phase'] == 'results') {
            if (rnd.nextInt(5) > 0) {
              setup.ws.addServerEvent(GameEvents.gameResults());
            } else {
              log.add('results-unheard');
            }
          }
          await frame(0);
          await frame(20);
          await wait(any([0, 0, 40, 160, 700]));
          if (slow && fingers.isEmpty && rnd.nextBool()) {
            // The page stands still; a finger lands meanwhile, heard after.
            final stall = any([200, 500, 900, 2500]);
            log.add('stall$stall');
            await frame(stall);
            await down(late: rnd.nextInt(stall));
            await frame(20);
          }
        }
        while (fingers.isNotEmpty) {
          await up(fingers.last);
          await wait(60);
        }
        // Whatever was tapped, nothing reached the table: a phone that is
        // opened now shows the truth, and this one may not claim more.
        for (var i = 0; i < 30; i++) {
          await frame(500);
        }
        if (faceSince > 0 && now - faceSince > 5000) {
          fault('SECRET a face stays up with no finger on the glass');
        }
        Set<String> claims() => {
          for (final e in find.byType(PrimaryButton).evaluate())
            if (e.widget case final PrimaryButton b)
              if (b.phase == ButtonPhase.done || b.phase == ButtonPhase.on)
                'button "${'${b.label}'.replaceAll(RegExp(r'\d+'), 'N')}"',
          for (final e in find.byType(VoteSlip).evaluate())
            if ((e.widget as VoteSlip).sealed) 'a sealed vote',
        };
        // A card the night opened stays until it is touched, on purpose.
        final last = await tester.createGesture();
        await last.down(
          const Offset(6, 500),
          timeStamp: Duration(milliseconds: now),
        );
        await frame(60);
        await last.up(timeStamp: Duration(milliseconds: now));
        await wait(3000);
        String says() => [
          for (final e in find.byType(Text).evaluate())
            (e.widget as Text).data ??
                (e.widget as Text).textSpan?.toPlainText(),
        ].join(' | ');
        if (Platform.environment['SAY'] != null) {
          // ignore: avoid_print
          print('SAYS $log\n${says()}');
        }
        final mine = claims();
        final screen = setup.screenOn(tester);
        final canPress = buttons().isNotEmpty;
        log.add('close');
        slow = false; // the phone compared with is a good one
        await setup.close(tester);
        final end = stages.last;
        setup = await ShellSetup.pump(
          tester,
          end,
          learned: cues,
          before: lineOf,
        );
        await wait(1500);
        final truth = claims();
        if (Platform.environment['SAY'] != null) {
          // ignore: avoid_print
          print('NEW PHONE ${says()}');
        }
        if (setup.screenOn(tester) != screen) {
          fault(
            'STUCK on $screen, a new phone is on ${setup.screenOn(tester)}',
          );
        } else {
          // (A Ready that landed is told by the server, not by this file.)
          for (final c
              in line == 'takes' ? <String>{} : mine.difference(truth)) {
            fault(
              'UNTRUE $c, and the table has nothing (sent ${sent.length - 1 > 0})',
            );
          }
          if (!canPress && buttons().isNotEmpty) {
            fault('STUCK no button acts on $screen, on a new phone one does');
          }
        }
        await setup.close(tester);
      } finally {
        FlutterError.onError = old;
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
