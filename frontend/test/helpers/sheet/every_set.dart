import 'package:midnight_village/design_system/models/role.dart';

import 'night_record.dart';

// One night at every table it could have been played at: the decks that hold
// the cards the night itself names, with and without each other role.

RoleId _role(String canonical) =>
    RoleId.values.firstWhere((r) => r.name == canonical.toLowerCase());

/// Every set of roles that has all of [needed].
Iterable<Set<RoleId>> everySetWith(Set<RoleId> needed) sync* {
  final free = [
    for (final role in RoleId.values)
      if (!needed.contains(role)) role,
  ];
  for (var bits = 0; bits < 1 << free.length; bits++) {
    yield {
      ...needed,
      for (final (i, role) in free.indexed)
        if (bits & (1 << i) != 0) role,
    };
  }
}

/// The roles [me]'s night names: dealt, copied, and every card seen.
Set<RoleId> rolesOf(Map<String, dynamic> me) {
  final record = NightRecord(me);
  return {
    _role(record.dealt),
    if (record.copiedRole case final copied?) _role(copied),
    for (final shown in record.cards)
      if (shown.split(':').last case final role when role != 'down')
        _role(role),
  };
}

/// [me], a new body, played with the roles of [set] in the deck: off the
/// contract in its values only.
Map<String, dynamic> withSet(Map<String, dynamic> me, Set<RoleId> set) => {
  ...me,
  'roles_in_game': [
    for (final role in set)
      {
        'role': '${role.name[0].toUpperCase()}${role.name.substring(1)}',
        'count': 1,
      },
  ],
};
