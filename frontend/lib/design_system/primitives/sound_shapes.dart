import 'dart:ui';

import '../copy/copy.dart';

/// The soundboard's pictures (08), cut from paper as the friends' signs are, a
/// little uneven: filled shapes only, a hole where one piece lies in another,
/// in a square of [soundShapeBox]. By the sound's name; null: no such picture.
Path? soundShape(String name) => _paths.putIfAbsent(name, () {
  final corners = _corners[name];
  if (corners == null) return null;
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final piece in corners.split('|')) {
    path.addPolygon([
      for (final corner in piece.trim().split(' '))
        if (corner.split(',') case [final across, final down])
          Offset(double.parse(across), double.parse(down)),
    ], true);
  }
  return path;
});

const soundShapeBox = 24.0;

/// What a screen reader says for each picture, by the sound's name.
const soundNames = {
  'gasp': SpokenCopy.gasp,
  'boo': SpokenCopy.boo,
  'crickets': SpokenCopy.crickets,
  'drum': SpokenCopy.drum,
  'cat': SpokenCopy.cat,
  'clock': SpokenCopy.clock,
  'door': SpokenCopy.door,
  'howl': SpokenCopy.howl,
};

final _paths = <String, Path?>{};

/// The corners of each picture's pieces, in order: "across,down".
const _corners = {
  // A face, its mouth open.
  'gasp':
      '12,1.4 19.6,4.6 22.6,12 19.4,19.7 12,22.6 4.3,19.5 1.4,12 4.5,4.4 | '
      '6.6,7.2 6.2,11 9.6,10.6 9.5,6.8 | '
      '14.6,6.8 14.4,10.7 17.8,11 17.4,7.1 | '
      '12,12.8 9,14.8 8.8,18.4 12,20.2 15.3,18.3 15,14.7',
  // A thumb down.
  'boo':
      '1.6,3.2 6.2,2.8 6.6,13.6 1.9,13.9 | '
      '7.8,3.4 11,1.9 19,2.2 20.8,4.4 20.4,6 22,7.6 21.4,9.6 22.6,11.4 '
      '21.4,13.6 15.2,14 15.9,18.6 14.4,22.4 11.8,21.9 11.2,17.6 7.9,13.4',
  // A cricket: the folded leg, the feelers.
  'crickets':
      '5.8,14.6 8,12.8 15.4,12.3 19.2,12.8 21.8,15 20.8,17.6 16,18.7 '
      '8,18.3 | '
      '4.4,2.8 6.6,2.6 13.4,11.6 8.2,12.1 | '
      '3.7,4 5.4,5.4 3,21.8 0.9,21.9 | '
      '11.4,19.3 13.2,19.4 11.6,22.7 10,22.6 | '
      '16.4,19.4 18.2,19 19.6,22.4 17.9,22.7 | '
      '18.6,12 16.4,4.4 17.6,3.9 20.1,12.1 | '
      '20.9,12.6 21.9,5.2 23.1,5.5 22,13.4 | '
      '18.3,14.2 18.2,15.8 19.9,15.7 19.8,14.2',
  // A drum and its sticks.
  'drum':
      '3,11 21,10.6 20.4,21 12,22.6 3.7,21.2 | '
      '5.4,13.4 7.4,19.8 9.6,13.6 12,20.4 14.4,13.5 16.6,19.7 18.6,13.2 '
      '16.6,16 14.5,12.7 12,16.7 9.6,12.8 7.4,16.2 | '
      '2.2,2.4 3.6,1.3 12.6,8.6 11.6,9.8 | '
      '21.8,2 20.3,1 13.2,8.6 14.4,9.6',
  // A cat, sitting.
  'cat':
      '5.6,1.4 8.4,4.6 11.8,4.4 14.6,1.2 15.4,7.4 13.4,11 16.2,14.4 17.2,19.8'
      ' 19.4,19.6 20.4,16.4 18.8,12.6 20.6,11.6 22.6,16.2 21.2,21.4 17.8,22.8'
      ' 4.4,22.8 5.4,15.4 7,11.2 4.6,7.8 | '
      '7.4,6.8 7.3,8.3 9,8.4 | '
      '12.8,6.7 11.2,8.4 12.9,8.2 | '
      '9.2,9.4 10,10.8 11,9.4',
  // A clock tower.
  'clock':
      '12,0.4 12.8,3 19.2,8.4 18,9 18.4,22.6 5.8,22.8 6,9.1 4.8,8.6 '
      '11.2,3 | '
      '12,8.6 8.6,10 7.4,13.3 8.7,16.7 12.1,18 15.5,16.6 16.7,13.2 '
      '15.3,9.9 | '
      '11.4,10 12.7,9.9 12.7,13 15,14.5 14.3,15.5 11.4,13.9',
  // A door ajar.
  'door':
      '2.6,1.3 19.8,1.6 21.4,22.5 14.4,22.6 14.3,20.6 19,20.4 18,3.6 6.6,3.4 '
      '13,5.6 13.2,23 2.4,20.6 | '
      '9.6,12.2 9.7,14.8 11.5,15.2 11.4,12.6',
  // A wolf, its head thrown back, and the moon.
  'howl':
      '19.2,1 21.4,2.4 20.9,4.6 15.4,9.8 21.6,5.6 22,7.4 18.2,12.6 '
      '15.8,15.2 16.4,17.4 14.9,17.8 17.4,20 16.2,20.4 19.4,22.8 3,22.8 '
      '4.6,19.6 3.2,19.4 5.2,16 3.6,15.8 5.8,11.8 1.4,12.6 4.2,8.6 '
      '8.2,6.8 13.4,4.4 | '
      '11.8,8 13.8,6.6 13.4,8.6 | '
      '5.2,1 3.4,2.4 3.2,4.6 4.8,6 3,5.9 1.5,4.4 1.6,2.2 3.2,0.9',
};
