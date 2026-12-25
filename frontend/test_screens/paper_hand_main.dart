// A standalone web entry with nothing but your card and the vote's rope on a
// still board, to feel them and to measure what they cost (tool/scene_web_measure.js has the browser).
// Not part of the app: nothing imports it.
//
//   your card: touch it, hold it, drag it; a line at the top says seen, closed
//   the four cards at the sides: touch one and the rope is thrown over it
//   the lantern's place at the top: the end, all four hanged, pulled tight
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:midnight_village/design_system/feel/paper/paper_card_view.dart';
import 'package:midnight_village/design_system/feel/paper/paper_hand.dart';
import 'package:midnight_village/design_system/feel/paper/paper_picture.dart';
import 'package:midnight_village/design_system/board/card_front_paint.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/feel/rope/rope_painter.dart';
import 'package:midnight_village/design_system/feel/rope/rope_ribbon.dart';
import 'package:midnight_village/design_system/feel/rope/vote_rope.dart';
import 'package:midnight_village/design_system/feel/rope/vote_rope_view.dart';

void main() => runApp(const _Probe());

const _art = 'assets/skins/shadow_paper';
const _bone = Color(0xFFECE2CB);

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with SingleTickerProviderStateMixin {
  PaperHand? _hand;
  VoteRope? _rope;
  RopeRibbon? _ribbon;
  var _friends = const <Rect>[];
  var _over = false;
  late final _pull = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late HangedRopesPainter _ends;
  HangedRopesPainter _makeEnds() => HangedRopesPainter(
    cards: _friends,
    leans: const [.03, -.02, -.03, .02],
    top: 80,
    middle: MediaQuery.sizeOf(context).width / 2,
    pull: _pull,
    ribbon: _ribbon!,
  );

  /// The art where it is served beside the page; else strands drawn here.
  static Future<ui.Image> _strip() async {
    try {
      final got = Completer<ui.Image>();
      NetworkImage(Uri.base.resolve('rope.png').toString())
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (info, _) => got.complete(info.image),
              onError: (error, _) => got.completeError(error),
            ),
          );
      return await got.future;
    } on Object {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawRect(
          const Rect.fromLTWH(0, 3, 1024, 40),
          Paint()..color = const Color(0xFF6E5836),
        );
      for (var x = -64.0; x < 1088; x += 64) {
        canvas.drawLine(
          Offset(x, 8),
          Offset(x + 56, 38),
          Paint()
            ..strokeWidth = 14
            ..color = const Color(0xFFB59A68),
        );
      }
      return recorder.endRecording().toImage(1024, 46);
    }
  }

  void _down(Offset at) {
    if (at.dy < 80) {
      setState(() => _over = !_over);
      _over ? _pull.forward(from: 0) : _pull.value = 0;
      return;
    }
    for (final (i, card) in _friends.indexed) {
      if (!card.inflate(12).contains(at)) continue;
      return _rope!.throwTo(
        card.inflate(5),
        lean: const [.03, -.02, -.03, .02][i],
      );
    }
    _hand!.down(at);
  }

  PaperPicture? _picture;
  String _said = '';

  static Future<ui.Image> _load(String path) async {
    final data = await rootBundle.load(path);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    return (await codec.getNextFrame()).image;
  }

  Future<void> _begin(Size size) async {
    const ratio = 1.25;
    final held = Size(size.width * .56, size.width * .56 * ratio);
    final wide = size.width * .19;
    final picture = await PaperPicture.make(
      back: await _load('$_art/board/moon_80x100.webp'),
      front: CardFrontPaint(
        content: FaceContent(const [
          FacePage(
            portrait: RoleFacePortrait(RoleId.robber),
            name: 'Robber',
            lines: [],
          ),
        ]),
        paper: await _load('$_art/board/front_80x100.webp'),
        portrait: await _load('$_art/roles/robber.webp'),
        focus: Alignment.topCenter,
        type: SkinId.fallback.skin.typography,
      ),
      card: held,
      ratio: ui.PlatformDispatcher.instance.views.first.devicePixelRatio,
    );
    final ribbon = RopeRibbon(await _strip(), 11);
    final high = wide * ratio;
    _friends = [
      for (final x in [wide * .75, size.width - wide * .75])
        for (final y in [.26, .5])
          Rect.fromCenter(
            center: Offset(x, size.height * y),
            width: wide,
            height: high,
          ),
    ];
    final rope = VoteRope(
      nail: Offset(size.width / 2, size.height * .16),
      rest: Offset(size.width / 2, size.height * .3),
      still: const bool.fromEnvironment('STILL'),
    );
    final hand = PaperHand(
      stage: size,
      place: Rect.fromCenter(
        center: Offset(size.width / 2, size.height * .72),
        width: wide,
        height: wide * ratio,
      ),
      still: const bool.fromEnvironment('STILL'),
      top: size.height * .15,
      hand: Rect.fromCenter(
        center: size.center(Offset.zero),
        width: held.width,
        height: held.height,
      ),
      readingTime: const Duration(milliseconds: 2800),
      onSeen: () => setState(() => _said = 'seen'),
      onClosed: () => setState(() => _said = 'closed'),
    )..addListener(_moved);
    if (mounted) {
      setState(() {
        _hand = hand;
        _rope = rope;
        _ribbon = ribbon;
        _picture = picture;
        _ends = _makeEnds();
      });
    }
  }

  bool _awake = false;
  void _moved() {
    if (_hand!.awake != _awake) setState(() => _awake = _hand!.awake);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: LayoutBuilder(
      builder: (context, box) {
        final hand = _hand, picture = _picture;
        if (hand == null || picture == null) {
          if (_said.isEmpty) {
            _said = ' ';
            _begin(box.biggest);
          }
          return const ColoredBox(color: Color(0xFF20264A));
        }
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e.localPosition),
          onPointerMove: (e) => hand.move(e.localPosition),
          onPointerUp: (_) => hand.up(),
          onPointerCancel: (_) => hand.close(),
          child: Stack(
            children: [
              // under everything, so that the words cost nothing at the first
              // lift and what is counted there is the card's alone
              const Text(
                'seen closed',
                style: TextStyle(fontFamily: 'Gloock', color: _bone),
              ),
              const Positioned.fill(
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        colors: [Color(0xFF6A4A44), Color(0xFF20264A)],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: hand.place,
                child: Opacity(
                  opacity: _awake ? 0 : 1,
                  child: CustomPaint(painter: _Lying(picture)),
                ),
              ),
              for (final friend in _friends)
                AnimatedBuilder(
                  animation: _pull,
                  builder: (context, child) => Positioned.fromRect(
                    rect: friend.shift(
                      Offset(0, -HangedRopesPainter.rise(_pull.value)),
                    ),
                    child: child!,
                  ),
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _Lying(picture)),
                  ),
                ),
              Positioned.fill(
                child: _over
                    ? IgnorePointer(child: CustomPaint(painter: _ends))
                    : VoteRopeView(rope: _rope!, ribbon: _ribbon!),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 40,
                child: Text(
                  _said,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: 'Gloock', color: _bone),
                ),
              ),
              Positioned.fill(
                child: PaperCardView(hand: hand, picture: picture),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The card as the board draws it, from the same picture.
class _Lying extends CustomPainter {
  const _Lying(this.picture);

  final PaperPicture picture;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    picture.image,
    picture.back & Size(picture.wide, picture.high),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_Lying old) => old.picture != picture;
}
