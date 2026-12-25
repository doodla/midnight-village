import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../layout/space.dart';
import '../skin/skin.dart';
import '../primitives/drawn.dart';

/// A QR code for [data] (02: the link that joins the table), drawn square in
/// the ink of the ground it sits on, with the quiet zone a reader needs. It
/// takes the width it is given, up to [side]. Its meaning is spoken through
/// [semanticLabel]; the modules are not read out.
class QrPicture extends StatelessWidget {
  const QrPicture({
    super.key,
    required this.data,
    this.side = defaultSide,
    this.semanticLabel,
  });

  final String data;
  final double side;
  final String? semanticLabel;

  /// Big enough to scan across a table.
  static const defaultSide = Sizes.qrLargest;

  /// The light border round the code, in modules (the standard asks for 4;
  /// the paper it sits on gives the rest).
  static const quietModules = 2;

  @override
  Widget build(BuildContext context) {
    final image = QrImage(
      QrCode(
        payload: QrPayload.fromString(data),
        errorCorrectLevel: QrErrorCorrectLevel.medium,
      ),
    );
    return Semantics(
      image: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.hasBoundedWidth
              ? side.clamp(0.0, constraints.maxWidth)
              : side;
          return SizedBox.square(
            dimension: width,
            child: Drawn(
              DrawnKind.qrCode,
              child: CustomPaint(
                painter: _QrPainter(image, ink: context.ground.text),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The sign of a table's code: a small code picture, three finder squares and
/// dots. With no corners round it: those are `ScanGlyph`'s, and mean "open the
/// camera".
class CodeGlyph extends StatelessWidget {
  const CodeGlyph({super.key, required this.color, this.size = 28});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Drawn(
    DrawnKind.qrCode,
    child: CustomPaint(
      size: Size.square(size),
      painter: _CodeGlyphPainter(color),
    ),
  );
}

class _CodeGlyphPainter extends CustomPainter {
  const _CodeGlyphPainter(this.color);

  final Color color;

  /// The sign's side in dots of the code.
  static const _side = 14;

  static const _finders = [(0, 0), (8, 0), (0, 8)];
  static const _dots = [(8, 8), (12, 8), (10, 10), (8, 12), (12, 12)];

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / _side;
    final fill = Paint()..color = color;
    Rect square(int x, int y, int side) =>
        Rect.fromLTWH(x * unit, y * unit, side * unit, side * unit);
    for (final (x, y) in _finders) {
      canvas
        ..drawDRRect(
          RRect.fromRectAndRadius(square(x, y, 6), Radius.circular(unit)),
          RRect.fromRectAndRadius(
            square(x + 1, y + 1, 4),
            Radius.circular(unit / 2),
          ),
          fill,
        )
        ..drawRect(square(x + 2, y + 2, 2), fill);
    }
    for (final (x, y) in _dots) {
      canvas.drawRect(square(x, y, 2), fill);
    }
  }

  @override
  bool shouldRepaint(_CodeGlyphPainter old) => old.color != color;
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image, {required this.ink});

  final QrImage image;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount + 2 * QrPicture.quietModules;
    // Whole device pixels per module would leave a ragged edge at odd sizes;
    // a module is a fraction of the side, the squares slightly overlapped so
    // no hairline shows between them.
    final module = size.width / count;
    final paint = Paint()
      ..color = ink
      ..isAntiAlias = false;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (!image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (col + QrPicture.quietModules) * module,
            (row + QrPicture.quietModules) * module,
            module + 0.5,
            module + 0.5,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image || old.ink != ink;
}
