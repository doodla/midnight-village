import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../faces/face_content.dart';
import '../layout/space.dart';
import '../skin/skin_type.dart';
import 'board_pictures.dart';
import 'board_sign.dart';

/// The front of the viewer's own card, painted in one go: the portrait, and
/// under it on paper the role's name and what the card tells them now. What is
/// held up on the board and what a finger folds over are both this.
@immutable
class CardFrontPaint {
  const CardFrontPaint({
    required this.content,
    required this.paper,
    required this.portrait,
    required this.focus,
    required this.type,
    this.scaler = TextScaler.noScaling,
  });

  final FaceContent content;
  final ui.Image? paper;
  final ui.Image? portrait;
  final Alignment focus;
  final SkinType type;
  final TextScaler scaler;

  static const _shape = PieceShape.card;

  /// The paper's rim round the picture, of the shape's own points.
  static const _rim = 4.0;

  /// The most of the card its words take.
  static const _most = 0.55;

  /// The role's name, or the team's word where that says the role.
  String? get name {
    final first = content.pages.first;
    return first.name ?? first.told?.heading;
  }

  /// What stands under the name, in reading order.
  List<String> get told {
    final first = content.pages.first;
    return [
      ?first.now,
      if (first.told case final team?) team.spokenOnYou,
      ?first.mates?.spoken,
      ...first.notes,
      for (final page in content.pages.skip(1)) ...page.lines,
    ];
  }

  /// The words on a card [width] wide, and what they are shrunk by there to
  /// leave the portrait its room.
  (TextPainter, double) words(Size card) {
    final inside = _inside(card);
    final title = type.headline.copyWith(color: BoardPaper.ink);
    final body = type.body.copyWith(color: BoardPaper.ink);
    final text =
        TextPainter(
          text: TextSpan(
            children: [
              if (name case final name?) TextSpan(text: name, style: title),
              for (final (i, line) in told.indexed)
                TextSpan(
                  text: i == 0 && name == null ? line : '\n$line',
                  style: body,
                ),
            ],
          ),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout(
          minWidth: inside.width - 2 * Space.sm,
          maxWidth: inside.width - 2 * Space.sm,
        );
    final room = inside.height * _most;
    return (text, math.min(1, room / (text.height + 2 * Space.xs)));
  }

  Rect _inside(Size card) =>
      (Offset.zero & card).deflate(_rim * card.width / _shape.size.width);

  /// Its shadow lies round [card], as the paper's picture has it.
  void paint(Canvas canvas, Size card) {
    if (paper case final paper?) drawPiece(canvas, paper, Offset.zero & card);
    final inside = _inside(card);
    final (text, shrunk) = words(card);
    final foot = (text.height + 2 * Space.xs) * shrunk;
    drawPortrait(
      canvas,
      Rect.fromLTRB(
        inside.left,
        inside.top,
        inside.right,
        inside.bottom - foot,
      ),
    );
    canvas
      ..save()
      ..translate(inside.center.dx, inside.bottom - foot)
      ..scale(shrunk);
    text.paint(canvas, Offset(-text.width / 2, Space.xs));
    canvas.restore();
    text.dispose();
  }

  /// The portrait over [to], its face kept.
  void drawPortrait(Canvas canvas, Rect to) {
    final portrait = this.portrait;
    if (portrait == null || to.isEmpty) return;
    final whole = Size(portrait.width.toDouble(), portrait.height.toDouble());
    final part = applyBoxFit(BoxFit.cover, whole, to.size).source;
    canvas.drawImageRect(
      portrait,
      focus.inscribe(part, Offset.zero & whole),
      to,
      _smooth,
    );
  }

  /// A paper piece over [to], with what its picture has round it.
  static void drawPiece(Canvas canvas, ui.Image piece, Rect to) {
    const size = _shape;
    final x = size.margin * to.width / size.size.width;
    final y = size.margin * to.height / size.size.height;
    canvas.drawImageRect(
      piece,
      Offset.zero & Size(piece.width.toDouble(), piece.height.toDouble()),
      Rect.fromLTRB(to.left - x, to.top - y, to.right + x, to.bottom + y),
      _smooth,
    );
  }

  static final _smooth = Paint()..filterQuality = FilterQuality.medium;

  @override
  bool operator ==(Object other) =>
      other is CardFrontPaint &&
      identical(other.content, content) &&
      other.paper == paper &&
      other.portrait == portrait &&
      other.focus == focus &&
      other.type == type &&
      other.scaler == scaler;

  @override
  int get hashCode =>
      Object.hash(content, paper, portrait, focus, type, scaler);
}

/// [CardFrontPaint] as a widget.
class CardFrontPainter extends CustomPainter {
  const CardFrontPainter(this.front);

  final CardFrontPaint front;

  @override
  void paint(Canvas canvas, Size size) => front.paint(canvas, size);

  @override
  bool shouldRepaint(CardFrontPainter old) => old.front != front;
}
