import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../primitives/art_picture.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_ground.dart';
import 'board_places.dart';
import 'lobby_friend.dart';

/// The ten windows over the roof: a friend's is lit, their sign dark in it. A
/// sign has one house for good, so a window found once is found again; a
/// practice player takes the first house nobody lives in.
///
/// Every window is drawn from the start, unseen, so its light needs nothing
/// new when a friend sits down.
class LobbyWindows extends StatelessWidget {
  const LobbyWindows({super.key, required this.places, required this.friends});

  final BoardPlaces places;
  final List<LobbyFriend> friends;

  /// A dropped phone's window.
  static const away = 0.3;

  /// The window lit, with its glow, and [token]'s sign dark in it; and where
  /// in the picture the pane is.
  static ArtImage picture(ArtSet art, TokenId token) => ArtImage(
    '${art.folder}/board/windows/${token.name}.webp',
    pixels: const Size(105, 102),
  );
  static const _pane = Rect.fromLTWH(0.2299, 0.2361, 0.5401, 0.5278);

  /// The panes in each painting, in its own points.
  static const _panes = {
    BoardShape.tall: [
      Rect.fromLTWH(12.8, 132.2, 16.2, 15.5),
      Rect.fromLTWH(52.8, 133.9, 17.5, 16.7),
      Rect.fromLTWH(93.4, 129.1, 18.8, 17.9),
      Rect.fromLTWH(135.8, 135.2, 16.2, 15.5),
      Rect.fromLTWH(176.3, 130.9, 17.5, 16.7),
      Rect.fromLTWH(216.9, 132.0, 18.8, 17.9),
      Rect.fromLTWH(258.8, 132.1, 16.2, 15.5),
      Rect.fromLTWH(299.3, 133.4, 17.5, 16.7),
      Rect.fromLTWH(339.9, 129.0, 18.8, 17.9),
      Rect.fromLTWH(382.3, 135.1, 16.2, 15.5),
    ],
    BoardShape.short: [
      Rect.fromLTWH(11.6, 68.0, 12.8, 12.2),
      Rect.fromLTWH(46.9, 69.7, 13.8, 13.1),
      Rect.fromLTWH(82.7, 65.9, 14.8, 14.1),
      Rect.fromLTWH(119.6, 71.0, 12.8, 12.2),
      Rect.fromLTWH(154.9, 66.7, 13.8, 13.1),
      Rect.fromLTWH(190.7, 68.6, 14.8, 14.1),
      Rect.fromLTWH(227.6, 68.4, 12.8, 12.2),
      Rect.fromLTWH(262.9, 69.9, 13.8, 13.1),
      Rect.fromLTWH(298.7, 65.6, 14.8, 14.1),
      Rect.fromLTWH(335.6, 71.4, 12.8, 12.2),
    ],
    BoardShape.low: [
      Rect.fromLTWH(11.6, 58.0, 12.8, 12.2),
      Rect.fromLTWH(46.9, 59.7, 13.8, 13.1),
      Rect.fromLTWH(82.7, 55.9, 14.8, 14.1),
      Rect.fromLTWH(119.6, 61.0, 12.8, 12.2),
      Rect.fromLTWH(154.9, 56.7, 13.8, 13.1),
      Rect.fromLTWH(190.7, 58.6, 14.8, 14.1),
      Rect.fromLTWH(227.6, 58.4, 12.8, 12.2),
      Rect.fromLTWH(262.9, 59.9, 13.8, 13.1),
      Rect.fromLTWH(298.7, 55.6, 14.8, 14.1),
      Rect.fromLTWH(335.6, 61.4, 12.8, 12.2),
    ],
  };

  /// The players' ten signs, each its house; the houses fill from the middle
  /// of the street outwards.
  static final _signs = [
    for (final token in TokenId.values)
      if (!token.practice) token,
  ];
  static const _houses = [4, 1, 7, 2, 9, 6, 3, 8, 5, 0];

  /// Who lives in each of the ten houses.
  static List<LobbyFriend?> homes(List<LobbyFriend> friends) {
    final homes = List<LobbyFriend?>.filled(_houses.length, null);
    final later = <LobbyFriend>[];
    for (final friend in friends) {
      final sign = friend.token == null ? -1 : _signs.indexOf(friend.token!);
      if (sign < 0 || homes[_houses[sign]] != null) {
        later.add(friend);
      } else {
        homes[_houses[sign]] = friend;
      }
    }
    for (final friend in later) {
      final free = _houses.where((house) => homes[house] == null).firstOrNull;
      if (free != null) homes[free] = friend;
    }
    return homes;
  }

  @override
  Widget build(BuildContext context) {
    final art = context.skin.art;
    final across = places.size.width / places.shape.size.width;
    final down = places.size.height / places.shape.size.height;
    final panes = _panes[places.shape]!;
    final homes = LobbyWindows.homes(friends);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          children: [
            for (final (house, pane) in panes.indexed)
              Positioned(
                left: pane.left * across - _over(pane, across).left,
                top: pane.top * down - _over(pane, across).top,
                width: _over(pane, across).width,
                height: _over(pane, across).height,
                child: _Window(
                  // Unlit it holds the sign that would live here, so its
                  // picture is there before its friend.
                  picture: picture(
                    art,
                    homes[house]?.token ?? _signs[_houses.indexOf(house)],
                  ),
                  light: switch (homes[house]) {
                    null => BoardLight.unseen,
                    LobbyFriend(away: true) => away,
                    _ => 1,
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The picture's size for [pane], and how far it reaches past it.
  static Rect _over(Rect pane, double by) {
    final width = pane.width * by / _pane.width;
    final height = pane.height * by / _pane.height;
    return Rect.fromLTWH(_pane.left * width, _pane.top * height, width, height);
  }
}

class _Window extends StatelessWidget {
  const _Window({required this.picture, required this.light});

  final ArtImage picture;
  final double light;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: light),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Motion.reveal,
    builder: (context, light, _) =>
        ArtPicture(picture, opacity: AlwaysStoppedAnimation(light)),
  );
}
