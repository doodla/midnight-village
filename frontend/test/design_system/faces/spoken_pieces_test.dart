import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/spoken_pieces.dart';

void main() {
  group('pieces read in turn', () {
    for (final (pieces, said) in [
      (<String>[], ''),
      (['Minion'], 'Minion'),
      (['You', 'Minion'], 'You. Minion'),
      (['Werewolves: You, Ida.', 'Minion'], 'Werewolves: You, Ida. Minion'),
      (['Ready?', 'Go!', 'You'], 'Ready? Go! You'),
      (['Wait…', 'You'], 'Wait… You'),
      (['Wait...', 'You'], 'Wait... You'),
      (['You', 'Masons: Only you.'], 'You. Masons: Only you.'),
    ]) {
      test('$pieces: a stop only after a piece with no mark of its own', () {
        expect(spokenInTurn(pieces), said);
      });
    }
  });
}
