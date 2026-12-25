import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import '../skin/card_back.dart';
import 'board_host.dart' show BoardHost, BoardView;

/// The shapes the board's paper pieces are drawn in ahead, as files: each with
/// its rim or torn edge, its grain and its shadow in the picture. A piece takes
/// the nearest shape and is stretched to its place.
enum PieceShape {
  card(Size(80, 100), margin: 14, sharp: 5.6),
  sign66(Size(66, 30), margin: 8, sharp: 2.4),
  sign100(Size(100, 30), margin: 8, sharp: 2.4),
  sign150(Size(150, 30), margin: 8, sharp: 2.4),
  sign210(Size(210, 30), margin: 8, sharp: 2.4),
  title150(Size(150, 54), margin: 8, sharp: 2),
  title240(Size(240, 54), margin: 8, sharp: 2),
  title340(Size(340, 54), margin: 8, sharp: 2);

  const PieceShape(this.size, {required this.margin, required this.sharp});

  static const signs = [sign66, sign100, sign150, sign210];
  static const titles = [title150, title240, title340];

  /// The piece itself, what its picture has round it for the shadow, and how
  /// many pixels a point has.
  final Size size;
  final double margin;
  final double sharp;

  Size get whole => Size(size.width + 2 * margin, size.height + 2 * margin);
  Size get pixels => Size(
    (whole.width * sharp).roundToDouble(),
    (whole.height * sharp).roundToDouble(),
  );

  /// The file of the piece called [name] in this shape, without its ending.
  String file(String name) =>
      '${name}_${size.width.round()}x${size.height.round()}';

  ArtImage art(ArtSet art, String name) =>
      ArtImage('${art.folder}/board/${file(name)}.webp', pixels: pixels);

  /// The one of [shapes] nearest to [box] in its proportions.
  static PieceShape nearest(List<PieceShape> shapes, Size box) =>
      shapes.reduce((a, b) {
        double off(PieceShape shape) {
          final by = shape.size.aspectRatio / box.aspectRatio;
          return by < 1 ? 1 / by : by;
        }

        return off(b) < off(a) ? b : a;
      });
}

/// Which pictures the night needs beside the board's own ([BoardPictures.stock]).
/// Nothing here says who holds which card but the viewer's own [portrait], which
/// every phone reads for its own.
@immutable
class PictureOrder {
  const PictureOrder({
    required this.art,
    required this.back,
    required this.tokens,
    required this.portrait,
  });

  final ArtSet art;
  final CardBack back;

  /// Everyone's token, in the order of the board's friends.
  final List<ArtImage?> tokens;
  final ArtImage portrait;

  ArtImage get _back => PieceShape.card.art(art, back.fileName);

  List<ArtImage> get all => [_back, ...tokens.nonNulls, portrait];

  @override
  bool operator ==(Object other) =>
      other is PictureOrder &&
      identical(other.art, art) &&
      other.back == back &&
      listEquals(other.tokens, tokens) &&
      other.portrait == portrait;

  @override
  int get hashCode => Object.hash(back, portrait, Object.hashAll(tokens));
}

/// The night's cards, signs and tokens, as the board holds them ([BoardHost]):
/// read once, together, and never disposed here. The app makes none of them
/// itself: a picture made while it runs is dear, most of all on an iPhone.
class BoardPictures {
  const BoardPictures._({
    required this.back,
    required this.front,
    required this.own,
    required this.signs,
    required this.tokens,
    required this.portrait,
  });

  /// Any card face down, and the blank front of the viewer's own.
  final ui.Image back;
  final ui.Image front;

  /// The paper of the viewer's own sign, and of a friend's in each of
  /// [PieceShape.signs].
  final ui.Image own;
  final List<ui.Image> signs;
  final List<ui.Image?> tokens;
  final ui.Image? portrait;

  static ArtImage _front(ArtSet art) => PieceShape.card.art(art, 'front');
  static ArtImage _own(ArtSet art) => PieceShape.signs.first.art(art, 'own');
  static List<ArtImage> _signs(ArtSet art) => [
    for (final shape in PieceShape.signs) shape.art(art, 'sign'),
  ];

  /// The board's own pieces, the same on every evening and every stage.
  static List<ArtImage> stock(ArtSet art) => [
    _front(art),
    _own(art),
    ..._signs(art),
  ];

  /// What [board] has of [order]; null while any of it is on its way, or where
  /// a piece of the board's own cannot be read.
  static BoardPictures? of(PictureOrder order, BoardView board) {
    if (!board.has(stock(order.art).followedBy(order.all))) return null;
    final signs = [for (final art in _signs(order.art)) ?board[art]];
    return switch ((
      board[order._back],
      board[_front(order.art)],
      board[_own(order.art)],
    )) {
      (final back?, final front?, final own?)
          when signs.length == PieceShape.signs.length =>
        BoardPictures._(
          back: back,
          front: front,
          own: own,
          signs: signs,
          tokens: [
            for (final art in order.tokens) art == null ? null : board[art],
          ],
          portrait: board[order.portrait],
        ),
      _ => null,
    };
  }
}

/// The picture [art] as it is in its file, its own copy to dispose; null where
/// it cannot be read. [keep] leaves it in the app's picture cache too.
Future<ui.Image?> readPicture(
  ArtImage art,
  ImageConfiguration configuration, {
  bool keep = true,
}) {
  final provider = AssetImage(art.path);
  final done = Completer<ui.Image?>();
  final stream = provider.resolve(configuration);
  late final ImageStreamListener listener;
  void finish(ui.Image? image) {
    if (done.isCompleted) return image?.dispose();
    done.complete(image);
    scheduleMicrotask(() {
      stream.removeListener(listener);
      if (!keep) unawaited(provider.evict(configuration: configuration));
    });
  }

  listener = ImageStreamListener((info, _) {
    finish(info.image.clone());
    info.dispose();
  }, onError: (_, _) => finish(null));
  stream.addListener(listener);
  return done.future;
}
