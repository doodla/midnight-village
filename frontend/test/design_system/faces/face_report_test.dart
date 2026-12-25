import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/story_samples.dart';

// "You" on the night board once the turn is over, on each recorded night: who
// you are now, whose card it was, every card seen, and nothing left to do. A
// Doppelganger's are in became_face_test.dart.

RoleSteps _card(String night) {
  final me = turnOver(allNights[night]!());
  return NightReport.fromMe(
    me,
  ).you(ChoosePrompt.fromMe(me)).pages.single.steps!;
}

void main() {
  test('the Robber who took a card is that card, whose it was, his own beside '
      'it with its new owner', () {
    final card = _card('robber');
    expect(card.role, RoleId.seer);
    expect(card.over, "You took Ana's card");
    expect(card.act, const [
      SwapPiece(),
      CardPiece(RoleId.robber, label: 'Ana'),
    ]);
    expect(card.text.night.lines, [
      'You are now the Seer.',
      "You don't do its night action.",
    ]);
    expect(card.text.wins.lines, [RoleCopy.villageWins]);
    expect(card.text.morning.lines, [RoleCopy.maySwap]);
  });

  test('a Robber\'s own card lies face down with its new owner where a '
      'Doppelganger may have swapped it first, or the deck is not known', () {
    final result = NightReport.fromMe(allNights['robber']!()).saw!;
    RoleId? given(Set<RoleId>? inGame) => FaceReport.steps(
      RoleId.robber,
      result,
      inGame: inGame,
    ).act.whereType<CardPiece>().single.role;
    expect(given({RoleId.robber, RoleId.troublemaker}), RoleId.robber);
    expect(given({RoleId.robber, RoleId.doppelganger}), isNull);
    expect(given(null), isNull);
  });

  test('the Robber who took nothing is still the Robber, on the Village\'s '
      'side', () {
    final card = _card('robber-kept');
    expect(card.role, RoleId.robber);
    expect(card.over, isNull);
    expect(card.act, isEmpty);
    expect(card.text.wins.lines, [RoleCopy.villageWins]);
    expect(card.winCard.role, RoleId.werewolf);
  });

  test('the Seer\'s card has each card she saw, by whose or where it is', () {
    expect(_card('seer').act, const [
      LookPiece(),
      CardPiece(RoleId.werewolf, label: 'Cleo'),
    ]);
    expect(_card('seer-centre').act, const [
      LookPiece(),
      CenterPiece(RoleId.mason, null, RoleId.werewolf),
    ]);
  });

  test('the Drunk does not know his card: no role over it, and the one he '
      'gave the center lies face down', () {
    final card = _card('drunk');
    expect(card.unseen, 'You took the middle card, unseen.');
    expect(card.over, isNull);
    expect(card.spoken, isNot(contains(RoleId.drunk.displayName)));
    expect(card.act, const [SwapPiece(), CardPiece(null, label: 'Middle')]);
  });

  test('the Insomniac who stayed is shown once; who changed is the card she '
      'has', () {
    final same = _card('insomniac-same');
    expect(same.role, RoleId.insomniac);
    expect(same.over, SawCopy.cardNow);
    expect(same.act, isEmpty);
    final changed = _card('insomniac-changed');
    expect(changed.role, RoleId.werewolf);
    expect(changed.over, SawCopy.cardNow);
    expect(changed.text.night.lines, [
      'You are now a Werewolf.',
      "You don't do its night action.",
    ]);
    expect(changed.text.morning.lines, [RoleCopy.insomniacMorning]);
  });

  test('a lone Werewolf who looked at nothing is told he is alone and did '
      'nothing', () {
    final card = _card('werewolf-lone');
    expect(card.act, isEmpty);
    expect(card.text.night.lines, [
      NightStoryCopy.onlyWerewolf,
      SawCopy.didNothing,
    ]);
  });

  test('no card gives the night\'s order once the turn is over', () {
    for (final MapEntry(key: night, value: me) in allNights.entries) {
      final report = NightReport.fromMe(me());
      final saw = report.saw;
      if (saw == null || saw is SleptResult || saw.told != null) continue;
      final orders = RoleText.of(report.dealt).night.lines;
      for (final line in _card(night).text.night.lines) {
        expect(orders, isNot(contains(line)), reason: night);
      }
    }
  });
}
