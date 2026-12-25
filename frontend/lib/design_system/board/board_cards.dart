import 'package:flutter/widgets.dart';

import '../faces/face_content.dart';
import '../night/night_pick.dart';
import '../skin/art_set.dart';
import 'board_card.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_sign.dart';

/// The cards and names that hang on the board, each at its place: the parts a
/// night is made of. The viewer is the last of [friends].
class BoardCards {
  const BoardCards({
    required this.places,
    required this.friends,
    required this.names,
    required this.tokens,
    required this.art,
    required this.back,
  });

  final BoardPlaces places;
  final List<NightSeat> friends;
  final List<BoardName> names;

  /// Everyone's token, in the order of [friends].
  final List<ArtImage?> tokens;
  final ArtSet art;

  /// The back every card here shows.
  final ArtImage back;

  int get own => friends.length - 1;

  Rect signAt(int friend) => places.signAt(friend, names[friend].width);

  /// Where a card or a name hangs.
  List<Rect> get taken => [
    for (var i = 0; i < 3; i++) places.centerAt(i),
    for (var i = 0; i < friends.length; i++) ...[places.cardAt(i), signAt(i)],
  ];

  Widget get cardBack => BoardPiece(back, shape: PieceShape.card);

  Widget _paper(Size size) {
    final shape = PieceShape.nearest(PieceShape.signs, size);
    return BoardPiece(BoardPictures.sign(art, shape), shape: shape);
  }

  Widget sign(int friend) => ExcludeSemantics(
    child: RepaintBoundary(
      child: BoardSign(
        name: names[friend],
        paper: friend == own
            ? BoardPiece(BoardPictures.own(art), shape: PieceShape.signs.first)
            : _paper(signAt(friend).size),
        token: tokens[friend],
      ),
    ),
  );

  /// The other friends and the center: they hang still. [onTap] is told the
  /// card a finger tapped.
  Iterable<Widget> others(ValueChanged<NightPick> onTap) sync* {
    Widget still(Rect at, double tilt, Widget child) => Positioned.fromRect(
      rect: at,
      child: Transform.rotate(
        angle: tilt,
        child: RepaintBoundary(child: child),
      ),
    );
    Widget touch(Rect at, String name, NightPick pick) => Positioned.fromRect(
      rect: at,
      child: Semantics(
        container: true,
        label: name,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => onTap(pick),
        ),
      ),
    );
    for (var i = 0; i < 3; i++) {
      yield still(places.centerAt(i), BoardPlaces.centerTilt(i), cardBack);
    }
    for (var i = 0; i < own; i++) {
      yield still(places.cardAt(i), BoardPlaces.tilt(i), cardBack);
    }
    yield Positioned.fromRect(
      rect: places.centerSign,
      child: RepaintBoundary(
        child: CenterSign(
          places: places,
          paper: _paper(places.centerSign.size),
        ),
      ),
    );
    for (var i = 0; i < own; i++) {
      yield Positioned.fromRect(rect: signAt(i), child: sign(i));
    }
    for (var i = 0; i < 3; i++) {
      yield touch(places.touchCenter(i), centerName(i), CenterPick(i));
    }
    for (var i = 0; i < own; i++) {
      final friend = friends[i];
      yield touch(places.touchAt(i), friend.name, PlayerPick(friend.id));
    }
  }
}
