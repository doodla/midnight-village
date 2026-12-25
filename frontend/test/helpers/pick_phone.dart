import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';

import 'contract/contract_samples.dart';
import 'live_game_setup.dart';
import 'mock_http_client.dart';
import 'pick_line.dart';

const troublemaker = 'me_choose_prompt_troublemaker';
const robber = 'me_choose_prompt_robber';
const ana = PlayerPick(27);
const ben = PlayerPick(28);
const cleo = PlayerPick(29);

List<Object?> json(List<NightPick> picks) => [
  for (final pick in picks) pick.toJson(),
];

/// A phone at its night turn ([me]), its taps on a [PickLine]. [held]: the
/// cards its `/me/` lists as tapped before.
Future<(LiveGameSetup, PickLine)> phone({
  String me = troublemaker,
  List<NightPick>? held,
  bool old = false,
  bool straight = true,
  HealTiming timing = testHealTiming,
}) async {
  final setup = LiveGameSetup.create(recordedMe(me), timing: timing);
  addTearDown(setup.dispose);
  final line = PickLine(setup, old: old, straight: straight);
  if (held != null) answer(setup, me, held);
  if (old) {
    final before = recordedMe(me);
    (before['action_prompt'] as Map).remove('picks');
    setup.http.answer(
      'GET',
      '/onuw/games/${setup.gameId}/me/',
      before,
      offContract: true, // a server from before the tapped card counted
    );
  }
  await setup.load();
  await setup.settle();
  return (setup, line);
}

void pick(LiveGameSetup s, List<NightPick> picks) =>
    s.notifier.pick(s.game.server.prompt!.stage, picks);

Future<TapOutcome> choose(LiveGameSetup s, List<NightPick> picks) =>
    s.notifier.choose(s.game.server.prompt!.stage, picks);

/// The next `/me/` is [me] with the server's [picks]; off contract, as only a
/// Seer's tapped card is recorded.
void answer(LiveGameSetup setup, String me, List<NightPick> picks) =>
    setup.http.answer(
      'GET',
      '/onuw/games/${setup.gameId}/me/',
      withPicks(ContractSamples.map('http/game/$me'), json(picks)),
      offContract: true,
    );
