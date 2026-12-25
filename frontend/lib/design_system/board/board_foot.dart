import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../primitives/paper_scrap.dart';
import '../primitives/primary_button.dart';

/// Which side of the foot the main button stands on. One stage's button never
/// comes up where the last one's was within the same moment: a stage that
/// follows another by itself takes the other side.
enum FootSide { left, right }

/// The foot of the painted board, the same on every stage: on the ground under
/// the cloth the phone's [settings], a quiet [onLeave], a plain paper [beside]
/// the main button ("Play with 4") and the [main] button, the app's own
/// `PrimaryButton` in any of its forms (or, for a guest, words).
///
/// It is as tall from the first frame as it can get on this phone at this text
/// size: a button that says "Try again" over what it tries. That button is laid
/// out unseen in the same place, so its height is measured and never copied,
/// and nothing over the foot moves when its words change ([BoardWithFoot]).
class BoldFoot extends StatelessWidget {
  const BoldFoot({
    super.key,
    this.settings,
    this.onLeave,
    this.leaving = false,
    this.beside,
    this.besideShown = true,
    required this.main,
    this.mainAt = FootSide.right,
    this.words = const [],
  });

  /// No wider than a finger's touch ([Sizes.finger]).
  final Widget? settings;

  /// Null: no way out here, and no paper for one.
  final VoidCallback? onLeave;

  /// The leave is on its way: its paper stays down.
  final bool leaving;
  final Widget? beside;

  /// Whether [beside] is there now; where it has a row of its own (larger
  /// text) that row is kept for it.
  final bool besideShown;
  final Widget main;
  final FootSide mainAt;

  /// Everything else [main] may say on this board.
  final List<Words> words;

  /// Round the row, and between its papers.
  static const edge = Space.xs;
  static const gap = Space.sm;

  /// Everything the button may say, laid out unseen: it is as tall as the
  /// tallest of it.
  Widget get _tallest => Visibility(
    visible: false,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: Stack(
      children: [
        for (final label in words)
          PrimaryButton(label: label, againNames: true, onPressed: () {}),
      ],
    ),
  );

  Widget _row({required Widget? beside, required Widget main}) {
    final leave = onLeave;
    final small = [
      ?settings,
      if (leave != null || leaving)
        PaperScrap(
          label: CommonCopy.leave,
          pinned: false,
          sends: true,
          snug: true,
          busy: leaving,
          onTap: leave ?? () {},
        ),
      ?beside,
    ];
    final button = Expanded(child: main);
    return Row(
      spacing: gap,
      children: switch (mainAt) {
        FootSide.right => [...small, button],
        FootSide.left => [button, ...small.reversed],
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final beside = this.beside;
    // Past this there is no room for three papers and words on the button.
    final over =
        beside != null && MediaQuery.textScalerOf(context).scale(1) > 1.1;
    Widget kept(Widget child, {required bool shown}) => Visibility(
      visible: shown,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: child,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: edge,
        ),
        child: ChangePart(
          name: ScreenPart.foot,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (over) kept(beside, shown: besideShown),
              Stack(
                alignment: Alignment.center,
                children: [
                  kept(
                    _row(beside: over ? null : beside, main: _tallest),
                    shown: false,
                  ),
                  _row(
                    beside: besideShown && !over ? beside : null,
                    main: main,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A board over its [foot]: the foot stands at the screen's lower edge, no
/// lower than the ground painted there needs ([ground]), and [board] fills the
/// whole screen behind it and is told how high the foot reaches. Both in one
/// pass, so the board is never laid out for another foot than the one under it.
class BoardWithFoot extends StatelessWidget {
  const BoardWithFoot({
    super.key,
    required this.foot,
    required this.ground,
    required this.board,
  });

  final Widget foot;

  /// The painted ground's height for a screen of this size.
  final double Function(Size screen) ground;
  final Widget Function(BuildContext context, double foot) board;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, screen) => CustomMultiChildLayout(
      delegate: _OverFoot(ground(screen.biggest)),
      children: [
        LayoutId(
          id: _Part.board,
          child: LayoutBuilder(
            // What the foot left of the screen.
            builder: (context, room) => OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: screen.maxHeight,
              maxHeight: screen.maxHeight,
              child: board(context, screen.maxHeight - room.maxHeight),
            ),
          ),
        ),
        LayoutId(
          id: _Part.foot,
          // On a low phone the names need the room more than the buttons do.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: screen.maxHeight > 720 ? 2 : 1.3,
            child: foot,
          ),
        ),
      ],
    ),
  );
}

enum _Part { board, foot }

class _OverFoot extends MultiChildLayoutDelegate {
  _OverFoot(this.ground);

  final double ground;

  @override
  void performLayout(Size size) {
    final foot = layoutChild(
      _Part.foot,
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    ).height;
    // In the middle of the ground, or as high over it as it must be.
    final tall = foot > ground ? foot : ground;
    layoutChild(
      _Part.board,
      BoxConstraints.tight(Size(size.width, size.height - tall)),
    );
    positionChild(_Part.board, Offset.zero);
    positionChild(
      _Part.foot,
      Offset(0, size.height - tall + (tall - foot) / 2),
    );
  }

  @override
  bool shouldRelayout(_OverFoot old) => old.ground != ground;
}
