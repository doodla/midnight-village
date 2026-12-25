import 'package:midnight_village/features/lobby/domain/card_offer.dart';

/// [lobby] with its `deal.offer` used, as the server answers `use-offer/`.
Map<String, dynamic> offerUsed(Map<String, dynamic> lobby) {
  final deal = lobby['deal'] as Map<String, dynamic>;
  final offer = CardOffer.fromJson(deal['offer'])!;
  final settings = lobby['settings'] as Map<String, dynamic>;
  final cards = offer.appliedTo((settings['roles'] as Map).cast<String, int>());
  final seats = offer.seats ?? settings['seats'] as int?;
  final have = cards.values.fold(0, (a, b) => a + b);
  return {
    ...lobby,
    'settings': {...settings, 'roles': cards, 'seats': seats},
    'deck_cards': cards,
    'deal': {
      ...deal,
      'ok': true,
      'need': have,
      'have': have,
      'seats': seats,
      'offer': null,
    },
    'rev': (lobby['rev'] as int? ?? 0) + 1,
  };
}
