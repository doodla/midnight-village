import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/role_examples.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/models/role.dart';

// The cards a role's drawing shows as an example are roles in tonight's set.
// Every set of roles there can be is asked (4,096), so every deck is.

const _withExamples = {
  RoleId.seer: 3,
  RoleId.robber: 1,
  RoleId.insomniac: 1,
  RoleId.doppelganger: 1,
};

const _telling = {RoleId.werewolf, RoleId.minion, RoleId.tanner};

Iterable<Set<RoleId>> get _everySet sync* {
  for (var pick = 0; pick < 1 << RoleId.values.length; pick++) {
    yield {
      for (final role in RoleId.values)
        if (pick & (1 << role.index) != 0) role,
    };
  }
}

/// The faces [act] shows, null for a card face down.
List<RoleId?> _faces(List<StepPiece> act) => [
  for (final piece in act)
    ...switch (piece) {
      CardPiece(:final role) => [role],
      CenterPiece(:final left, :final middle) => [left, middle],
      _ => const <RoleId?>[],
    },
];

void main() {
  test('with no set known the drawings are the ones first drawn', () {
    expect(examplesFor(RoleId.seer, null), [
      RoleId.robber,
      RoleId.villager,
      RoleId.mason,
    ]);
    expect(examplesFor(RoleId.robber, null), [RoleId.troublemaker]);
    expect(examplesFor(RoleId.insomniac, null), [RoleId.villager]);
    expect(examplesFor(RoleId.doppelganger, null), [RoleId.seer]);
  });

  test('in every set: a role in it, never the holder\'s own, each once; the '
      'drawing first made where its role is there; a card back only when no '
      'other role is left', () {
    for (final set in _everySet) {
      for (final MapEntry(key: holder, value: count) in _withExamples.entries) {
        final reason = '${holder.name} in ${set.map((r) => r.name)}';
        final shown = examplesFor(holder, set);
        final faces = shown.nonNulls.toList();
        final others = set.difference({holder});
        expect(shown, hasLength(count), reason: reason);
        expect(others.containsAll(faces), isTrue, reason: reason);
        expect(faces.toSet(), hasLength(faces.length), reason: reason);
        expect(
          faces.length,
          others.length < count ? others.length : count,
          reason: reason,
        );
        for (final (i, first) in examplesFor(holder, null).indexed) {
          if (set.contains(first)) expect(shown[i], first, reason: reason);
        }
        if (faces.any(_telling.contains)) {
          expect(
            faces.toSet().containsAll(others.difference(_telling)),
            isTrue,
            reason: '$reason: a village role was left',
          );
        }
      }
    }
  });

  test('the same set gives the same drawing, in whatever order it came', () {
    for (final set in _everySet) {
      for (final holder in _withExamples.keys) {
        expect(
          examplesFor(holder, set.toList().reversed.toSet()),
          examplesFor(holder, set),
        );
      }
    }
  });

  test('tiny sets: a card back for each role that is missing', () {
    const wolf = RoleId.werewolf;
    const villager = RoleId.villager;
    for (final (holder, others, shown) in const [
      (RoleId.seer, {villager}, [null, villager, null]),
      (RoleId.seer, <RoleId>{}, [null, null, null]),
      (RoleId.seer, {villager, wolf}, [wolf, villager, null]),
      (
        RoleId.seer,
        {RoleId.robber, villager, wolf},
        [RoleId.robber, villager, wolf],
      ),
      (RoleId.robber, {villager, wolf}, [villager]),
      (RoleId.robber, <RoleId>{}, [null]),
      (RoleId.insomniac, <RoleId>{}, [null]),
      (RoleId.doppelganger, {villager, wolf}, [villager]),
      (RoleId.doppelganger, <RoleId>{}, [null]),
    ]) {
      expect(
        examplesFor(holder, {holder, ...others}),
        shown,
        reason: '${holder.name} with $others',
      );
    }
  });

  test('dealt, copied and on the sheet the card draws them, and the win row '
      'shows the act\'s own example', () {
    for (final set in _everySet) {
      for (final holder in _withExamples.keys) {
        final shown = examplesFor(holder, set);
        for (final steps in [
          RoleSteps.of(holder, inGame: set),
          RoleSteps.sheet(holder, inGame: set),
          _copied(holder, set),
        ]) {
          expect(_faces(steps.act), shown);
          if (holder case RoleId.robber || RoleId.doppelganger) {
            expect(
              steps.winCard,
              CardPiece(shown.single, label: NightCopy.you),
            );
          }
        }
      }
    }
  });

  test('what the act truly shows does not change with the set', () {
    for (final role in [
      for (final role in RoleId.values)
        if (!_withExamples.containsKey(role)) role,
    ]) {
      final whole = RoleSteps.of(role);
      final alone = RoleSteps.of(role, inGame: {role});
      expect(alone.act, whole.act, reason: role.name);
      expect(alone.winCard, whole.winCard, reason: role.name);
    }
  });

  test('the sheet says the dealt card\'s words and draws its pictures, in '
      'every set', () {
    for (final set in _everySet) {
      for (final role in set) {
        final card = RoleSteps.of(role, inGame: set);
        final sheet = RoleSteps.sheet(role, inGame: set);
        expect(sheet.text.wins.lines, card.text.wins.lines);
        expect(sheet.text.morning.lines, card.text.morning.lines);
        expect(sheet.text.vote?.lines, card.text.vote?.lines);
        expect(sheet.act, card.act);
        expect(sheet.winCard, card.winCard);
      }
    }
  });
}

RoleSteps _copied(RoleId role, Set<RoleId> set) {
  final text = RoleText.copied(role, inGame: set);
  return RoleSteps(text, act: RoleSteps.actOf(text));
}
