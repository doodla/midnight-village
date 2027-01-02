import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/role.dart';
import 'lobby_state.dart';

/// What the table says of the cards missing since the last game: "No Drunk,
/// no Insomniac this time". From [dealt] (`settings.dealt`) and the very
/// [cards] the row shows, so a card in the row is never called gone. "Only 1
/// Werewolf" while one stays; of the Villagers the row's own number says it.
///
/// Null: none missing, no cards at all, or more kinds than [mostGone]: another
/// set, not a missing card.
Words? cardsGone(Map<String, int> dealt, Map<RoleId, int> cards) {
  if (!cards.values.any((n) => n > 0)) return null;
  final said = [
    for (final role in deckOrder)
      if ((dealt[role.displayName] ?? 0) > (cards[role] ?? 0))
        switch (cards[role] ?? 0) {
          0 => TableCopy.none.fill({'card': role.displayName}),
          final left when role != RoleId.villager => TableCopy.only.fill({
            'n': left,
            'card': left == 1 ? role.displayName : role.pluralName,
          }),
          _ => null,
        },
  ].nonNulls.toList();
  if (said.isEmpty || said.length > mostGone) return null;
  final all = said.join(', ');
  return TableCopy.thisTime.fill({
    'cards': all[0].toUpperCase() + all.substring(1),
  });
}

/// The most kinds of card the line names.
const mostGone = 4;
