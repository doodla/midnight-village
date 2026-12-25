import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';
import '../skin/card_back.dart';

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
  title340(Size(340, 54), margin: 8, sharp: 2),
  sheet125(Size(125, 236), margin: 8, sharp: 2),
  sheet176(Size(176, 180), margin: 8, sharp: 2),
  sheet200(Size(200, 236), margin: 8, sharp: 2),
  strip330(Size(330, 74), margin: 8, sharp: 2),
  strip330low(Size(330, 54), margin: 8, sharp: 2),
  sheet350(Size(350, 480), margin: 8, sharp: 1.5),
  tab84(Size(84, 70), margin: 8, sharp: 2),
  tab84low(Size(84, 54), margin: 8, sharp: 2),
  chip106(Size(106, 40), margin: 8, sharp: 2),
  strip166(Size(166, 56), margin: 8, sharp: 2);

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

  /// The one of [shapes] nearest to [box] in width and height: its edge and
  /// grain are stretched the least.
  static PieceShape closest(List<PieceShape> shapes, Size box) =>
      shapes.reduce((a, b) {
        double off(PieceShape shape) {
          double by(double a, double b) => a < b ? b / a : a / b;
          return by(shape.size.width, box.width) *
              by(shape.size.height, box.height);
        }

        return off(b) < off(a) ? b : a;
      });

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

/// Which pictures a board needs: another of any of these, and they are read
/// again. Nothing here says who holds which card but the viewer's own
/// [portrait], which every phone reads for its own.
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

/// The board's cards, signs and tokens, unpacked together. The app makes none
/// of them itself: a picture made while it runs is dear, most of all on an
/// iPhone.
class BoardPictures {
  BoardPictures._(this._all, int tokens)
    : back = _all[0]!,
      front = _all[1]!,
      own = _all[2]!,
      signs = [for (var i = 0; i < 4; i++) _all[3 + i]!],
      tokens = [for (var i = 0; i < tokens; i++) _all[7 + i]],
      portrait = _all[7 + tokens];

  final List<ui.Image?> _all;

  /// Any card face down, and the blank front of the viewer's own.
  final ui.Image back;
  final ui.Image front;

  /// The paper of the viewer's own sign, and of a friend's in each of
  /// [PieceShape.signs].
  final ui.Image own;
  final List<ui.Image> signs;
  final List<ui.Image?> tokens;
  final ui.Image? portrait;

  /// Reads them all; null when [stop] says they are no longer wanted, or a
  /// piece of the board's own cannot be read.
  static Future<BoardPictures?> read(
    PictureOrder order,
    ImageConfiguration configuration, {
    required bool Function() stop,
  }) async {
    Future<ui.Image?> piece(PieceShape shape, String name) =>
        readPicture(shape.art(order.art, name), configuration);
    final all = await Future.wait<ui.Image?>([
      piece(PieceShape.card, order.back.fileName),
      piece(PieceShape.card, 'front'),
      piece(PieceShape.signs.first, 'own'),
      for (final shape in PieceShape.signs) piece(shape, 'sign'),
      for (final art in order.tokens)
        art == null ? Future.value() : readPicture(art, configuration),
      readPicture(order.portrait, configuration),
    ]);
    if (stop() || all.take(7).contains(null)) {
      for (final image in all) {
        image?.dispose();
      }
      return null;
    }
    return BoardPictures._(all, order.tokens.length);
  }

  void dispose() {
    for (final image in _all) {
      image?.dispose();
    }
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
