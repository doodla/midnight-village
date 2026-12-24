import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/models/swap_words.dart';

// How a swap's words lie on its slip: a name breaks between its words and the
// slip grows; no letter is ever left out.

SwapFit fitOf(SwapWords words, {double letter = 8, double line = 20}) =>
    SwapFit.of(
      words,
      room: 230,
      nameLine: line,
      measure: (text) => text.length * letter,
    );

SwapWords swap(String? doer, String first, String second) => SwapWords(
  role: RoleId.troublemaker,
  doer: doer,
  first: SwapEnd.player(first),
  second: SwapEnd.player(second),
  spoken: '',
);

void main() {
  test('short names: the doer beside the arrows, two lines tall', () {
    final fit = fitOf(swap('Dev', 'Ana', 'Ben'));
    expect(fit.beside, isTrue);
    expect(fit.doer, ['Dev']);
    expect(fit.ends, [
      ['Ana'],
      ['Ben'],
    ]);
    expect(fit.height, 2 * 20 + 2 * SwapFit.down);
  });

  test('a doer who is one of the two is not said twice', () {
    expect(fitOf(swap(null, 'Ana', 'Ben')).doer, isEmpty);
  });

  test('long names: the doer above; at a larger text each name breaks between '
      'its words and the slip grows', () {
    final words = swap('Christopher', 'Rosalind Fairweather', 'Maximiliano');
    final one = fitOf(words, letter: 7);
    expect(one.beside, isFalse);
    expect(one.broken, isFalse);
    expect(one.height, 3 * 20 + 2 * SwapFit.down);
    final big = fitOf(words, letter: 12, line: 30);
    expect(big.ends.first, ['Rosalind', 'Fairweather']);
    expect(big.ends.last, ['Maximiliano']);
    expect(big.height, 4 * 30 + 2 * SwapFit.between + 2 * SwapFit.down);
  });

  test('no letter of a name is lost, at any text size', () {
    const names = ['Annabelle Whitlock', 'Maximilianoooooooooo', 'Bo Li Jo Al'];
    for (final letter in [6.0, 9.0, 14.0]) {
      final fit = fitOf(swap(names[0], names[1], names[2]), letter: letter);
      expect(fit.doer.join(' '), names[0]);
      expect([for (final e in fit.ends) e.join(' ')], names.sublist(1));
    }
  });

  test('cards held: named while they fit; then the ones between as faces '
      'alone; then the first and the last', () {
    const held = [RoleId.drunk, RoleId.robber, RoleId.seer, RoleId.tanner];
    ChainFit at(double letter) => ChainFit.of(
      held,
      room: 246,
      roleLine: 15,
      measure: (text) => text.length * letter,
    );
    expect(at(5).shown, held);
    expect(at(5).bare, isFalse);
    expect(at(7).shown, held);
    expect(at(7).bare, isTrue);
    expect(at(11).shown, [RoleId.drunk, RoleId.tanner]);
    for (final letter in [5.0, 7.0, 11.0]) {
      final fit = at(letter);
      final links = ChainFit.link * (fit.shown.length - 1);
      expect(fit.widths.reduce((a, b) => a + b) + links, lessThan(246.1));
    }
  });
}
