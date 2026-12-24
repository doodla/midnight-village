import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../primitives/deckle.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_places.dart';

/// A thing on the board drawn once, torn edge, shadow and grain with it, and
/// from then on moved as a picture.
class ReadyPicture {
  ReadyPicture._(this.image, this.size, this.margin);

  /// Draws [paint] for a thing of [size], with [margin] round it for its
  /// shadow, at [scale] pixels a point.
  factory ReadyPicture.draw(
    Size size, {
    required double scale,
    required double margin,
    required void Function(Canvas canvas) paint,
  }) {
    final whole = Size(size.width + 2 * margin, size.height + 2 * margin);
    final (width, height) = (
      (whole.width * scale).ceil(),
      (whole.height * scale).ceil(),
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(width / whole.width, height / whole.height)
      ..translate(margin, margin);
    paint(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return ReadyPicture._(image, size, margin);
  }

  final ui.Image image;

  /// The thing's own size, and what the picture has round it.
  final Size size;
  final double margin;

  void dispose() => image.dispose();
}

/// What the ready pictures are drawn from: another of any of these, and they
/// are drawn again.
@immutable
class PictureOrder {
  const PictureOrder({
    required this.places,
    required this.scale,
    required this.back,
    required this.names,
    required this.tokens,
    required this.skin,
    required this.face,
    required this.portrait,
  });

  /// No picture is sharper than this many pixels a point.
  static const sharpest = 2.0;

  final BoardPlaces places;
  final double scale;
  final ArtImage back;

  /// Everyone's name and token, in the order of [BoardPlaces.friends].
  final List<String> names;
  final List<ArtImage?> tokens;
  final Skin skin;

  /// What the viewer's own card says, and its picture.
  final FaceContent face;
  final ArtImage portrait;

  String get _said => [for (final page in face.pages) page.spoken].join('\n');

  @override
  bool operator ==(Object other) =>
      other is PictureOrder &&
      other.places.size == places.size &&
      other.places.card == places.card &&
      other.places.nameSize == places.nameSize &&
      other.places.nameLines == places.nameLines &&
      other.scale == scale &&
      other.back == back &&
      listEquals(other.names, names) &&
      listEquals(other.tokens, tokens) &&
      identical(other.skin, skin) &&
      other.portrait == portrait &&
      other._said == _said;

  @override
  int get hashCode => Object.hash(
    places.size,
    places.nameSize,
    scale,
    back,
    Object.hashAll(names),
    portrait,
    _said,
  );
}

/// The cards and name signs of one board, all drawn before any is shown.
class ReadyPictures {
  ReadyPictures._({
    required this.back,
    required this.ownBack,
    required this.ownFace,
    required this.signs,
  });

  /// A friend's or a center card, face down.
  final ReadyPicture back;

  /// The viewer's own card at the size it has in the hand, both sides.
  final ReadyPicture ownBack;
  final ReadyPicture ownFace;

  /// The name signs, in the order of [BoardPlaces.friends].
  final List<ReadyPicture> signs;

  Iterable<ReadyPicture> get all => [back, ownBack, ownFace, ...signs];

  /// Reads the art, then draws everything in one go: null when [stop] says the
  /// order has changed meanwhile.
  static Future<ReadyPictures?> draw(
    PictureOrder order,
    ImageConfiguration configuration, {
    required bool Function() stop,
  }) async {
    final places = order.places;
    final hand = places.hand.size;
    final token = Size.square(places.token);
    Future<ui.Image?> read(ArtImage? art, Size box) async => art == null
        ? null
        : await readPicture(art.decodedFor(box, order.scale), configuration);
    final read0 = await Future.wait([
      read(order.back, places.card),
      read(order.back, hand),
      read(order.portrait, hand),
      for (final art in order.tokens) read(art, token),
    ]);
    if (stop()) {
      for (final image in read0) {
        image?.dispose();
      }
      return null;
    }
    final [small, large, portrait, ...tokens] = read0;
    final paper = _Paper(order.skin, places);
    final done = ReadyPictures._(
      back: paper.card(places.card, order.scale, (c, r) => _cover(c, small, r)),
      ownBack: paper.card(hand, order.scale, (c, r) => _cover(c, large, r)),
      ownFace: paper.card(
        hand,
        order.scale,
        (c, r) => paper.face(c, r, order.face, portrait, order.portrait.focus),
      ),
      signs: [
        for (final (i, name) in order.names.indexed)
          paper.sign(
            name,
            tokens[i],
            order.scale,
            seed: i,
            own: i == order.names.length - 1,
          ),
      ],
    );
    for (final image in read0) {
      image?.dispose();
    }
    return done;
  }

  void dispose() {
    for (final picture in all) {
      picture.dispose();
    }
  }
}

/// The decoded picture of [provider], its own copy to dispose; null where the
/// file cannot be read. [keep] leaves it in the app's picture cache too.
Future<ui.Image?> readPicture(
  ImageProvider provider,
  ImageConfiguration configuration, {
  bool keep = true,
}) {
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

/// [image] over the whole of [box], what does not fit cut off round [focus].
void _cover(
  Canvas canvas,
  ui.Image? image,
  Rect box, [
  Alignment focus = Alignment.center,
]) {
  if (image == null) return;
  final whole = Size(image.width.toDouble(), image.height.toDouble());
  final fitted = applyBoxFit(BoxFit.cover, whole, box.size);
  canvas.drawImageRect(
    image,
    focus.inscribe(fitted.source, Offset.zero & whole),
    box,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// How paper is drawn into a ready picture.
class _Paper {
  _Paper(this.skin, this.places);

  final Skin skin;
  final BoardPlaces places;

  static const _bone = Color(0xFFECE4D0);
  static const _sign = Color(0xFFE9E2D0);
  static const _own = Color(0xFFE3A13A);
  static const _ink = Color(0xFF14152F);
  static const _disc = Color(0xFF1C1E4A);
  static const _line = Color(0xFF8C281F);

  static void _shadow(Canvas canvas, Path shape, double unit) {
    void cast(double down, double blur, Color colour) => canvas.drawPath(
      shape.shift(Offset(0, down * unit)),
      Paint()
        ..color = colour
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          Shadow.convertRadiusToSigma(blur * unit),
        ),
    );
    cast(5, 8, const Color(0xBB000000));
    cast(1, 2, const Color(0xFF000000));
  }

  /// A card of [size] whose picture is [paint]ed inside its paper rim, the rim
  /// as thick against the card as on the board.
  ReadyPicture card(
    Size size,
    double scale,
    void Function(Canvas canvas, Rect inside) paint,
  ) {
    final unit = size.width / places.card.width;
    return ReadyPicture.draw(
      size,
      scale: scale,
      margin: 14 * unit,
      paint: (canvas) {
        final whole = Offset.zero & size;
        RRect rounded(double inset) => RRect.fromRectAndRadius(
          whole.deflate(inset * unit),
          Radius.circular(math.max(1, 5 - inset) * unit),
        );
        _shadow(canvas, Path()..addRRect(rounded(0)), unit);
        canvas
          ..drawRRect(rounded(0), Paint()..color = _bone)
          ..drawRRect(rounded(2.5), Paint()..color = _line)
          ..save()
          ..clipRRect(rounded(4));
        paint(canvas, whole.deflate(4 * unit));
        canvas.restore();
      },
    );
  }

  /// The front: the portrait, and under it on paper the role's name and what
  /// the card tells its player now.
  void face(
    Canvas canvas,
    Rect box,
    FaceContent content,
    ui.Image? portrait,
    Alignment focus,
  ) {
    final type = skin.typography;
    final first = content.pages.first;
    final name = first.name ?? first.told?.heading;
    final told = [
      ?first.now,
      if (first.told case final team?) team.spokenOnYou,
      ?first.mates?.spoken,
      ...first.notes,
      for (final page in content.pages.skip(1)) ...page.lines,
    ];
    TextPainter words(double by) => TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      text: TextSpan(
        style: type.headline.copyWith(color: _ink),
        children: [
          if (name != null) TextSpan(text: name),
          for (final line in told)
            TextSpan(
              text: '\n$line',
              style: type.body.copyWith(color: _ink),
            ),
        ],
      ),
      textScaler: TextScaler.linear(by),
    )..layout(maxWidth: box.width - 16);
    var text = words(1);
    for (
      var by = 0.94;
      by > 0.6 && text.height > box.height * 0.55;
      by -= 0.06
    ) {
      text.dispose();
      text = words(by);
    }
    final panel = Rect.fromLTRB(
      box.left,
      box.bottom - text.height - 14,
      box.right,
      box.bottom,
    );
    _cover(
      canvas,
      portrait,
      Rect.fromLTRB(box.left, box.top, box.right, panel.top + 4),
      focus,
    );
    canvas.drawRect(panel, Paint()..color = _sign);
    const DeckleBorder(seed: 5, grain: true).paint(canvas, panel);
    text
      ..paint(
        canvas,
        Offset(box.left + (box.width - text.width) / 2, panel.top + 6),
      )
      ..dispose();
  }

  /// A friend's name on its strip of paper, the token before it.
  ReadyPicture sign(
    String name,
    ui.Image? token,
    double scale, {
    required int seed,
    required bool own,
  }) {
    final text = nameOn(name, skin, places);
    final size = Size(places.signWidth(text.width), places.signHeight);
    final picture = ReadyPicture.draw(
      size,
      scale: scale,
      margin: 8,
      paint: (canvas) {
        final box = Offset.zero & size;
        final edge = DeckleBorder(seed: seed + 31, torn: true, grain: true);
        final shape = edge.getOuterPath(box);
        canvas
          ..drawPath(
            shape.shift(const Offset(0, 2)),
            Paint()
              ..color = const Color(0x99000000)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
          )
          ..drawPath(shape, Paint()..color = own ? _own : _sign);
        edge.paint(canvas, box);
        final disc = Rect.fromCircle(
          center: Offset(
            BoardPlaces.signBefore + places.token / 2,
            size.height / 2,
          ),
          radius: places.token / 2,
        );
        canvas.drawOval(disc, Paint()..color = _disc);
        _cover(canvas, token, disc.deflate(places.token * 0.1));
        text.paint(
          canvas,
          Offset(
            BoardPlaces.signBefore + places.token + BoardPlaces.signGap,
            (size.height - text.height) / 2,
          ),
        );
      },
    );
    text.dispose();
    return picture;
  }
}

/// [name] laid out as its sign writes it: whole, on as many lines as the
/// board gives. A single word too long for a line is parted inside it.
TextPainter nameOn(String name, Skin skin, BoardPlaces places) {
  TextPainter lay(String words) =>
      TextPainter(
        text: TextSpan(text: words, style: _nameStyle(skin, places.nameSize)),
        textDirection: TextDirection.ltr,
      )..layout(
        maxWidth: places.nameLines == 1 ? double.infinity : places.nameMost,
      );
  final text = lay(name);
  if (text.computeLineMetrics().length <= places.nameLines) return text;
  text.dispose();
  return lay(name.split('').join('\u200B'));
}

TextStyle _nameStyle(Skin skin, double size) => skin.typography.nameSmall
    .copyWith(color: _Paper._ink, fontSize: size, height: 1);

/// The width of the longest of [names] in text sizes, as the board counts it
/// ([BoardPlaces]).
double longestName(Iterable<String> names, Skin skin) {
  const size = 100.0;
  var most = 0.0;
  for (final name in names) {
    final text = TextPainter(
      text: TextSpan(text: name, style: _nameStyle(skin, size)),
      textDirection: TextDirection.ltr,
    )..layout();
    most = math.max(most, text.width / size);
    text.dispose();
  }
  return most;
}

/// Everyone's word for the viewer's own sign.
String get ownName => NightCopy.you;
