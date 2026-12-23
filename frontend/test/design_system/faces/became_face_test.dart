import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/became_samples.dart';
import '../../helpers/sheet/sheet_data.dart';

// "You" once the Doppelganger's look is back: the role she is now, until the
// night ends. Every copied role and every result here is one the server
// recorded (became_samples.dart).

FaceContent _you(Map<String, dynamic> me) =>
    NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));

/// The page that says which role she is: the one with a role's name.
FacePage _rolePage(FaceContent face) =>
    face.pages.singleWhere((p) => p.name != null);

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
    test('${role.displayName} copied: in both windows she reads the role she '
        'is, by its own card, and whom she copied last', () {
      for (final window in [1, 2]) {
        final me = afterLook(role, window: window);
        final face = _you(me);
        final page = _rolePage(face);
        expect(page.name, role.displayName, reason: 'window $window');
        expect(page.portrait, RoleFacePortrait(role));
        expect(page.tag, NightCopy.youAreNow);
        expect(page.rules?.role, role);
        expect(page.team, RoleText.of(role).team);
        expect(face.pages.first, same(page), reason: 'the new fact leads');
        expect(face.pages.last.lines, ['You copied ${copiedName(role)}.']);
        expect(
          face.pages.last.portrait,
          const RoleFacePortrait(RoleId.doppelganger),
        );
        expect(face.pages, hasLength(2));
      }
    });

    // The Insomniac's result is the talk's: no board ever holds it.
    if (role == RoleId.insomniac) continue;
    test('${role.displayName} copied, the night over: what her turn showed '
        'leads, and nothing says "now" of a card that may have moved', () {
      final face = _you(nightOver(role));
      final shown = resultOf(role);
      expect(face.pages.last.lines, ['You copied ${copiedName(role)}.']);
      if (shown == null) {
        expect(_rolePage(face).tag, NightCopy.youAreNow);
        return;
      }
      expect(_rolePage(face).name, role.displayName);
      expect(
        _rolePage(face).tag,
        shown.told == null ? isNull : NightCopy.youAreNow,
      );
      if (shown.told case final team?) {
        expect(face.pages.first.told?.names, team.names);
        expect(face.pages, hasLength(2));
      } else {
        expect(face.pages.first.lines, shown.lines);
        expect(face.pages, hasLength(3));
      }
    });
  }

  test('a follow-up that did nothing leaves her role leading, its card as it '
      'was', () {
    final me = afterLook(RoleId.seer, window: 2);
    final skipped = recordedMe('me_discussion_choose_seer_nothing_chosen');
    final skip =
        (skipped['night_results'] as List).last as Map<String, dynamic>;
    (me['night_results'] as List).add({...skip, 'wave': 1});
    final face = _you(me);
    expect(face.pages.first.tag, NightCopy.youAreNow);
    expect(face.pages[1].lines, [SawCopy.didNothing]);
    expect(face.pages.last.lines, ['You copied Ben.']);
  });

  test('a copied Minion reads the one way to win that is hers: with the '
      'Werewolves shown, or alone when there are none', () {
    final some = lookAnswered(RoleId.minion);
    expect(_you(some).pages.first.lines.last, RoleCopy.minionWins);
    final none = lookAnswered(RoleId.minion);
    final team = (none['night_results'] as List).last as Map;
    (team['revealed_info'] as Map)['teammate_names'] = <String>[];
    final page = _you(none).pages.first;
    expect(page.told?.alone, NightCopy.noOne);
    expect(page.lines.last, RoleCopy.minionNoWerewolf);
  });

  test('a copied Werewolf who wakes alone is told so, with her look', () {
    final me = afterLook(RoleId.werewolf, window: 2);
    (me['action_prompt'] as Map)['kind'] = 'lone_werewolf';
    final page = _you(me).pages.first;
    expect(page.told?.alone, NightCopy.onlyYou);
    expect(page.name, 'Werewolf');
    expect(page.lines, [NightCopy.loneWerewolf]);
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
