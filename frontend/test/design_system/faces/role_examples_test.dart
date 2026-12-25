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

  test('in every set: a role in it, never the holder\'s own, each once, and '
      'never a Werewolf, a Minion or a Tanner; a card back only when no other '
      'role is left, a player\'s card filled before the center\'s', () {
    for (final set in _everySet) {
      for (final MapEntry(key: holder, value: count) in _withExamples.entries) {
        final reason = '${holder.name} in ${set.map((r) => r.name)}';
        final shown = examplesFor(holder, set);
        final faces = shown.nonNulls.toList();
        final may = set.difference({holder, ..._telling});
        expect(shown, hasLength(count), reason: reason);
        expect(may.containsAll(faces), isTrue, reason: reason);
        expect(faces.toSet(), hasLength(faces.length), reason: reason);
        expect(
          faces.length,
          may.length < count ? may.length : count,
          reason: reason,
        );
        expect(shown.take(faces.length), faces, reason: '$reason: backs last');
      }
    }
  });

  test('a set keeps the drawing first made where its role is there, unless a '
      'player\'s card needs it', () {
    for (final set in _everySet) {
      for (final holder in _withExamples.keys) {
        final shown = examplesFor(holder, set);
        for (final (i, first) in examplesFor(holder, null).indexed) {
          if (!set.contains(first) || shown.take(i).contains(first)) continue;
          expect(shown[i], first, reason: '${holder.name} in $set');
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
    const villager = RoleId.villager;
    for (final (holder, others, shown) in const [
      (RoleId.seer, {villager}, [villager, null, null]),
      (RoleId.seer, {villager, ..._telling}, [villager, null, null]),
      (RoleId.seer, {villager, RoleId.mason}, [villager, RoleId.mason, null]),
      (RoleId.seer, {villager, RoleId.hunter}, [RoleId.hunter, villager, null]),
      (
        RoleId.seer,
        {RoleId.robber, villager, ..._telling},
        [RoleId.robber, villager, null],
      ),
      (RoleId.seer, _telling, [null, null, null]),
      (RoleId.robber, {villager, ..._telling}, [villager]),
      (RoleId.robber, _telling, [null]),
      (RoleId.insomniac, _telling, [null]),
      (RoleId.doppelganger, {villager, ..._telling}, [villager]),
      (RoleId.doppelganger, _telling, [null]),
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
        for (final (steps, shown) in [
          (RoleSteps.of(holder, inGame: set), examplesFor(holder, set)),
          (RoleSteps.sheet(holder, inGame: set), examplesFor(holder, set)),
          (_copied(holder, set), examplesFor(holder, set, became: true)),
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

  test('a copied card never shows the Doppelganger, who holds it: it is drawn '
      'as in the same set without her', () {
    for (final set in _everySet) {
      for (final holder in _withExamples.keys) {
        if (holder == RoleId.doppelganger) continue;
        final steps = _copied(holder, set);
        final others = set.difference({RoleId.doppelganger});
        final reason = '${holder.name} in ${set.map((r) => r.name)}';
        expect(_faces(steps.act), examplesFor(holder, others), reason: reason);
        expect(steps.winCard.role, isNot(RoleId.doppelganger), reason: reason);
        final told = RoleSteps.actOf(steps.text.tonight(['Told.']));
        expect(told, steps.act, reason: reason);
      }
    }
    expect(
      _faces(
        _copied(RoleId.seer, const {
          RoleId.doppelganger,
          RoleId.seer,
          RoleId.villager,
          RoleId.werewolf,
        }).act,
      ),
      [RoleId.villager, null, null],
    );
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
