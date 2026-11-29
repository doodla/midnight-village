// The talk's deck arrives whole (#265): in the filmed bot games the dawn
// showed blank paper tiles and the portraits filled in pile by pile, and the
// sigils were plain discs for a frame. The art the app decodes ahead (at
// start, `SkinLoader`, and the game's Werewolf when the game is named,
// `precacheWerewolf`) is decoded here as the app does it; then the first
// frame of the talk must have every pile's portrait and every tag's sigil,
// on three phones at a phone's pixel ratio, at three text sizes.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/design_system/skin_loader.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/pump_skinned.dart';

const _phones = [Size(360, 640), Size(390, 844), Size(412, 915)];
const _texts = [1.0, 1.3, 1.6];

/// A Pixel's ratio (the owner's phone) and a 3x phone's.
const _ratios = [2.625, 3.0];

List<String> get _talks => [
  for (final sample in ContractSamples.index)
    if (sample.path == '/onuw/games/{game_id}/me/' &&
        ContractSamples.map(sample.name)['phase'] == 'discussion')
      sample.name,
];

/// The pictures under [of] that have not got their image on this frame.
List<String> _blank(WidgetTester tester, Finder of) => [
  for (final e
      in find.descendant(of: of, matching: find.byType(Image)).evaluate())
    if (find
        .descendant(
          of: find.byWidget(e.widget),
          matching: find.byType(RawImage),
        )
        .evaluate()
        .every((r) => (r.widget as RawImage).image == null))
      '${(e.widget as Image).image}',
];

void main() {
  final skin = SkinId.fallback.skin;
  final names = _talks;

  test('the recorded talks hold several decks', () {
    expect(names.length, greaterThan(3));
  });

  for (final ratio in _ratios) {
    for (final wolf in WerewolfPortrait.values) {
      testWidgets('at ${ratio}x with the ${wolf.name} Werewolf, the dawn '
          'draws every portrait and sigil on its first frame', (tester) async {
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        // Nothing an earlier test drew counts.
        imageCache
          ..clear()
          ..clearLiveImages();
        await tester.runAsync(() async {
          await SkinLoader(
            bundle: rootBundle,
            devicePixelRatio: () => ratio,
          ).prepare(skin);
          await precacheArt(
            werewolfArt(skin, wolf),
            devicePixelRatio: ratio,
            bundle: rootBundle,
          );
        });
        for (final name in names) {
          final me = GameMe.fromJson(ContractSamples.map(name));
          for (final phone in _phones) {
            for (final text in _texts) {
              tester.view.physicalSize = phone * ratio;
              tester.platformDispatcher.textScaleFactorTestValue = text;
              final where =
                  '$name, ${phone.width.round()}x'
                  '${phone.height.round()} at ${ratio}x, text $text';
              await pumpSkinned(tester, const SizedBox());
              await pumpSkinned(
                tester,
                ProviderScope(
                  overrides: learnedOverrides({...Cue.values}),
                  child: WerewolfPortraitScope(
                    portrait: wolf,
                    child: TalkView(
                      me: me,
                      clock: Countdown.held(192),
                      onReady: () {},
                    ),
                  ),
                ),
              );
              expect(
                find.byType(DeckPile),
                findsNWidgets(me.deck.length),
                reason: '$where: the deck is not on the first frame',
              );
              expect(
                _blank(tester, find.byType(DeckPile)),
                isEmpty,
                reason: '$where: a pile is drawn before its portrait',
              );
              expect(
                _blank(tester, find.byType(NameTag)),
                isEmpty,
                reason: '$where: a tag is drawn before its sigil',
              );
            }
          }
        }
      });
    }
  }
}
