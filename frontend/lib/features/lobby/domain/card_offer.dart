import 'package:flutter/foundation.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/role.dart';

/// The cards the server would take out ([out]) or put in ([add]) so that the
/// deck fits again when friends left or came (`deal.offer`).
/// The host's one tap sends it back as it was shown ([toJson]); the server
/// uses all of it, or nothing when the table has moved since.
@immutable
class CardOffer {
  const CardOffer({this.seats, this.out = const {}, this.add = const {}});

  /// Null for none, and for one this phone cannot show whole (a role it does
  /// not know): then the button leads to the cards, as without an offer.
  static CardOffer? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final out = _cards(json['out']);
    final add = _cards(json['in']);
    if (out == null || add == null || (out.isEmpty && add.isEmpty)) return null;
    return CardOffer(seats: json['seats'] as int?, out: out, add: add);
  }

  /// The number of players the cards are for, when it is another than the
  /// table is set for ("Play with 4"); null: the table's own.
  final int? seats;
  final Map<RoleId, int> out;
  final Map<RoleId, int> add;

  static Map<RoleId, int>? _cards(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final cards = <RoleId, int>{};
    for (final MapEntry(:key, :value) in json.entries) {
      final role = RoleId.fromServer(key);
      if (role == null || value is! int || value < 1) return null;
      cards[role] = value;
    }
    return cards;
  }

  Map<String, Object?> toJson() => {
    'seats': seats,
    'out': {for (final e in out.entries) e.key.displayName: e.value},
    'in': {for (final e in add.entries) e.key.displayName: e.value},
  };

  /// [deck] (by the server's role names) with the offer used.
  Map<String, int> appliedTo(Map<String, int> deck) {
    final cards = {...deck};
    void change(RoleId role, int by) =>
        cards[role.displayName] = (cards[role.displayName] ?? 0) + by;
    out.forEach((role, n) => change(role, -n));
    add.forEach(change);
    return {
      for (final MapEntry(:key, :value) in cards.entries)
        if (value > 0) key: value,
    };
  }

  /// What the button says over [deck]: "Take out the Hunter", "Take out a
  /// Villager" (of several), "Add 2 cards".
  Words wordsOver(Map<RoleId, int> deck) => out.isNotEmpty
      ? DeckCopy.takeOut.fill({'cards': _said(out, deck)})
      : DeckCopy.putIn.fill({'cards': _said(add)});

  /// What "Play with 5" says when its tap takes [out] of [deck] too: "Play with
  /// 5, no Hunter", "Play with 7, 1 fewer Villager", "Play with 4, 3 fewer
  /// cards".
  Words playWith(int players, Map<RoleId, int> deck) {
    final n = _count(out);
    final role = out.length == 1 ? out.keys.single : null;
    final name = n == 1 ? role?.displayName : role?.pluralName;
    return TableCopy.playWithout.fill({
      'n': players,
      'cards': name == null
          ? TableCopy.fewerCards.fill({'n': n})
          : (deck[role] ?? 0) > n
          ? TableCopy.fewer.fill({'n': n, 'card': name})
          : TableCopy.none.fill({'card': name}),
    });
  }

  static int _count(Map<RoleId, int> cards) =>
      cards.values.fold(0, (a, b) => a + b);

  static Words _said(
    Map<RoleId, int> cards, [
    Map<RoleId, int> deck = const {},
  ]) {
    final n = _count(cards);
    if (cards.length > 1) return DeckCopy.someCards.fill({'n': n});
    final role = cards.keys.single;
    if (n > 1) {
      return DeckCopy.manyOf.fill({'n': n, 'cards': role.pluralName});
    }
    if (deck[role] == 1) {
      return DeckCopy.theOf.fill({'card': role.displayName});
    }
    final vowel = 'AEIOU'.contains(role.displayName[0]);
    return (vowel ? DeckCopy.anOf : DeckCopy.aOf).fill({
      'card': role.displayName,
    });
  }

  @override
  bool operator ==(Object other) =>
      other is CardOffer &&
      other.seats == seats &&
      mapEquals(other.out, out) &&
      mapEquals(other.add, add);

  @override
  int get hashCode => Object.hash(seats, out.length, add.length);
}
