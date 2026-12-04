import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'deckled_paper.dart';
import 'fit_line.dart';
import 'paper_piece.dart';

/// A text field in the skin (S01):
/// - [SkinField.paper]: a piece of paper raised off the ground, the words in
///   the heading face (your name), 56 tall;
/// - [SkinField.code]: an outline on the ground, the words tracked out in
///   capitals (a table code), 52 tall.
///
/// The caret of a field with the focus is steady: it does not blink, so a
/// resting screen with a focused field asks for no frames. On the web every
/// frame draws the whole screen (a repaint boundary saves nothing there), and
/// a blinking caret drew one every half second for as long as 01 was open.
/// Every text field of the app is a SkinField (`steady_caret_test.dart` fails
/// a `TextField` or `EditableText` anywhere else).
class SkinField extends StatelessWidget {
  const SkinField.paper({
    super.key,
    this.controller,
    this.hint,
    this.semanticLabel,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.maxLength,
    this.inputFormatters = const [],
    this.autofocus = false,
    this.focusNode,
  }) : _paper = true;

  const SkinField.code({
    super.key,
    this.controller,
    this.hint,
    this.semanticLabel,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction,
    this.maxLength,
    this.inputFormatters = const [],
    this.autofocus = false,
    this.focusNode,
  }) : _paper = false;

  final TextEditingController? controller;
  final String? hint;
  final String? semanticLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  final int? maxLength;
  final List<TextInputFormatter> inputFormatters;

  /// Takes the focus when it first shows (01's empty name).
  final bool autofocus;
  final FocusNode? focusNode;
  final bool _paper;

  static const paperHeight = 48.0;
  static const codeHeight = 48.0;

  /// The height a [SkinField.paper] takes at the phone's text size, as its
  /// build lays it out: the line as the text sets it, padded out to the
  /// paper's height (large text grows it).
  static double paperHeightIn(BuildContext context) {
    final style = context.skin.typography.name;
    final scaler = MediaQuery.textScalerOf(context);
    final line = scaler.scale((style.fontSize ?? 0) * (style.height ?? 1));
    final set = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final drawn = set.height;
    set.dispose();
    return math.max(paperHeight, drawn + math.max(0, paperHeight - line));
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final type = skin.typography;
    final radius = BorderRadius.circular(skin.shape.radius);
    final style = _paper
        ? type.name.copyWith(color: skin.paper.text)
        : type.code.copyWith(color: ground.text);
    final line = MediaQuery.textScalerOf(
      context,
    ).scale((style.fontSize ?? 0) * (style.height ?? 1));
    final constraints = BoxConstraints(
      minHeight: _paper ? paperHeight : codeHeight,
    );
    final hintColor = _paper ? skin.paper.quietText : ground.quietText;
    final field = _SteadyCaret(
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: textInputAction,
        maxLength: maxLength,
        inputFormatters: inputFormatters,
        autofocus: autofocus,
        focusNode: focusNode,
        textCapitalization: _paper
            ? TextCapitalization.words
            : TextCapitalization.characters,
        style: style,
        cursorWidth: skin.shape.caret,
        cursorColor: _paper ? skin.paper.text : ground.selection,
        decoration: InputDecoration(
          // Set smaller on a narrow field with large text, never cut short.
          hint: hint == null
              ? null
              : FitLine(
                  hint!,
                  style: style.copyWith(color: hintColor),
                  alignment: AlignmentDirectional.centerStart,
                ),
          counterText: '',
          isDense: true,
          // The line as the font sets it can fall a fraction short of [line]:
          // the field itself, not only its paper, keeps the finger's height.
          constraints: constraints,
          filled: false,
          // The line of text is padded out to the paper's height, so the whole
          // paper takes the finger, not only the line (and larger text grows
          // it).
          contentPadding: EdgeInsets.symmetric(
            horizontal: _paper ? Space.lg : Space.mdPlus,
            vertical: math.max(0, (constraints.minHeight - line) / 2),
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
    // Dressed up the field is a piece of paper (a bone scrap for the name, a
    // panel for the code): no outline. The paper never moves with the focus
    // (the cursor shows it): a web browser takes the focus away on the touch
    // that lands anywhere else, and the field must not drop as that part
    // sinks (the owner, 28 November 2026).
    final dressed = context.dress.isPaper;
    return Semantics(
      textField: true,
      label: semanticLabel,
      child: dressed
          ? ConstrainedBox(
              constraints: constraints,
              child: PaperPiece(
                part: _paper ? PaperPart.scrap : PaperPart.panel,
                id: (semanticLabel, #field),
                child: Align(alignment: Alignment.centerLeft, child: field),
              ),
            )
          : Container(
              constraints: constraints,
              alignment: Alignment.centerLeft,
              decoration: _paper
                  ? deckledPaper(
                      context,
                      fill: ground.paper,
                      id: (semanticLabel, #field),
                      elevation: ground.elevation.raised,
                    )
                  : BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: ground.outline,
                        width: skin.shape.stroke,
                      ),
                    ),
              child: field,
            ),
    );
  }
}

/// Makes the caret of the text field below it stay on. Flutter blinks a
/// focused field's caret twice a second, and on the web each blink draws the
/// whole screen (a repaint boundary saves nothing: flutter/flutter#196633), so
/// a screen at rest with a focused field was never at rest.
///
/// The switch is Flutter's own, `EditableText.debugDeterministicCursor`: a
/// plain static, not an assert, so it holds in a release build, and read in
/// two places only (where the blink starts and the caret's visibility), both
/// of an `EditableText`'s caret. It is global, which is safe because every
/// text field of the app is a [SkinField] (`steady_caret_test.dart` keeps it
/// so). The caret keeps the platform's own shape and handles; only the blink
/// is gone, on the web, Android and iOS alike.
class _SteadyCaret extends StatefulWidget {
  const _SteadyCaret({required this.child});

  final Widget child;

  @override
  State<_SteadyCaret> createState() => _SteadyCaretState();
}

class _SteadyCaretState extends State<_SteadyCaret> {
  @override
  void initState() {
    super.initState();
    EditableText.debugDeterministicCursor = true;
  }

  // Typing draws the field alone on Android and iOS; on the web a repaint
  // boundary saves nothing, every frame draws the whole screen.
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: widget.child);
}
