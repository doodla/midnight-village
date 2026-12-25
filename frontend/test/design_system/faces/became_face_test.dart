import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/sheet/story_samples.dart';

// "You" once the Doppelganger's look is back: the role she is now, until the
// night ends. Every copied role and every result here is one the server
// recorded (became_samples.dart).

FaceContent _you(Map<String, dynamic> me) =>
    NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));

/// The roles in the set [me] was recorded with: her card's words go by it.
Set<RoleId> _set(Map<String, dynamic> me) => NightReport.fromMe(me).inGame;

void main() {
  test('the recordings hold a copy of every role but her own', () {
    expect(copiedNights.keys.toSet(), {
      for (final role in RoleId.values)
        if (role != RoleId.doppelganger) role,
    });
  });

  for (final role in copiedNights.keys) {
    test('${role.displayName} copied: in both windows one page says the role '
        'she is by its own card and text', () {
      for (final window in [1, 2]) {
        final me = afterLook(role, window: window);
        final page = _you(me).pages.single;
        expect(page.name, role.displayName, reason: 'window $window');
        expect(page.portrait, RoleFacePortrait(role));
        final steps = page.steps!;
        expect(steps.over, NightCopy.youAreNow);
        expect(steps.text.tag, RoleText.of(role).tag);
        expect(
          steps.text.lines,
          RoleText.copied(role, inGame: _set(me)).lines,
          reason:
              'she never had this card to read: all its words; not whom '
              'she copied, she picked them a second ago',
        );
      }
    });

    // Those whose own turn moves or shows her card have their tests below.
    if ({RoleId.robber, RoleId.drunk, RoleId.insomniac}.contains(role)) {
      continue;
    }
    test('${role.displayName} copied, the night over: the role she is still '
        'leads, with how it wins', () {
      final me = nightOver(role);
      final face = _you(me);
      final shown = resultOf(role);
      final page = face.pages.first;
      expect(page.name, role.displayName);
      final steps = page.steps!;
      final usual = RoleText.copied(role, inGame: _set(me));
      expect(steps.over, NightCopy.youAreNow);
      expect(steps.text.wins.lines, usual.wins.lines);
      expect(steps.text.morning.lines, usual.morning.lines);
      if (shown?.told case final team?) {
        expect(steps.act, team.steps(usual).act);
        expect(steps.told, team.spoken);
      } else if (shown != null) {
        expect(steps.text.night.lines, [
          ...shown.lines,
          'You copied ${copiedName(role)}.',
        ], reason: 'what her turn told her stands where the words did');
      } else {
        expect(steps.text.night.lines, usual.night.lines);
      }
    });
  }

  test('a copied Robber who took a card is that card now, and hers is with '
      'the player it came from', () {
    final page = _you(nightOver(RoleId.robber)).pages.single;
    final took = resultOf(RoleId.robber)! as RobbedResult;
    final steps = page.steps!;
    expect(page.name, took.role.displayName);
    expect(steps.over, "You took ${took.name}'s card");
    expect(steps.act, [
      const LookPiece(),
      CardPiece(RoleId.robber, label: copiedName(RoleId.robber)),
      const SwapPiece(),
      CardPiece(RoleId.doppelganger, label: took.name),
    ]);
    expect(steps.text.night.lines, [
      "You copied ${copiedName(RoleId.robber)}'s Robber card.",
      'You are now ${RoleText.theOne(took.role)}.',
      "You don't do its night action.",
    ]);
    expect(steps.text.morning.lines, [RoleCopy.maySwap]);
  });

  test('a copied Drunk reads whom she copied and which card she took, face '
      'down, and that someone may still swap it', () {
    final page = _you(nightOver(RoleId.drunk)).pages.single;
    final took = resultOf(RoleId.drunk)! as DrunkResult;
    final steps = page.steps!;
    expect(steps.act, [
      const LookPiece(),
      CardPiece(RoleId.drunk, label: copiedName(RoleId.drunk)),
      const SwapPiece(),
      CardPiece(RoleId.doppelganger, label: centerName(took.center)),
    ]);
    expect(page.name, isNull, reason: 'she does not know the card');
    expect(steps.over, isNull);
    expect(
      steps.unseen,
      'You took the ${centerName(took.center).toLowerCase()} card, unseen.',
    );
    expect(steps.text.night.lines, [
      "You copied ${copiedName(RoleId.drunk)}'s Drunk card.",
    ]);
    expect(
      steps.text.morning.lines,
      RoleText.copied(
        RoleId.drunk,
        inGame: _set(nightOver(RoleId.drunk)),
      ).morning.lines,
    );
  });

  test('a copied Insomniac at dawn: still the Insomniac while her card is '
      'hers, and the card it became when it is not', () {
    RoleSteps atDawn(String night) {
      final me = afterLook(RoleId.insomniac, window: 2);
      (me['night_results'] as List).add(
        ({...allNights, ...joinedNights}[night]!()['night_results'] as List)
            .last,
      );
      return _you(me).pages.single.steps!;
    }

    final still = atDawn(copiedNights[RoleId.insomniac]!);
    expect(still.role, RoleId.insomniac);
    expect(still.over, NightCopy.youAreNow);
    expect(still.text.night.lines, [
      'You copied Ben.',
      'Your card is still the Insomniac.',
    ]);
    final other = atDawn('doppelganger-insomniac-changed');
    expect(other.role, RoleId.werewolf);
    expect(other.over, SawCopy.cardNow);
    expect(other.text.night.lines, [
      "You copied Ben's Insomniac card.",
      'You are now a Werewolf.',
      "You don't do its night action.",
    ]);
    expect(other.text.morning.lines, [RoleCopy.insomniacMorning]);
  });

  test('at the talk the line over the role says what happened, never who she '
      'is now', () {
    for (final role in copiedNights.keys) {
      final me = nightOver(role);
      final page = NightReport.fromMe(
        me,
      ).you(ChoosePrompt.fromMe(me), talk: true).pages.single;
      final steps = page.steps!;
      final said = 'You copied ${copiedName(role)}';
      switch (resultOf(role)) {
        case RobbedResult(:final name):
          expect(steps.over, "You took $name's card");
        case DrunkResult():
          expect(steps.unseen, endsWith('card, unseen.'));
        case NewCardResult(:final role) when role != RoleId.doppelganger:
          expect(steps.over, SawCopy.cardNow);
        case NewCardResult():
          expect(steps.over, isNull, reason: 'the line says whom she copied');
          expect(steps.text.night.lines, ['$said and are still an Insomniac.']);
        default:
          expect(steps.over, said, reason: role.name);
          expect(steps.text.night.lines, isNot(contains('$said.')));
      }
      expect(page.spoken, isNot(contains(NightCopy.youAreNow)));
    }
  });

  test('the cards she saw or swapped are in the picture, each named as the '
      'server names it', () {
    final face = _you(nightOver(RoleId.seer));
    final seen = resultOf(RoleId.seer)! as SeerCenterResult;
    expect(face.pages.single.steps!.act, [
      const LookPiece(),
      CenterPiece.seen(seen.cards),
    ]);
    final swapped = resultOf(RoleId.troublemaker)! as SwappedResult;
    expect(_you(nightOver(RoleId.troublemaker)).pages.single.steps!.act, [
      CardPiece(null, label: swapped.a),
      const SwapPiece(),
      CardPiece(null, label: swapped.b),
    ]);
  });

  test('a follow-up that did nothing leaves her role as it was and says '
      'so', () {
    final me = afterLook(RoleId.seer, window: 2);
    final skipped = recordedMe('me_discussion_choose_seer_nothing_chosen');
    final skip =
        (skipped['night_results'] as List).last as Map<String, dynamic>;
    (me['night_results'] as List).add({...skip, 'wave': 1});
    final steps = _you(me).pages.single.steps!;
    expect(steps.over, NightCopy.youAreNow);
    expect(steps.text.night.lines, ['You copied Ben.', SawCopy.didNothing]);
    expect(steps.act, isEmpty, reason: 'an example would read as cards seen');
  });

  test('a copied Minion reads both ways to win, with the Werewolves shown, or '
      'told that there are none, and nothing more of tonight', () {
    for (final (me, cards, tonight) in [
      (lookAnswered(RoleId.minion), 2, RoleCopy.minionUnseen),
      (minionAnswered('doppelganger-minion-one'), 1, RoleCopy.minionUnseen),
      (minionAnswered('doppelganger-minion-none'), 0, SawCopy.noWerewolves),
    ]) {
      final inGame = NightReport.fromMe(me).inGame;
      final steps = _you(me).pages.single.steps!;
      expect(steps.act.whereType<CardPiece>(), hasLength(cards));
      expect(steps.text.night.lines, [tonight]);
      expect(steps.text.wins.lines, [
        RoleCopy.minionWins.among(inGame),
        RoleCopy.minionNoWerewolfOrCopy.among(inGame),
      ]);
    }
  });

  test('a copied Werewolf who wakes alone is told so first, then what she may '
      'look at', () {
    final me = afterLook(RoleId.werewolf, window: 2);
    (me['action_prompt'] as Map)['kind'] = 'lone_werewolf';
    final page = _you(me).pages.single;
    expect(page.name, 'Werewolf');
    expect(page.steps!.act, const [LookPiece(), CenterPiece()]);
    expect(page.steps!.text.night.lines, [
      NightStoryCopy.onlyWerewolf,
      'You may look at 1 of the 3 cards in the center.',
    ]);
  });

  test('a screen reader hears all of it, the role first', () {
    final page = _you(nightOver(RoleId.werewolf)).pages.first;
    expect(page.spoken, startsWith(NightCopy.youAreNow));
    expect(page.spoken, contains(resultOf(RoleId.werewolf)!.told!.spoken));
  });

  test('her second turn, just copied: what the role does tonight is on its '
      'card, whole', () {
    for (final role in actsAtOnce) {
      final page = _you(afterLook(role)).pages.single;
      final text = RoleText.copied(role);
      expect(
        page.steps!.act,
        RoleSteps.actOf(page.steps!.text, live: true),
        reason: role.name,
      );
      expect(page.steps!.text.night.lines, text.night.lines);
    }
  });

  test('a copied Drunk and a copied Insomniac read mornings of their own, a '
      'copied Robber the Robber\'s; the dealt ones keep theirs', () {
    for (final (role, copied, dealt) in const [
      (RoleId.drunk, RoleCopy.copiedDrunkMorning, RoleCopy.drunkMorning),
      (
        RoleId.insomniac,
        RoleCopy.copiedInsomniacMorning,
        RoleCopy.insomniacMorning,
      ),
      (RoleId.robber, RoleCopy.robberMorning, RoleCopy.robberMorning),
    ]) {
      // In a set where another player may still swap her card.
      final me = afterLook(role);
      (me['roles_in_game'] as List).add({'role': 'Troublemaker', 'count': 1});
      final became = _you(me).pages.single;
      expect(became.steps!.text.morning.lines, [copied], reason: role.name);
      final card = FaceContent.roleText(role).pages.single;
      expect(card.steps!.text.morning.lines, [dealt], reason: role.name);
    }
  });

  test('the server looked for her: only then is she told here whom', () {
    final me = afterLook(RoleId.villager, window: 2);
    final look = (me['night_results'] as List).first as Map;
    (look['revealed_info'] as Map)['nothing_chosen'] = true;
    final page = _you(me).pages.single;
    expect(
      page.steps!.text.night.lines.last,
      'You copied ${copiedName(RoleId.villager)}.',
    );
  });

  test('before her look she is still the Doppelganger', () {
    final me = recordedMe('me_choose_prompt_doppelganger_look');
    final face = _you(me);
    expect(face.pages.first.name, 'Doppelganger');
    expect(face.pages.first.steps!.over, isNull);
    expect(NightReport.fromMe(me).became, isFalse);
  });

  test('passing on her look asks for a card, as the Drunk\'s does: the server '
      'copies for her either way', () {
    final passes = {
      for (final p in NightPrompt.values)
        if (p.pass == NightCopy.chooseForMe) p,
    };
    expect(passes, {
      for (final sample in ['drunk', 'doppelganger_look'])
        ChoosePrompt.fromMe(recordedMe('me_choose_prompt_$sample')).kind,
    });
  });
}
