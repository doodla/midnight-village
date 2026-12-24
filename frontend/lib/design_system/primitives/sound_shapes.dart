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
  // A cricket.
  'crickets':
      '1.6,13 5.6,11 13,10.6 17.6,11.4 21.2,13.4 20.8,16.4 17,17.6 9,17.4 '
      '3,15.4 | '
      '5,15.6 8.4,4 10,4.2 9.6,7.6 13.4,16.8 11.8,17.4 8.8,9.6 6.6,16.2 | '
      '8.2,17.6 6.8,21.8 8.4,22.2 10.4,17.8 | '
      '15.4,17.6 16.4,21.9 18,21.5 17.4,17.2 | '
      '18.6,11.8 18.8,7 13.8,2.4 14.8,1.3 20.4,6.4 20,12.2 | '
      '18.4,13.4 18.3,14.9 19.8,15 19.8,13.7',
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
      '12,0.4 12.7,3.2 17.8,8.6 16.9,9 17.3,22.6 6.8,22.8 7,9.1 6,8.7 '
      '11.3,3.2 | '
      '12,10 9.4,11.2 8.6,13.6 9.6,16 12.1,17 14.6,15.9 15.5,13.5 14.4,11 | '
      '11.6,11.4 12.6,11.3 12.6,13.4 14.4,14.3 13.9,15.2 11.6,14.1',
  // A door ajar.
  'door':
      '2.6,1.3 19.8,1.6 21.4,22.5 14.4,22.6 14.3,20.6 19,20.4 18,3.6 6.6,3.4 '
      '13,5.6 13.2,23 2.4,20.6 | '
      '9.6,12.2 9.7,14.8 11.5,15.2 11.4,12.6',
  // A wolf, its head thrown back.
  'howl':
      '20.6,1.2 21.4,2.8 16.6,7.4 22.2,6.4 22,8.2 16.4,12 15.2,15.4 18.6,22.8'
      ' 2,22.7 4,15.6 6.8,10.6 4.6,6.6 5.6,4.8 10,6.8 12.6,5 | '
      '12.2,7.2 11.4,8.8 13.4,8.2',
};
