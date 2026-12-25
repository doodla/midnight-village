import 'dart:convert';
import 'dart:io';

import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';

import '../contract/contract_samples.dart';
import '../contract/contract_shape.dart';
import 'sheet_data.dart';
import 'story_samples.dart';

// The nights the rules model made for the painted board
// (backend/tests/onuw/data/board_cases.json), as the app would read them. The
// file says in words what each player was told; the server's payload for it
// is put together here: a recorded talk `/me/` with each told line as the
// entry recorded for that kind of result, changed in its values only, and
// the whole checked against the contract's shape. So the decoding is the
// app's own; which entry a line stands for is this file's reading.

class BoardNight {
  BoardNight._(this._json);

  final Map<String, dynamic> _json;

  String get name => _json['case'] as String;

  Map<String, RoleId> get dealt => {
    for (final MapEntry(:key, :value) in (_json['dealt'] as Map).entries)
      key as String: RoleId.values.byName(value as String),
  };

  Iterable<RoleId> get _center => [
    for (final role in (_json['center'] as Map).values)
      RoleId.values.byName(role as String),
  ];

  /// "werewolf", "a back", "doppelganger, now seer".
  String cardByDay(String player) =>
      (_json['own card by day'] as Map)[player] as String;

  List<String> told(String player) => _lines('told', player);

  List<String> readableInTheTalk(String player) =>
      _lines('still to be read all through the talk', player);

  List<String> _lines(String key, String player) =>
      ((_json[key] as Map)[player] as List? ?? const []).cast<String>();

  /// [player]'s own `/me/` at the talk after this night.
  Map<String, dynamic> meOf(String player) {
    final me = recordedMe('me_discussion_choose_villager');
    final seats = (me['players'] as List).cast<Map<String, dynamic>>();
    final names = dealt.keys.toList();
    if (names.length != seats.length) {
      throw StateError('$name: ${names.length} players, ${seats.length} seats');
    }
    for (final (i, seat) in seats.indexed) {
      seat['display_name'] = names[i];
    }
    final deck = [...dealt.values, ..._center];
    me['player_id'] = seats[names.indexOf(player)]['player_id'];
    (me['your_role'] as Map)['original_role'] = dealt[player]!.displayName;
    me['roles_in_game'] = [
      for (final role in deck.toSet())
        {
          'role': role.displayName,
          'count': deck.where((other) => other == role).length,
        },
    ];
    me['night_results'] = _entries(dealt[player]!, told(player));
    checkHttpBody('GET', '/onuw/games/g/me/', 200, me);
    return me;
  }

  NightReport reportOf(String player) => NightReport.fromMe(meOf(player));
}

/// Every case of the file: the nights, and the votes and ends, which say
/// nothing of what a player was told.
({List<BoardNight> nights, List<Map<String, dynamic>> ends}) boardCases() {
  final file = File(
    '${ContractSamples.dir.parent.path}'
    '/backend/tests/onuw/data/board_cases.json',
  );
  final all = (jsonDecode(file.readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  return (
    nights: [
      for (final json in all)
        if (json.containsKey('dealt')) BoardNight._(json),
    ],
    ends: [
      for (final json in all)
        if (!json.containsKey('dealt')) json,
    ],
  );
}

/// The roles that act in window 1 when copied.
const _atOnce = {
  RoleId.minion,
  RoleId.seer,
  RoleId.robber,
  RoleId.troublemaker,
  RoleId.drunk,
};

const _places = ['Left', 'Middle', 'Right'];

String _served(String role) => RoleId.values.byName(role).displayName;

/// The last entry the server recorded in [night] (`allNights`), with [values]
/// in place of its own.
Map<String, dynamic> _recorded(
  String night, [
  Map<String, Object> values = const {},
]) {
  final entry =
      (allNights[night]!()['night_results'] as List).last
          as Map<String, dynamic>;
  final info = entry['revealed_info'] as Map<String, dynamic>;
  for (final MapEntry(:key, :value) in values.entries) {
    if (!info.containsKey(key)) throw StateError('$night has no $key');
    info[key] = value;
  }
  return entry;
}

List<Map<String, dynamic>> _entries(RoleId dealt, List<String> told) {
  var acts = dealt;
  var wave = 2;
  final out = <Map<String, dynamic>>[];
  for (final (i, line) in told.indexed) {
    if (RegExp(r'^copied (\w+): (\w+)$').firstMatch(line) case final m?) {
      acts = RoleId.values.byName(m[2]!);
      out.add(
        _recorded('doppelganger-villager', {
          'target_name': m[1]!,
          'role': acts.displayName,
          'copied_role': acts.displayName,
        })..['wave'] = 1,
      );
      wave = _atOnce.contains(acts) ? 1 : 2;
      continue;
    }
    // A lone Werewolf's look is in the entry that says there is no other.
    if (acts == RoleId.werewolf && line.startsWith('saw ')) continue;
    final next = i + 1 < told.length ? told[i + 1] : null;
    out.add(_entry(acts, line, next)..['wave'] = wave);
  }
  return out;
}

Map<String, dynamic> _entry(RoleId acts, String line, String? next) {
  Match? says(String pattern) => RegExp('^$pattern\$').firstMatch(line);
  if (line == 'did nothing') return _recorded('robber-kept');
  if (line == 'sees no werewolf') return _recorded('minion-none');
  if (line == 'sees no other mason') return _recorded('mason-alone');
  if (line == 'sees no other werewolf') {
    final look = RegExp(r'^saw (\w+) (\w+)$').firstMatch(next ?? '');
    if (look == null) return _recorded('werewolf-lone');
    return _recorded('werewolf-lone-looked', {
      'center_card': {
        'index': _places.indexOf(look[1]!),
        'role': _served(look[2]!),
      },
    });
  }
  if (line.startsWith('sees ')) {
    final night = switch (acts) {
      RoleId.werewolf => 'werewolf-pair',
      RoleId.minion => 'minion',
      RoleId.mason => 'mason',
      _ => throw FormatException('${acts.name} sees no team', line),
    };
    return _recorded(night, {
      'teammate_names': [
        for (final one in line.substring(5).split(', ')) one.split(' ').first,
      ],
    });
  }
  if (says(r'saw (\w+): (\w+)') case final m?) {
    return _recorded('seer', {'target_name': m[1]!, 'role': _served(m[2]!)});
  }
  if (says(r'saw (\w+) (\w+), (\w+) (\w+)') case final m?) {
    return _recorded('seer-centre', {
      'roles': [_served(m[2]!), _served(m[4]!)],
      'center_indices': [_places.indexOf(m[1]!), _places.indexOf(m[3]!)],
    });
  }
  if (says(r"took (\w+)'s card: (\w+)") case final m?) {
    return _recorded('robber', {
      'target_name': m[1]!,
      'new_role': _served(m[2]!),
    });
  }
  if (says(r'took (\w+), unseen') case final m?) {
    return _recorded('drunk', {'card_index': _places.indexOf(m[1]!)});
  }
  if (says(r'swapped (\w+) and (\w+)') case final m?) {
    return _recorded('troublemaker', {
      'player1_name': m[1]!,
      'player2_name': m[2]!,
    });
  }
  if (says(r'own card at the end: (\w+)') case final m?) {
    return _recorded('insomniac-changed', {'current_role': _served(m[1]!)});
  }
  throw FormatException('No recorded result says this', line);
}
