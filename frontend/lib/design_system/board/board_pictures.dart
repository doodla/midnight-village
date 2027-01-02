import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../load_once_bundle.dart';
import '../primitives/asked_again.dart';
import '../skin/art_set.dart';
import '../skin/card_back.dart';
import 'board_ground.dart' show BoardGround;
import 'board_host.dart' show BoardHost, BoardStage;
import 'board_hour.dart';
import 'board_shape.dart';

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

/// The board's papers, by what they are for. A stage names what it needs of
/// them ([BoardStage.pictures]) and asks the board for each where it draws it
/// ([BoardHost.picture]). The app makes none itself: a picture made while it runs is
/// dear, most of all on an iPhone.
abstract final class BoardPictures {
  /// Any card face down.
  static ArtImage back(ArtSet art, CardBack back) =>
      PieceShape.card.art(art, back.fileName);

  /// The blank front of the viewer's own card.
  static ArtImage front(ArtSet art) => PieceShape.card.art(art, 'front');

  /// The paper of the viewer's own sign, and of a friend's in [shape].
  static ArtImage own(ArtSet art) => PieceShape.signs.first.art(art, 'own');
  static ArtImage sign(ArtSet art, PieceShape shape) => shape.art(art, 'sign');

  /// The board's own pieces, the same on every evening and every stage: always
  /// there, no stage names them.
  static List<ArtImage> stock(ArtSet art) => [
    front(art),
    own(art),
    for (final shape in PieceShape.signs) sign(art, shape),
  ];
}

/// The pictures of one hour's light, unpacked, in the order of
/// `BoardHour.pictures`; null: not here yet.
class LightPictures {
  const LightPictures(this.all);

  final List<ui.Image?> all;

  ui.Image? get plate => all[0];
  ui.Image? get roofs => all[1];
  ui.Image? get lamp => all[2];

  /// These with [image] as the one at [index].
  LightPictures having(int index, ui.Image image) =>
      LightPictures([...all]..[index] = image);

  void dispose() {
    for (final image in all) {
      image?.dispose();
    }
  }
}

/// A picture as its first try left it: there, or lost and still asked for
/// ([later] is null once nobody waits for it any more).
typedef PictureRead = ({ui.Image? image, Future<ui.Image?>? later});

extension LatePicture on PictureRead {
  /// Hands over a lost picture once it is there.
  void whenLate(ValueSetter<ui.Image> take) {
    final later = this.later;
    if (later == null) return;
    unawaited(
      later.then((image) {
        if (image != null) take(image);
      }),
    );
  }
}

/// Reads pictures for one widget, for as long as it lives: one that does not
/// come is asked for again ([AskingAgain]) until it does.
class PictureReader {
  final _lost = <AskingAgain, Completer<ui.Image?>>{};
  var _closed = false;

  /// The reads on their way, for a test to wait for.
  @visibleForTesting
  static final underway = <Object>{};

  Future<PictureRead> read(ArtImage art, AssetBundle bundle) async {
    try {
      return (image: await _once(art, bundle), later: null);
    } on Object catch (error) {
      return (image: null, later: _later(art, bundle, error));
    }
  }

  Future<ui.Image?> _later(ArtImage art, AssetBundle bundle, Object error) {
    final come = Completer<ui.Image?>();
    if (_closed) return Future.value();
    final asking = AskingAgain();
    _lost[asking] = come;

    late final VoidCallback again;
    void lost(Object error) => asking.lost(art.path, error, again, bundle);
    Future<void> ask() async {
      final ui.Image image;
      try {
        image = await _once(art, bundle);
      } on Object catch (error) {
        if (!come.isCompleted) lost(error);
        return;
      }
      _lost.remove(asking);
      come.isCompleted ? image.dispose() : come.complete(image);
    }

    again = () => unawaited(ask());
    lost(error);
    return come.future;
  }

  /// Nobody waits any more: what is still lost is told as never come.
  void close() {
    _closed = true;
    _lost.forEach((asking, come) {
      asking.stop();
      come.complete();
    });
    _lost.clear();
  }

  static Future<ui.Image> _once(ArtImage art, AssetBundle bundle) async {
    final read = Object();
    underway.add(read);
    final picture = readPicture(art, bundle);
    final discard = discardThisRead(bundle, art.path);
    try {
      return await picture;
    } on Object {
      discard();
      rethrow;
    } finally {
      underway.remove(read);
    }
  }
}

/// The painted night's pictures read before there is a board, for a speed trial
/// that must not time their reading. The app itself never does this: its board
/// reads what it needs as it comes.
abstract final class BoardAhead {
  static final _read = <String, ui.Image>{};

  /// The pictures asked for since the last [letGo], read or still on their way.
  static final _asked = <String, Future<void>>{};

  @visibleForTesting
  static int get held => _read.length;

  /// Done once every picture of the night on a [screen] of this size is
  /// decoded: dusk's and night's light, the next one's, which
  /// the night reads while it stands, every paper, the [back] of the game's
  /// cards, the friends' [tokens] and the [faces] the own card will show. A
  /// picture that does not come is an error, not a wait, and asking again
  /// reads only what is still missing.
  static Future<void> night(
    ArtSet art, {
    required Size screen,
    required CardBack back,
    required Iterable<TokenId> tokens,
    required Iterable<ArtImage> faces,
    required AssetBundle bundle,
  }) => Future.wait([
    for (final picture in {
      for (final hour in [
        BoardHour.dusk,
        BoardHour.night,
        BoardHour.night.next,
      ])
        ...hour.pictures(art, BoardShape.nearest(screen)),
      BoardGround.moon(art),
      ...BoardPictures.stock(art),
      for (final shape in PieceShape.titles) shape.art(art, 'title'),
      BoardPictures.back(art, back),
      for (final token in tokens) art.token(token),
      ...faces,
    })
      _asked[picture.path] ??= _ahead(picture, bundle),
  ]);

  static Future<void> _ahead(ArtImage art, AssetBundle bundle) async {
    final mine = _letGo;
    try {
      final image = await PictureReader._once(art, bundle);
      mine == _letGo ? _read[art.path] = image : image.dispose();
    } on Object {
      if (mine == _letGo) unawaited(_asked.remove(art.path));
      rethrow;
    }
  }

  static var _letGo = 0;

  /// Lets go of them, and of each still on its way as it comes; a board that
  /// has taken one keeps its own.
  static void letGo() {
    _letGo++;
    _asked.clear();
    for (final image in _read.values) {
      image.dispose();
    }
    _read.clear();
  }
}

/// The picture [art] as it is in its file, the caller's to dispose. It never
/// enters Flutter's picture cache, which would hold one that is let go of until
/// the next frame, and on a still screen none comes.
Future<ui.Image> readPicture(ArtImage art, AssetBundle bundle) async {
  if (BoardAhead._read[art.path] case final image?) return image.clone();
  final codec = await PaintingBinding.instance.instantiateImageCodecWithSize(
    await bundle.loadBuffer(art.path),
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}
