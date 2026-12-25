import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_story.dart';
import 'package:midnight_village/design_system/primitives/swap_arrows.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/story_samples.dart';

// The card once the night is over (`NightReport.you`, `talk: true`), on every
// recorded night: how you win first, then last night in the past, then
// whether the card may have moved since, in My night's own words.

final _nights = {...allNights, ...joinedNights, ...worstNights};

RoleSteps _steps(Map<String, dynamic> talk, {bool past = true}) {
  final me = turnOver(talk);
  return NightReport.fromMe(
    me,
  ).you(ChoosePrompt.fromMe(me), talk: past).pages.single.steps!;
}

List<String> _slip(Map<String, dynamic> talk) {
  final story = NightStory.of(NightReport.fromMe(talk));
  return [
    story.line.text,
    story.inChips.text,
    story.brief.text,
    ?story.unplayed,
    ...story.wins.lines,
  ];
}

/// The night [name], its Insomniac's last look showing [role].
Map<String, dynamic> _found(String name, RoleId role) {
  final me = _nights[name]!();
  final look = (me['night_results'] as List).last as Map;
  (look['revealed_info'] as Map)['current_role'] = role.displayName;
  return me;
}

/// The night [name], the card its Robber took being [role]'s.
Map<String, dynamic> _took(String name, RoleId role) {
  final me = _nights[name]!();
  final act = (me['night_results'] as List).cast<Map>().singleWhere(
    (e) => e['action_type'] == 'swap_with_player',
  );
  (act['revealed_info'] as Map)['new_role'] = role.displayName;
  return me;
}

const _unplayed = "You didn't do its night action.";

/// Every role with a turn that told nothing, dealt and copied.
Map<String, Map<String, dynamic>> _toldNothing() => {
  for (final role in RoleId.values)
    if (role != RoleId.doppelganger) ...{
      'told nothing, ${role.name}': allNights['villager']!()
        ..['your_role'] = {
          ...allNights['villager']!()['your_role'] as Map<String, dynamic>,
          'original_role': role.displayName,
        }
        ..['night_results'] = <Map<String, dynamic>>[],
      'told nothing, copied ${role.name}': nightOver(
        role,
      )..['night_results'] = [(nightOver(role)['night_results'] as List).first],
    },
};

/// The words of a night still being played.
final _nightOnly = RegExp(
  r"\bTonight\b|By morning|may swap|\bYou sleep\b|You see nothing|"
  r"They don't see|don't look|don't do|(are|is) the (Werewol|Masons)|You may look|won't change|swaps it|can swap|"
  r'You are the only|^No player (is|was)|; no player (is|was)|Your card is (still|now)|You are now$',
);

void main() {
  test('no night-only word on any card or slip, for every role and result', () {
    final all = {
      for (final MapEntry(:key, :value) in _nights.entries) key: value(),
      ..._toldNothing(),
      for (final role in RoleId.values) ...{
        'insomniac, ${role.name}': _found('insomniac-changed', role),
        'copied insomniac, ${role.name}': _found(
          'doppelganger-insomniac-changed',
          role,
        ),
      },
    };
    for (final MapEntry(key: night, value: me) in all.entries) {
      final card = _steps(me);
      for (final words in [...card.spoken, ...card.text.lines, ..._slip(me)]) {
        expect(words, isNot(matches(_nightOnly)), reason: night);
      }
    }
  });

  test(
    'how you win, last night, then what My night says of the card since',
    () {
      for (final MapEntry(key: night, value: talk) in _nights.entries) {
        final text = _steps(talk()).text;
        expect(text.parts, [
          ?text.vote,
          text.wins,
          text.night,
          text.morning,
        ], reason: night);
        expect(text.night.label, 'Last night');
        expect(text.morning.label, isNull);
        expect(text.morning.lines, [
          NightReport.fromMe(talk()).wins.since,
        ], reason: night);
      }
    },
  );

  test('a card lies face up only where this phone saw it, or where nobody '
      'could have swapped it yet: every night, in every kind of deck', () {
    const swappers = [
      RoleId.doppelganger,
      RoleId.robber,
      RoleId.troublemaker,
      RoleId.drunk,
    ];
    var gave = 0;
    for (final MapEntry(key: night, value: of) in _nights.entries) {
      final own = {
        for (final entry in of()['roles_in_game'] as List)
          (entry as Map)['role'] as String,
      };
      for (final deck in [
        own,
        {...own, 'Doppelganger'},
        if (NightReport.fromMe(of()).dealt != RoleId.doppelganger)
          own.difference({'Doppelganger'}),
      ]) {
        final me = of()
          ..['roles_in_game'] = [
            for (final role in deck) {'role': role, 'count': 1},
          ];
        final report = NightReport.fromMe(me);
        final copy = switch (report.windowOne) {
          final CopiedResult copied => copied,
          _ => null,
        };
        final played = copy?.role ?? report.dealt;
        final results = [?report.saw, ?copy?.followUp];
        final seen = {
          if (copy != null) (copy.name, copy.role),
          for (final result in results) ...{
            if (result case SeerPlayerResult(:final name, :final role))
              (name, role),
            if (result.told case final told?)
              for (final name in told.names) (name, told.role),
          },
        };
        final center = {
          for (final result in results) ...{
            if (result case SeerCenterResult(:final cards)) ...cards,
            if (result case LoneWerewolfResult(look: final look?)) look,
          },
        };
        // Who swaps before this player's turn: a copy's comes first of all.
        final before = copy != null
            ? const <RoleId>[]
            : swappers.takeWhile((role) => role != played);
        final swapped = before.any(report.inGame.contains);
        for (final past in [true, false]) {
          final reason = '$night, $deck, ${past ? 'morning' : 'night'}';
          for (final piece in _steps(me, past: past).act) {
            if (piece case CardPiece(
              :final role?,
              :final label,
            ) when !seen.contains((label, role))) {
              gave++;
              expect(role, report.dealt, reason: reason);
              expect(swapped, isFalse, reason: '$reason: $label');
            }
            if (piece is CenterPiece) {
              for (final (i, role) in piece.cards.indexed) {
                if (role != null) {
                  expect(center, contains((i, role)), reason: reason);
                }
              }
            }
          }
        }
      }
    }
    expect(gave, greaterThan(0), reason: 'the Robber\'s own is still shown');
  });

  test('what each night says of itself', () {
    for (final MapEntry(key: night, value: lines) in {
      'villager': ['You slept.', 'You saw nothing.'],
      'robber': ["You took Ana's card and became the Seer.", _unplayed],
      'robber-kept': ['You did nothing.'],
      'minion': ["They didn't see you."],
      'minion-none': ['No player started as a Werewolf.'],
      'doppelganger-minion-none': ['No player started as a Werewolf.'],
      'mason-alone': [
        'No other player started as a Mason.',
        'The other Mason card was in the center.',
      ],
      'werewolf-lone': [
        'No other player started as a Werewolf.',
        'You did nothing.',
      ],
      'insomniac-same': ['You are still the Insomniac.'],
      'insomniac-changed': ['Swapped! You are now a Werewolf.', _unplayed],
      'doppelganger-insomniac-changed': [
        "You copied Ben's Insomniac card.",
        'Swapped! You are now a Werewolf.',
        _unplayed,
      ],
      copiedNights[RoleId.insomniac]!: [
        'You copied Ben and are still an Insomniac.',
      ],
      copiedNights[RoleId.villager]!: ['You slept.'],
    }.entries) {
      expect(_steps(_nights[night]!()).text.night.lines, lines, reason: night);
    }
  });

  test('the Insomniac goes by the card she was dealt: a copied one who finds '
      'an Insomniac was swapped too', () {
    final copied = _found('doppelganger-insomniac-changed', RoleId.insomniac);
    const swapped = 'Swapped! You are now the Insomniac.';
    expect(_steps(copied).text.night.lines.last, swapped);
    expect(_slip(copied).first, swapped);

    final found = _found('insomniac-changed', RoleId.doppelganger);
    expect(_steps(found).text.night.lines, [
      'Swapped! You are now the Doppelganger.',
      _unplayed,
    ]);
    expect(_steps(found).text.wins.lines, [RoleCopy.doppelgangerCardWins]);
  });

  test('whoever\'s phone showed them a new card is told that its night action '
      'is not theirs, but for a role without one and the role they played', () {
    const asleep = {RoleId.villager, RoleId.tanner, RoleId.hunter};
    for (final (night, played, body) in [
      ('robber', RoleId.robber, _took),
      (copiedNights[RoleId.robber]!, RoleId.robber, _took),
      ('insomniac-changed', RoleId.insomniac, _found),
      ('doppelganger-insomniac-changed', RoleId.insomniac, _found),
    ]) {
      final copy = night != 'robber' && night != 'insomniac-changed';
      for (final role in RoleId.values) {
        // Her own card, still there.
        if (played == RoleId.insomniac &&
            role == (copy ? RoleId.doppelganger : played)) {
          continue;
        }
        final reason = '$night, now ${role.name}';
        final told = role != played && !asleep.contains(role);
        final me = body(night, role);
        final now = _steps(me, past: false).text;
        final after = _steps(me).text;
        final became = 'You are now ${RoleText.theOne(role)}.';
        expect(
          now.night.lines.skip(copy ? 1 : 0),
          told ? [became, "You don't do its night action."] : isEmpty,
          reason: reason,
        );
        expect(after.night.lines.contains(_unplayed), told, reason: reason);
        expect(after.vote != null, role == RoleId.hunter, reason: reason);
        final story = NightStory.of(NightReport.fromMe(me));
        expect(story.unplayed, told ? _unplayed : null, reason: reason);
        expect(story.spoken.contains(_unplayed), told, reason: reason);
        // The Doppelganger's card in hand: not a word of what she copied.
        if (role == RoleId.doppelganger) {
          expect(after.wins.lines, [RoleCopy.doppelgangerCardWins]);
        }
      }
    }
  });

  test('nobody else is told of a night action that is not theirs', () {
    for (final MapEntry(key: night, value: me) in {
      ..._nights,
      ..._toldNothing().map((k, v) => MapEntry(k, () => v)),
    }.entries) {
      final types = {
        for (final e in me()['night_results'] as List)
          (e as Map)['action_type'],
      };
      if (types.contains('swap_with_player') || types.contains('insomniac')) {
        continue;
      }
      final words = [
        ..._steps(me()).text.lines,
        ..._steps(me(), past: false).text.lines,
        NightStory.of(NightReport.fromMe(me())).spoken,
      ];
      for (final line in words) {
        expect(line, isNot(contains('its night action')), reason: night);
      }
    }
  });

  test('the slip says it in the same strings', () {
    for (final night in [
      'villager',
      'robber',
      'robber-kept',
      'werewolf-lone',
      'minion-none',
      'insomniac-same',
      'insomniac-changed',
      'doppelganger-insomniac-changed',
      copiedNights[RoleId.insomniac]!,
    ]) {
      final me = _nights[night]!();
      expect(_slip(me).first, isIn(_steps(me).text.night.lines), reason: night);
    }
    expect(
      _slip(_nights['doppelganger-minion-none']!()).first,
      endsWith('; no player started as a Werewolf.'),
    );
    final mason = _nights['mason-alone']!();
    expect(_slip(mason).first, _steps(mason).text.night.lines.join(' '));
  });

  test('with the smallest deck a night can have, card and slip name and draw '
      'only roles in it, and no example', () {
    final nights = {
      for (final MapEntry(:key, :value) in _nights.entries) key: value(),
      ..._toldNothing(),
      for (final role in RoleId.values)
        for (final night in ['robber', copiedNights[RoleId.robber]!])
          '$night, took ${role.name}': _took(night, role),
    };
    for (final MapEntry(key: night, value: me) in nights.entries) {
      final before = NightReport.fromMe(me);
      final story = NightStory.of(before);
      // What this phone was shown, by its own record.
      final shown = {
        before.dealt,
        for (final row in story.rows)
          for (final card in row) ...{?card.role, ?card.face},
      };
      for (final (extra, deck) in [
        ('nothing else', shown),
        (
          'a Seer game',
          {...shown, RoleId.seer, RoleId.werewolf, RoleId.villager},
        ),
      ]) {
        final reason = '$night, with $extra';
        final small = {
          ...me,
          'roles_in_game': [
            for (final role in deck) {'role': role.displayName, 'count': 1},
          ],
        };
        final report = NightReport.fromMe(small);
        for (final past in [true, false]) {
          final card = _steps(small, past: past);
          expect(card.text.inGame, deck, reason: reason);
          expect(card.text.became, report.became, reason: reason);
          final words = [
            ...card.spoken,
            ...card.text.lines,
            if (past) ...[..._slip(small), NightStory.of(report).spoken],
          ];
          for (final line in words) {
            for (final role in RoleId.values) {
              // The team's name always stays, but where a card "may be" one.
              if (deck.contains(role) ||
                  role == RoleId.werewolf &&
                      (!line.contains('It may be') ||
                          deck.contains(RoleId.minion))) {
                continue;
              }
              expect(
                line,
                isNot(matches('\\b${role.displayName}')),
                reason: '$reason, past $past',
              );
            }
          }
          if (!past) continue;
          for (final piece in card.act) {
            final roles = switch (piece) {
              CardPiece(:final role) => [role],
              CenterPiece(:final cards) => cards,
              _ => const <RoleId?>[],
            };
            expect(shown, containsAll(roles.nonNulls.toSet()), reason: reason);
          }
          final win = card.winCard;
          // The rule itself: a Werewolf who dies, or whom the Minion spares.
          final rule =
              win.role == RoleId.werewolf &&
              (win.dead || card.role == RoleId.minion);
          if (!rule) {
            expect(win.role, anyOf(isNull, card.role), reason: reason);
          }
        }
      }
    }
  });

  test('only the card after the night is in the past', () {
    for (final MapEntry(key: night, value: talk) in _nights.entries) {
      final text = _steps(talk(), past: false).text;
      expect(text.night.label, 'Tonight', reason: night);
      expect(text.morning.label, 'By morning', reason: night);
      expect(text.parts.first, text.night, reason: night);
    }
  });

  test('nobody could swap it, or nobody did after you: only where the set '
      'makes it true', () {
    const others = [
      RoleId.robber,
      RoleId.troublemaker,
      RoleId.doppelganger,
      RoleId.drunk,
      RoleId.insomniac,
      RoleId.minion,
    ];
    const swappers = {RoleId.robber, RoleId.troublemaker};
    for (final by in RoleId.values) {
      for (var pick = 0; pick < 1 << others.length; pick++) {
        for (final copy in [false, true]) {
          for (final took in [false, if (by == RoleId.robber) true]) {
            final set = {
              by,
              if (copy) RoleId.doppelganger,
              for (final (i, role) in others.indexed)
                if (pick & (1 << i) != 0) role,
            };
            final said = RoleText.since(
              by: by,
              copy: copy,
              took: took,
              inGame: set,
            );
            final reason = '${by.name}, copy $copy, took $took, in $set';
            final rivals = copy
                ? set.intersection(swappers)
                : set.intersection(swappers).difference({by});
            if (said == RoleCopy.nobodySwapped) {
              expect(rivals, isEmpty, reason: reason);
              expect(
                by,
                isNot(anyOf(RoleId.robber, RoleId.drunk)),
                reason: '$reason: that turn could move the card itself',
              );
              expect(
                swappers.contains(by) && set.contains(RoleId.doppelganger),
                isFalse,
                reason: reason,
              );
            }
            if (by == RoleId.robber && took && !copy) {
              expect(
                said,
                set.contains(RoleId.troublemaker)
                    ? RoleCopy.askAround
                    : 'Nobody swapped it after you.',
                reason: reason,
              );
            }
            if (by == RoleId.robber && said != RoleCopy.askAround) {
              expect(said, 'Nobody swapped it after you.', reason: reason);
            }
            if (by == RoleId.drunk) {
              expect(
                said,
                copy && rivals.isNotEmpty
                    ? RoleCopy.askAround
                    : 'Nobody swapped it after you.',
                reason: reason,
              );
            }
          }
        }
      }
    }
  });

  for (final night in ['hunter', 'robber', 'insomniac-same', 'villager']) {
    testWidgets('$night: the win is over the portrait, the swap line under '
        'it, with its arrows only where the card may have moved', (
      tester,
    ) async {
      final me = turnOver(_nights[night]!());
      final content = NightReport.fromMe(
        me,
      ).you(ChoosePrompt.fromMe(me), talk: true);
      await pumpSkinned(
        tester,
        Center(
          child: SizedBox(
            width: HeldFace.widthFor(360),
            child: HeldFace(page: 0, content: content),
          ),
        ),
      );
      final text = content.pages.single.steps!.text;
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      final portrait = top(NightCopy.you);
      expect(top(text.wins.label!), lessThan(portrait));
      if (text.vote case final vote?) {
        expect(top(vote.label!), lessThan(top(text.wins.label!)));
      }
      final since = text.morning.lines.single;
      expect(top(since), greaterThan(portrait));
      final arrows = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is SwapArrows,
      );
      // A swap in the picture has its own.
      expect(
        arrows.evaluate().length -
            content.pages.single.steps!.act.whereType<SwapPiece>().length,
        since == RoleCopy.askAround ? 1 : 0,
      );
    });
  }
}
