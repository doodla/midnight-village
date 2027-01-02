import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../skin/ground.dart';
import '../skin/skin_type.dart';

/// The mocks' button sizes, shrunk with the type (the owner's type choice of
/// 23 November 2026); a touch target is never under 48.
enum ButtonSize {
  /// The screen's one big moment (S01, S04, S11 "Play again"): 50 tall.
  large(primaryHeight: 50, secondaryHeight: 48, shadow: 1.2, minWidth: 0),

  /// Everywhere else: 48 tall.
  regular(primaryHeight: 48, secondaryHeight: 48, shadow: 1, minWidth: 0),

  /// In a sheet or beside a field (S03b "Close", S01 "Join"): 48 tall, at
  /// least 104 wide.
  compact(primaryHeight: 48, secondaryHeight: 48, shadow: 0.8, minWidth: 104);

  const ButtonSize({
    required this.primaryHeight,
    required this.secondaryHeight,
    required this.shadow,
    required this.minWidth,
  });

  /// Minimum heights; a button grows with larger text.
  final double primaryHeight;

  /// [primaryHeight], or more where the button lies down by [sunk]: a finger
  /// finds it where it rests, and what it is drawn on of that is 48 still.
  double heightOf({double sunk = 0}) => math.max(primaryHeight, 48 + sunk);
  final double secondaryHeight;

  /// The ground's primary shadow, times this (5,5 regular: 6,6 and 4,4).
  final double shadow;
  final double minWidth;

  /// The primary button's label at this size.
  TextStyle label(SkinType type) => switch (this) {
    large => type.buttonLabelLarge,
    regular => type.buttonLabel,
    compact => type.buttonLabelSmall,
  };
}

/// What a [PrimaryButton] can do now (first-time play spec, copy rule 4).
enum ButtonPhase {
  /// It acts: the screen's one amber fill.
  ready,

  /// Waiting for input; its label names what is missing ("Pick a name") and
  /// its reason is spoken ([PrimaryButton.waiting]).
  waiting,

  /// A gate: it keeps the label of what it will do ("Ready", "Choose
  /// Cleo") until the thing that unlocks it is done; a tap on it replays the
  /// screen's cue (`TeachOnce`).
  locked,

  /// Done: its label is the state in one word ("Chosen",
  /// "Locked"). Settled: no fill and no outline, only a check and the word
  /// in full ink where the button was, so it reads neither as a [locked]
  /// gate nor as something to tap; or, where the button stays
  /// (`PrimaryButton.stays`, 04's Ready), the button itself, pressed down.
  done,

  /// It acts, but is never amber: a button that must not be the loudest
  /// thing (a quiet action beside the screen's own).
  quiet,

  /// It acts, and it is on: a toggle the player has pressed (08's ready,
  /// tapped again to take it back). The button itself, pressed down and
  /// darker, the check before its words; the dark plate only ever means not
  /// yet.
  on;

  /// Its words on [ground] where it is no piece of paper. Done says something
  /// true ("Nothing to do", "Locked"): full ink; with no outline it still
  /// reads as nothing to press (playtest: the quiet ink read as too pale).
  Color inkOn(Ground ground) => switch (this) {
    ready => ground.onAccent,
    waiting => ground.quietText,
    done || locked || quiet || on => ground.text,
  };
}

/// Where the tap on a `PrimaryButton` stands, for a button whose answer only
/// the server gives: nothing on the screen says it is done before that.
enum ButtonTap {
  /// No tap on its way.
  rest,

  /// On its way: the button stays down under its own words.
  sending,

  /// No answer came: as it was before the tap (up; one that is on, down), it
  /// says "Try again".
  lost,

  /// "Try again" was tapped: down under those words.
  sendingAgain;

  /// It stays down and takes no other tap.
  bool get held => this == sending || this == sendingAgain;

  /// Its words are "Try again".
  bool get again => this == lost || this == sendingAgain;
}

/// A waiting slot's cut edge: a hard dark lip along the inside of its top, a
/// share of its height (about 5 px at the regular size), the paper above it
/// casting into the recess.
BoxDecoration slotEdge(Ground ground, BorderRadius radius) {
  const lip = 0.09;
  return BoxDecoration(
    borderRadius: radius,
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0, lip, lip, 1],
      colors: [
        ground.shadow,
        ground.shadow,
        Colors.transparent,
        Colors.transparent,
      ],
    ),
  );
}
