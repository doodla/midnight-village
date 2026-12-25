// What the shell decodes ahead (`ArtAhead.of`, from the declared changes'
// `ready`): under the night the whole day, the dawn's stage, the talk and
// then the vote's sigils, so a short talk never shows a sigil pop in; each
// picture once. While 02 or 03 is up: every emblem a friend may come with.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/art_ahead.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show serverTokens;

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

  test('the table decodes every emblem that can be handed out, each at the '
      'size 02 draws it: the people\'s, and every one there is with practice '
      'players', () {
    expect({for (final t in TokenId.people) t.name}, serverTokens.toSet());
    for (final (practice, tokens) in [
      (false, TokenId.people),
      (true, TokenId.values),
    ]) {
      for (final screen in [AppScreen.table, AppScreen.deck]) {
        expect(ArtAhead.of(screen, null, skin, wolf), isEmpty);
        expect(ArtAhead.of(screen, null, skin, wolf, practice: practice), [
          for (final token in tokens)
            (
              skin.art.token(token),
              Size.square(PlayerRowSize.lobby.token.size),
            ),
        ]);
      }
    }
  });
}
