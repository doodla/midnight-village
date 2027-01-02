import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';

import '../contract/contract_samples.dart';

// The games the component sheet's pages show, as the server recorded them
// (contract_samples/http/game/). Every night input (the
// table, a phone's prompt, its faces, what it tapped) is read from those
// payloads, never written here (night_fixture_sources_test.dart checks).
//
// Game 7, five at the table: Ana the Seer (the host) looks at Cleo's card;
// Ben the Robber takes Ana's; Cleo, the lone Werewolf, looks at Left; Dev
// is the Troublemaker; Esme a Villager. Game 8, nine at the table, has the
// Doppelganger, the Drunk and the night's other roles.

/// A recorded `/me/` (`contract_samples/http/game/<name>.json`).
Map<String, dynamic> recordedMe(String name) =>
    ContractSamples.map('http/game/$name');

/// The phone a recorded prompt was sent to: the one seat its prompt does not
/// offer (every prompt offers every other player).
int selfIn(Map<String, dynamic> me) {
  final prompt = me['action_prompt'] as Map<String, dynamic>;
  final offered = ((prompt['valid_targets'] as Map)['player_ids'] as List)
      .cast<int>();
  return NightSeat.seatsOf(
    me,
  ).map((s) => s.id).firstWhere((id) => !offered.contains(id));
}

/// Game 7's table, in seat order.
final fiveSeats = NightSeat.seatsOf(recordedMe('me_choose_prompt_seer'));
final ana = fiveSeats[0];
final ben = fiveSeats[1];
final cleo = fiveSeats[2];
final dev = fiveSeats[3];
final esme = fiveSeats[4];

/// Game 8's table: the largest recorded.
final nineSeats = NightSeat.seatsOf(recordedMe('me_choose_prompt_drunk'));

/// A recorded table, changed in its values only (a board's, a talk's or a
/// vote's sizes are not all in a recorded game): the seats named in [leave]
/// gone from the table and the prompt, [add] more seats like the last (new ids, the
/// tokens no one has, the next seats), then every name in [rename] renamed.
/// The server's names are 20 characters at most (`display_name`).
Map<String, dynamic> tableOf(
  Map<String, dynamic> me, {
  Set<String> leave = const {},
  int add = 0,
  Map<String, String> rename = const {},
}) {
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  // A night board's prompt offers every other player; the talk has none;
  // the vote offers every other player as its `vote_targets`.
  final targets =
      ((me['action_prompt'] as Map?)?['valid_targets'] as Map?)?['player_ids']
          as List?;
  final votes = me['vote_targets'] as List?;
  final gone = {
    for (final p in players)
      if (leave.contains(p['display_name'])) p['player_id'],
  };
  players.removeWhere((p) => gone.contains(p['player_id']));
  targets?.removeWhere(gone.contains);
  votes?.removeWhere(gone.contains);
  final unused = TokenId.people
      .map((t) => t.name)
      .where((t) => !players.any((p) => p['token'] == t))
      .toList();
  for (var i = 0; i < add; i++) {
    final last = players.last;
    final id = (last['player_id'] as int) + 1;
    players.add({
      ...last,
      'player_id': id,
      'display_name': 'Seat $id',
      'token': unused[i],
      'seat': (last['seat'] as int) + 1,
    });
    targets?.add(id);
    votes?.add(id);
  }
  for (final p in players) {
    p['display_name'] = rename[p['display_name']] ?? p['display_name'];
  }
  // The counts are of the players at the table; a seat added is pending.
  if (me['progress'] case final Map<String, dynamic> progress) {
    final added = [for (final p in players.skip(players.length - add)) p];
    final pending = [
      ...(progress['pending'] as List).where((id) => !gone.contains(id)),
      for (final p in added) p['player_id'],
    ];
    progress['pending'] = pending;
    progress['needed'] = players.length;
    progress['done'] = players.length - pending.length;
  }
  return me;
}

/// A recorded `/me/` with the team its night told changed to [names] of the
/// recorded ones (the server names the others only, in seat order).
Map<String, dynamic> teamTold(
  Map<String, dynamic> me,
  List<String> Function(List<String> told) names,
) {
  for (final result in (me['night_results'] as List).cast<Map>()) {
    final info = result['revealed_info'] as Map;
    if (info['teammate_names'] case final List told) {
      info['teammate_names'] = names(told.cast<String>());
    }
  }
  return me;
}

/// Game 8's Doppelganger, first in seat order: once she copies a Werewolf or
/// a Mason, that role's team and the Minion are told her name too (the
/// server's rule), the largest teams there are.
final doppelganger = nineSeats.first;

/// [told] with the [doppelganger] among them.
List<String> withDoppelganger(List<String> told) => [
  doppelganger.name,
  ...told,
];

/// [me] with only [names] (display names at its table) still pending, in
/// seat order, and everyone else done.
Map<String, dynamic> pendingOnly(Map<String, dynamic> me, Set<String> names) {
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  final progress = me['progress'] as Map<String, dynamic>;
  final pending = [
    for (final p in players)
      if (names.contains(p['display_name'])) p['player_id'],
  ];
  progress['pending'] = pending;
  progress['done'] = (progress['needed'] as int) - pending.length;
  return me;
}

/// [me] with everyone at its table pending but [names], in seat order.
Map<String, dynamic> doneOnly(Map<String, dynamic> me, Set<String> names) =>
    pendingOnly(me, {
      for (final p in (me['players'] as List).cast<Map<String, dynamic>>())
        if (!names.contains(p['display_name'])) p['display_name'] as String,
    });

/// Long names as a table has them, at most the server's 20 characters: one
/// name of two words that has to wrap, and short ones beside them.
const longNames = {
  'Ana': 'Christopher',
  'Ben': 'Maximiliano',
  'Cleo': 'Jo',
  'Dev': 'Esmeralda',
  'Esme': 'Bartholomew',
  'Fin': 'Ida',
  'Hana': 'Rosalind Fairweather',
  'Ida': 'Wolfgang',
  'Seat 41': 'Penelope',
};

/// The ten of [tenLong], in seat order, each with their sigil.
const tenNames = [
  ('Christopher', TokenId.moth),
  ('Maximiliano', TokenId.hare),
  ('Jo', TokenId.spindle),
  ('Esmeralda', TokenId.scythe),
  ('Bartholomew', TokenId.bell),
  ('Ida', TokenId.crow),
  ('Rosalind Fairweather', TokenId.key),
  ('Wolfgang', TokenId.thorn),
  ('Penelope', TokenId.antler),
  ('Gus', TokenId.lantern),
];

/// [me]'s table at ten with long names, the same ten on every screen: as
/// many seats added as make ten ([tableOf]), the table turned so this
/// phone's player sits first, then each seat given [tenNames]' name and
/// sigil in seat order, so this phone's player is Christopher, the moth,
/// on 04, 08 and 09 alike. Only names, sigils and seats change: every id,
/// and so every count and pick, is the recording's.
Map<String, dynamic> tenLong(Map<String, dynamic> me) {
  final at = (me['players'] as List).length;
  tableOf(me, add: tenNames.length - at);
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  final you = players.indexWhere((p) => p['player_id'] == me['player_id']);
  final turned = [...players.skip(you), ...players.take(you)];
  for (final (seat, player) in turned.indexed) {
    final (name, token) = tenNames[seat];
    player['seat'] = seat;
    player['display_name'] = name;
    player['token'] = token.name;
  }
  me['players'] = turned;
  return me;
}

/// The first and last names of ten at one table, as long as the server takes
/// them (20 characters): on a phone each name's tag has a row of its own.
const tenFullNames = [
  'Bartholomew Nightjar',
  'Christopher Ashcombe',
  'Maximiliano Ferreira',
  'Esmeralda Blackwood',
  'Wolfgang Hohenstein',
  'Penelope Ravenscroft',
  'Rosalind Fairweather',
  'Sebastiana Mortimer',
  'Theodora Winterborne',
  'Alexandrina Hawthorn',
];

/// [tenLong]'s table under [tenFullNames], its first [count] players there and
/// all still to go.
Map<String, dynamic> tenFull(Map<String, dynamic> me, {int count = 10}) {
  tableOf(tenLong(me), leave: {for (final n in tenNames.skip(count)) n.$1});
  final players = (me['players'] as List).cast<Map<String, dynamic>>();
  for (final (seat, player) in players.indexed) {
    player['display_name'] = tenFullNames[seat];
  }
  return pendingOnly(me, tenFullNames.toSet());
}

/// Game 7's deck, as the strips and the builder count it.
final deckCounts = deckOf(recordedMe('me_choose_prompt_seer'));

/// A `/me/`'s `roles_in_game`.
Map<RoleId, int> deckOf(Map<String, dynamic> me) => {
  for (final entry in (me['roles_in_game'] as List).cast<Map>())
    serverRole(entry['role']): entry['count'] as int,
};

/// A recorded `/me/` with another deck in play, changed in its values only
/// (no recorded game has every night role, or none): `roles_in_game` is
/// [deck], each entry shaped like the recorded ones. Its counts add up to
/// the table and the middle, as a game's do.
Map<String, dynamic> withDeck(Map<String, dynamic> me, Map<RoleId, int> deck) {
  final entries = (me['roles_in_game'] as List).cast<Map<String, dynamic>>();
  final shape = entries.first;
  final players = (me['players'] as List).length;
  final cards = deck.values.fold(0, (sum, n) => sum + n);
  if (cards != players + 3) {
    throw ArgumentError('$cards cards for $players players and the middle');
  }
  me['roles_in_game'] = [
    for (final MapEntry(key: role, value: count) in deck.entries)
      {...shape, 'role': role.displayName, 'count': count},
  ];
  return me;
}

/// The deck builder's order (S03).
const deckOrder = [
  RoleId.werewolf,
  RoleId.minion,
  RoleId.mason,
  RoleId.seer,
  RoleId.robber,
  RoleId.troublemaker,
  RoleId.drunk,
  RoleId.insomniac,
  RoleId.hunter,
  RoleId.tanner,
  RoleId.doppelganger,
  RoleId.villager,
];

/// One phone of a recorded game: its `/me/` at the night board and, when
/// recorded, at the talk.
enum Viewer {
  seer('me_choose_prompt_seer', 'me_discussion_choose_seer'),
  robber('me_choose_prompt_robber', 'me_discussion_choose_robber'),
  villager('me_choose_prompt_villager', 'me_discussion_choose_villager'),
  loneWerewolf(
    'me_choose_prompt_werewolf_lone',
    'me_discussion_choose_werewolf_lone',
  ),
  troublemaker('me_choose_prompt_troublemaker', null),
  drunk('me_choose_prompt_drunk', 'me_discussion_choose_drunk'),
  doppelganger(
    'me_choose_prompt_doppelganger_look',
    'me_discussion_choose_doppelganger',
  ),
  doppelgangerFollowUp('me_choose_doppelganger_followup', null),
  windowOneSleeper('me_choose_prompt_window1_sleeper', null);

  const Viewer(this._night, this._talk);

  final String _night;
  final String? _talk;

  /// Its `/me/` at the board.
  Map<String, dynamic> get nightMe => recordedMe(_night);
  Map<String, dynamic> get talkMe => recordedMe(_talk!);

  ChoosePrompt get prompt => ChoosePrompt.fromMe(nightMe);
  List<NightSeat> get seats => NightSeat.seatsOf(nightMe);
  int get selfId => selfIn(nightMe);
  Map<RoleId, int> get deck => deckOf(nightMe);

  FaceContent get card => NightReport.fromMe(nightMe).card;
  FaceContent get you => NightReport.fromMe(nightMe).you(prompt);
  FaceContent get myNight => NightReport.fromMe(talkMe).myNight;

  /// The cards this phone tapped in the recorded game, read from what its
  /// night told it (the player it looked at or robbed, the center card it
  /// looked at or took); "You" when it was told nothing.
  List<String> get taps {
    final results = (talkMe['night_results'] as List).cast<Map>();
    if (results.isEmpty) return const [NightCopy.you];
    final info = results.last['revealed_info'] as Map;
    if (info.containsKey('roles')) {
      throw StateError(
        "A center look's result names the roles, not the cards: the server "
        'does not record which two this phone tapped.',
      );
    }
    return [
      if (info['target_name'] case final String name) name,
      if (info['card_index'] case final int index) centerName(index),
      if (info['center_card'] case {'index': final int index})
        centerName(index),
    ];
  }
}
