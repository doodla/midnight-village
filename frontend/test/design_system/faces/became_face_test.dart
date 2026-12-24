import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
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

/// The copies whose own turn moves her card.
const _moves = {RoleId.robber, RoleId.drunk};

void main() {
  test('the recordings hold a copy of every role but her own', () {
    expect(copiedNights.keys.toSet(), {
      for (final role in RoleId.values)
        if (role != RoleId.doppelganger) role,
    });
  });

  test('every role says how it wins, last of its rows', () {
    for (final role in RoleId.values) {
      expect(RoleText.of(role).wins.label, RoleCopy.winsLabel);
    }
  });

  for (final role in copiedNights.keys) {
    test('${role.displayName} copied: in both windows one page says the role '
        'she is by its own card and text', () {
      for (final window in [1, 2]) {
        final page = _you(afterLook(role, window: window)).pages.single;
        expect(page.name, role.displayName, reason: 'window $window');
        expect(page.portrait, RoleFacePortrait(role));
        expect(page.tag, NightCopy.youAreNow);
        expect(page.rules?.role, role);
        expect(page.team, RoleText.of(role).team);
        expect(page.told, isNull, reason: 'the role leads, never the team');
        expect(page.notes, isEmpty, reason: 'she picked them a second ago');
        expect(page.lines, isNot(contains(RoleCopy.sleep)));
        expect(page.lines, isNot(contains(RoleCopy.shared)));
      }
    });

    // The Insomniac's look has its own test below.
    if (role == RoleId.insomniac) continue;
    test(
      '${role.displayName} copied, the night over: ${_moves.contains(role) ? 'the card she took leads, whose card '
                'she copied under it, and nothing says "now"' : 'the role she '
                'is still leads, with how it wins'}',
      () {
        final face = _you(nightOver(role));
        final shown = resultOf(role);
        final page = face.pages.first;
        final name = copiedName(role);
        if (_moves.contains(role)) {
          expect(face.pages, hasLength(1));
          expect(page.name, isNull, reason: 'she may not be this role now');
          expect(page.tag, isNull);
          expect(page.portrait, shown!.portrait);
          expect(page.lines, [
            ...shown.lines,
            "You copied $name's ${role.displayName} card.",
          ]);
          return;
        }
        expect(page.name, role.displayName);
        expect(page.tag, NightCopy.youAreNow);
        expect(page.lines, contains(RoleCopy.winsLabel));
        expect(page.mates?.names, shown?.told?.names);
        final told =
            shown != null ||
            const {RoleId.werewolf, RoleId.minion, RoleId.mason}.contains(role);
        expect(
          page.now,
          told ? isNull : NightCopy.noChoice,
          reason: 'her turn is over; whoever was told nothing has no one',
        );
        final all = [
          for (final p in face.pages) ...[...p.lines, ...p.notes],
        ];
        if (shown != null && shown.told == null) {
          expect(all, containsAll(shown.lines));
        }
      },
    );
  }

  test(
    'a copied Insomniac still reading at dawn: her card stays as it is while '
    'it is still hers, and says what it became when it is not',
    () {
      FaceContent atDawn(String night) {
        final me = afterLook(RoleId.insomniac, window: 2);
        (me['night_results'] as List).add(
          ({...allNights, ...joinedNights}[night]!()['night_results'] as List)
              .last,
        );
        return _you(me);
      }

      final still = atDawn(copiedNights[RoleId.insomniac]!).pages.single;
      final reading = _you(afterLook(RoleId.insomniac, window: 2)).pages.single;
      expect(still.tag, NightCopy.youAreNow);
      expect(still.spoken, reading.spoken);
      final other = atDawn('doppelganger-insomniac-changed').pages.single;
      expect(other.tag, isNull);
      expect(other.lines, [
        'Your card now: Werewolf.',
        "You copied Ben's Insomniac card.",
      ]);
    },
  );

  test('a card she saw keeps its picture, on the row under her role', () {
    final face = _you(nightOver(RoleId.seer));
    expect(face.pages, hasLength(2));
    expect(face.pages.last.portrait, resultOf(RoleId.seer)!.portrait);
  });

  test('a follow-up that did nothing leaves her role as it was and says '
      'so', () {
    final me = afterLook(RoleId.seer, window: 2);
    final skipped = recordedMe('me_discussion_choose_seer_nothing_chosen');
    final skip =
        (skipped['night_results'] as List).last as Map<String, dynamic>;
    (me['night_results'] as List).add({...skip, 'wave': 1});
    final page = _you(me).pages.single;
    expect(page.tag, NightCopy.youAreNow);
    expect(page.notes, [SawCopy.didNothing]);
  });

  test('a copied Minion reads the one way to win that is hers: with the '
      'Werewolves shown, or alone when there are none', () {
    final some = _you(lookAnswered(RoleId.minion)).pages.single;
    expect(some.lines, [RoleCopy.winsLabel, RoleCopy.minionWins]);
    final one = _you(minionAnswered('doppelganger-minion-one')).pages.single;
    expect(one.mates?.names, hasLength(1));
    expect(one.lines, [RoleCopy.winsLabel, RoleCopy.minionWins]);
    final none = _you(minionAnswered('doppelganger-minion-none')).pages.single;
    expect(none.mates?.alone, NightCopy.noOne);
    expect(none.lines, [RoleCopy.winsLabel, RoleCopy.minionNoWerewolf]);
  });

  test('a copied Werewolf who wakes alone is told so, with her look', () {
    final me = afterLook(RoleId.werewolf, window: 2);
    (me['action_prompt'] as Map)['kind'] = 'lone_werewolf';
    final page = _you(me).pages.single;
    expect(page.mates?.alone, NightCopy.onlyYou);
    expect(page.name, 'Werewolf');
    expect(page.lines, [RoleCopy.winsLabel, RoleCopy.werewolfWins]);
    expect(page.now, NightCopy.loneWerewolf);
    expect(page.notes, isEmpty);
  });

  test('a screen reader hears all of it, the role first', () {
    final page = _you(nightOver(RoleId.werewolf)).pages.first;
    expect(page.spoken, startsWith(NightCopy.youAreNow));
    expect(page.spoken, contains(page.mates!.spoken));
  });

  test('her second turn leads: what to do now, then how she wins', () {
    for (final role in actsAtOnce) {
      final me = afterLook(role);
      final page = _you(me).pages.single;
      final asked = ChoosePrompt.fromMe(me).kind.instruction;
      expect(page.now, asked, reason: role.name);
      expect(page.lines.first, RoleCopy.winsLabel, reason: 'said once');
      expect(page.spoken, contains('${role.displayName}. $asked'));
    }
  });

  test('the server looked for her: only then is she told here whom', () {
    final me = afterLook(RoleId.villager, window: 2);
    final look = (me['night_results'] as List).first as Map;
    (look['revealed_info'] as Map)['nothing_chosen'] = true;
    final page = _you(me).pages.single;
    expect(page.notes, ['You copied ${copiedName(RoleId.villager)}.']);
  });

  test('before her look she is still the Doppelganger', () {
    final me = recordedMe('me_choose_prompt_doppelganger_look');
    final face = _you(me);
    expect(face.pages.first.name, 'Doppelganger');
    expect(face.pages.first.tag, isNull);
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
