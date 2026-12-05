// What the shell decodes ahead (`ArtAhead.of`, from the declared changes'
// `ready`): under the night the whole day, the dawn's stage, the talk and
// then the vote's sigils, so a short talk never shows a sigil pop in; each
// picture once.

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/art_ahead.dart';

import '../../../helpers/contract/contract_samples.dart';

List<String> get _talks => [
  for (final sample in ContractSamples.index)
    if (sample.path == '/onuw/games/{game_id}/me/' &&
        ContractSamples.map(sample.name)['phase'] == 'discussion')
      sample.name,
];

void main() {
  final skin = SkinId.fallback.skin;
  const wolf = WerewolfPortrait.stare;

  test('the night board decodes the dawn\'s stage, the talk, then the '
      'vote\'s sigils; the talk the same; each picture once', () {
    expect(_talks, isNotEmpty);
    for (final name in _talks) {
      final me = GameMe.fromJson(ContractSamples.map(name));
      final talk = ArtAhead.talk(me, skin, wolf);
      final sigils = ArtAhead.voteSigils(me, skin);
      expect(sigils, isNotEmpty, reason: name);
      for (final screen in [AppScreen.nightBoard, AppScreen.talk]) {
        expect(
          ArtAhead.of(screen, me, skin, wolf),
          {...SkyStage.art(skin), ...talk, ...sigils}.toList(),
          reason: '$name at $screen',
        );
      }
      expect(ArtAhead.of(AppScreen.yourCard, me, skin, wolf), isEmpty);
    }
  });
}
