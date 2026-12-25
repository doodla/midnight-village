import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/night_turn.dart';
import 'pick_line.dart' show withPicks;
import 'sheet/sheet_data.dart';

// The night's turn with no screen, fed from recorded `/me/` bodies.

/// What [me] tells this phone's turn, its choose as far as [choose].
NightNews newsOf(
  Map<String, dynamic> me, {
  ChooseState choose = ChooseState.none,
  Words? onward,
  int extraSeconds = 10,
  bool held = false,
  bool over = false,
}) => NightNews.of(
  NightReport.fromMe(me),
  ChoosePrompt.fromMe(me),
  NightSeat.seatsOf(me),
  choose: choose,
  onward: onward,
  extraSeconds: extraSeconds,
  held: held,
  over: over,
);

/// [me] with [picks] in its prompt, as the server gives a player's own back.
Map<String, dynamic> withTapped(
  Map<String, dynamic> me,
  List<NightPick> picks,
) => withPicks(me, [for (final pick in picks) pick.toJson()]);

NightTurn turnOf(Map<String, dynamic> me) => NightTurn(newsOf(me));

/// [me] once its choose is stored: the prompt used, [results] its results.
Map<String, dynamic> storedAs(Map<String, dynamic> me, List<dynamic> results) =>
    {
      ...me,
      'action_prompt': {
        ...me['action_prompt'] as Map<String, dynamic>,
        'chosen': 1,
        'chooses_left': 0,
      },
      'night_results': results,
    };

/// A role's prompt, the picks that fill it, and its results as recorded.
typedef NightRole = ({
  String name,
  Map<String, dynamic> Function() me,
  List<NightPick> Function(Map<String, dynamic> me) picks,
  String answer,
});

/// The seat called [name] in [me].
PlayerPick seatCalled(Map<String, dynamic> me, String name) =>
    PlayerPick(NightSeat.seatsOf(me).firstWhere((s) => s.name == name).id);

final nightRoles = <NightRole>[
  (
    name: 'seer',
    me: () => recordedMe('me_choose_prompt_seer'),
    picks: (me) => [seatCalled(me, 'Cleo')],
    answer: 'choose_submitted_seer',
  ),
  (
    name: 'robber',
    me: () => recordedMe('me_choose_prompt_robber'),
    picks: (me) => [seatCalled(me, 'Ana')],
    answer: 'choose_submitted_robber',
  ),
  (
    name: 'troublemaker',
    me: () => recordedMe('me_choose_prompt_troublemaker'),
    picks: (me) => [seatCalled(me, 'Ana'), seatCalled(me, 'Ben')],
    answer: 'choose_submitted_troublemaker',
  ),
];
