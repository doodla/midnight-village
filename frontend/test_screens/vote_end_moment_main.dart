// ignore_for_file: all
// WIP. The vote's end alone in a real browser, for `tool/vote_end_cast.cjs`:
// `tool/web_build_cached.sh --release -t test_screens/vote_end_moment_main.dart
// --no-web-resources-cdn`; `?late=1500`: the result comes that much later. Its
// card backs are not decoded ahead as the app's are, so they may show blank here.
import 'dart:convert';
import 'dart:js_interop';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/design_system/skin_loader.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';

@JS('mvGo')
external set _go(JSFunction f);
@JS('mvReady')
external set _ready(bool v);
const _r =
    r'''{"winning_teams": ["village"], "reason": "A Werewolf was eliminated.", "eliminated_players": [{"player_id": 9, "display_name": "Cleo", "role": "Werewolf", "elimination_reason": "vote"}], "players": [{"player_id": 7, "display_name": "Ana", "token": "hare", "seat": 0, "original_role": "Doppelganger", "final_role": "Doppelganger", "team": "village", "is_eliminated": false, "elimination_reason": null, "outcome": "win", "vote_target_id": 9, "voted_no_one": false, "again": false, "left": false}, {"player_id": 8, "display_name": "Ben", "token": "scythe", "seat": 1, "original_role": "Seer", "final_role": "Seer", "team": "village", "is_eliminated": false, "elimination_reason": null, "outcome": "win", "vote_target_id": 9, "voted_no_one": false, "again": false, "left": false}, {"player_id": 9, "display_name": "Cleo", "token": "lantern", "seat": 2, "original_role": "Werewolf", "final_role": "Werewolf", "team": "werewolf", "is_eliminated": true, "elimination_reason": "vote", "outcome": "lose", "vote_target_id": null, "voted_no_one": false, "again": false, "left": false}, {"player_id": 10, "display_name": "Dev", "token": "bell", "seat": 3, "original_role": "Minion", "final_role": "Minion", "team": "werewolf", "is_eliminated": false, "elimination_reason": null, "outcome": "lose", "vote_target_id": null, "voted_no_one": false, "again": false, "left": false}, {"player_id": 11, "display_name": "Esme", "token": "antler", "seat": 4, "original_role": "Mason", "final_role": "Mason", "team": "village", "is_eliminated": false, "elimination_reason": null, "outcome": "win", "vote_target_id": null, "voted_no_one": false, "again": false, "left": false}, {"player_id": 12, "display_name": "Fin", "token": "key", "seat": 5, "original_role": "Mason", "final_role": "Mason", "team": "village", "is_eliminated": false, "elimination_reason": null, "outcome": "win", "vote_target_id": null, "voted_no_one": false, "again": false, "left": false}, {"player_id": 13, "display_name": "Gus", "token": "crow", "seat": 6, "original_role": "Drunk", "final_role": "Werewolf", "team": "werewolf", "is_eliminated": false, "elimination_reason": null, "outcome": "lose", "vote_target_id": null, "voted_no_one": false, "again": false, "left": false}, {"player_id": 14, "display_name": "Hana", "token": "spindle", "seat": 7, "original_role": "Insomniac", "final_role": "Insomniac", "team": "village", "is_eliminated": false, "elimination_reason": null, "outcome": "win", "vote_target_id": null, "voted_no_one": false, "again": false, "left": false}], "center_cards": ["Drunk", "Villager", "Tanner"], "night_actions_log": [{"wave": 1, "result": {"copied_role": "Seer"}, "targets": {"player_id": 8}, "player_id": 7, "action_type": "peek_player", "role_acting_as": "Doppelganger", "timestamp_order": 0}, {"wave": 1, "result": {"peeked_center": [{"role": "Werewolf", "index": 0}, {"role": "Tanner", "index": 2}]}, "targets": {"center_indices": [0, 2]}, "player_id": 7, "action_type": "peek_center", "role_acting_as": "Seer", "timestamp_order": 0}, {"wave": 2, "result": {"werewolves": [], "center_card": {"role": "Villager", "index": 1}}, "targets": {"center_index": 1}, "player_id": 9, "action_type": "see_team", "role_acting_as": "Werewolf", "timestamp_order": 0}, {"wave": 2, "result": {"werewolves": [9]}, "targets": {}, "player_id": 10, "action_type": "see_team", "role_acting_as": "Minion", "timestamp_order": 1}, {"wave": 2, "result": {"masons": [12]}, "targets": {}, "player_id": 11, "action_type": "see_team", "role_acting_as": "Mason", "timestamp_order": 2}, {"wave": 2, "result": {"masons": [11]}, "targets": {}, "player_id": 12, "action_type": "see_team", "role_acting_as": "Mason", "timestamp_order": 3}, {"wave": 3, "result": {}, "targets": {}, "player_id": 8, "action_type": "skip", "role_acting_as": "Seer", "timestamp_order": 0}, {"wave": 3, "result": {}, "targets": {"center_index": 0}, "player_id": 13, "action_type": "swap_with_center", "role_acting_as": "Drunk", "timestamp_order": 1}, {"wave": 4, "result": {"current_role": "Insomniac"}, "targets": {}, "player_id": 14, "action_type": "none", "role_acting_as": "Insomniac", "timestamp_order": 0}], "night_timeline": {"seats": [7, 8, 9, 10, 11, 12, 13, 14], "cards": [{"card_id": "k0", "role": "Doppelganger", "werewolf": false}, {"card_id": "k1", "role": "Seer", "werewolf": false}, {"card_id": "k2", "role": "Werewolf", "werewolf": true}, {"card_id": "k3", "role": "Minion", "werewolf": false}, {"card_id": "k4", "role": "Mason", "werewolf": false}, {"card_id": "k5", "role": "Mason", "werewolf": false}, {"card_id": "k6", "role": "Drunk", "werewolf": false}, {"card_id": "k7", "role": "Insomniac", "werewolf": false}, {"card_id": "k8", "role": "Werewolf", "werewolf": true}, {"card_id": "k9", "role": "Villager", "werewolf": false}, {"card_id": "k10", "role": "Tanner", "werewolf": false}], "dealt": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}, "steps": [{"step": 1, "window": 1, "order_group": 1, "role": "Doppelganger", "actors": [7], "doppelganger_actors": [7], "action": "copy", "made_by_server": false, "looked_at": [{"player_id": 8, "card_id": "k1"}], "team": [], "copied_role": "Seer", "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}}, {"step": 2, "window": 1, "order_group": 1, "role": "Seer", "actors": [7], "doppelganger_actors": [7], "action": "peek_center", "made_by_server": false, "looked_at": [{"center_index": 0, "card_id": "k8"}, {"center_index": 2, "card_id": "k10"}], "team": [], "copied_role": null, "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}}, {"step": 3, "window": 2, "order_group": 2, "role": "Werewolf", "actors": [9], "doppelganger_actors": [], "action": "peek_center", "made_by_server": false, "looked_at": [{"center_index": 1, "card_id": "k9"}], "team": [], "copied_role": null, "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}}, {"step": 4, "window": 2, "order_group": 2, "role": "Minion", "actors": [10], "doppelganger_actors": [], "action": "see_team", "made_by_server": false, "looked_at": [], "team": [9], "copied_role": null, "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}}, {"step": 5, "window": 2, "order_group": 2, "role": "Mason", "actors": [11, 12], "doppelganger_actors": [], "action": "see_team", "made_by_server": false, "looked_at": [], "team": [11, 12], "copied_role": null, "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}}, {"step": 6, "window": 2, "order_group": 3, "role": "Seer", "actors": [8], "doppelganger_actors": [], "action": "skip", "made_by_server": false, "looked_at": [], "team": [], "copied_role": null, "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k6", "14": "k7"}, "center": ["k8", "k9", "k10"]}}, {"step": 7, "window": 2, "order_group": 3, "role": "Drunk", "actors": [13], "doppelganger_actors": [], "action": "swap_with_center", "made_by_server": false, "looked_at": [], "team": [], "copied_role": null, "moves": [{"card_id": "k6", "from": {"player_id": 13}, "to": {"center_index": 0}}, {"card_id": "k8", "from": {"center_index": 0}, "to": {"player_id": 13}}], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k8", "14": "k7"}, "center": ["k6", "k9", "k10"]}}, {"step": 8, "window": 2, "order_group": 4, "role": "Insomniac", "actors": [14], "doppelganger_actors": [], "action": "look_own", "made_by_server": false, "looked_at": [{"player_id": 14, "card_id": "k7"}], "team": [], "copied_role": null, "moves": [], "positions_after": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k8", "14": "k7"}, "center": ["k6", "k9", "k10"]}}], "final": {"players": {"7": "k0", "8": "k1", "9": "k2", "10": "k3", "11": "k4", "12": "k5", "13": "k8", "14": "k7"}, "center": ["k6", "k9", "k10"]}, "center_moved": [true, false, false]}}''';
const _v =
    r'''{"game_id": "00000000-0000-4000-a000-000000000004", "lobby_code": "R5ZD3H", "phase": "voting", "current_wave": 0, "deadline": "2024-03-07T21:17:38Z", "night_extra_seconds": 10, "your_role": {"original_role": "Seer"}, "is_host": true, "host_id": 27, "players": [{"player_id": 27, "display_name": "Ana", "token": "moth", "seat": 0}, {"player_id": 28, "display_name": "Ben", "token": "hare", "seat": 1}, {"player_id": 29, "display_name": "Cleo", "token": "spindle", "seat": 2}, {"player_id": 30, "display_name": "Dev", "token": "scythe", "seat": 3}, {"player_id": 31, "display_name": "Esme", "token": "bell", "seat": 4}], "action_prompt": null, "roles_in_game": [{"role": "Seer", "count": 1}, {"role": "Robber", "count": 1}, {"role": "Villager", "count": 3}, {"role": "Werewolf", "count": 2}, {"role": "Troublemaker", "count": 1}], "night_results": [{"wave": 2, "action_type": "peek_player", "revealed_info": {"target_name": "Cleo", "role": "Werewolf"}}], "night_results_seen": 0, "player_id": 27, "my_vote": {"target_player_id": 29, "locked": true}, "ready": null, "progress": {"stage": "vote", "done": 1, "needed": 5, "pending": [28, 29, 30, 31], "gone": []}, "stage": "vote.000000000004", "stage_started_at": "2024-03-07T21:15:38Z", "vote_targets": [28, 29, 30, 31]}''';
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SkinLoader().prepare(SkinId.fallback.skin);
  runApp(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: skinTheme(SkinId.fallback.skin),
        builder: (context, app) =>
            GroundScope(ground: GroundKind.night, child: app!),
        home: const _Demo(),
      ),
    ),
  );
}

class _Demo extends StatefulWidget {
  const _Demo();
  @override
  State<_Demo> createState() => _S();
}

class _S extends State<_Demo> {
  var _stage = 0;
  final _home = SkyHome();
  final _me = GameMe.fromJson(jsonDecode(_v) as Map<String, dynamic>);
  final _late = int.tryParse(Uri.base.queryParameters['late'] ?? '') ?? 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      SceneSwitcher.precacheHeader(context);
      await precacheArt(
        SkyStage.art(context.skin),
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        bundle: DefaultAssetBundle.of(context),
      );
      _ready = true;
    });
    _go = (() {
      if (_late == 0) return setState(() => _stage = 2);
      setState(() => _stage = 1);
      Future.delayed(
        Duration(milliseconds: _late),
        () => setState(() => _stage = 2),
      );
    }).toJS;
  }

  @override
  Widget build(BuildContext context) => SkyHomeScope(
    home: _home,
    child: SceneSwitcher<int>(
      stage: _stage,
      held: _stage == 1,
      landed: (played, to) => TableChanges.boardLands,
      changeBetween: (a, b) =>
          a == 0 ? TableChanges.voteEnds : TableChanges.boardLands,
      child: switch (_stage) {
        0 => VoteView(
          me: _me,
          pick: _me.myVote?.choice,
          clock: null,
          onPick: (_) {},
          onLock: (_) {},
        ),
        1 => const EndWaiting(failing: false),
        _ => EndBoardView(
          outcome: GameOutcome.fromJson(jsonDecode(_r) as Map<String, dynamic>),
          viewerId: 8,
          isHost: false,
          hostName: 'Ana',
          reveal: true,
          onPlayAgain: () {},
          onLeave: () {},
          onMark: () {},
        ),
      },
    ),
  );
}
