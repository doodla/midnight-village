import 'package:flutter/material.dart';

import '../copy/copy.dart';
import '../feel/phase_change.dart';
import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/elevation.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import 'cut_paper.dart';
import 'fit_line.dart';
import 'paper_mark.dart';
import 'paper_piece.dart';
import 'secondary_button.dart' show BusyMark;

// A caller that makes this button can name what its label is.
export '../copy/copy.dart' show Words;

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

  /// Done: its label is the state in one word ("Chosen", "Locked",
  /// "Ready ✓"). Settled: no fill and no outline, only a check and the word
  /// in quiet ink where the button was, so it reads neither as a [locked]
  /// gate nor as something to tap. (08's "Ready ✓" is a toggle, [on]:
  /// still a button, with the same check before the word.)
  done,

  /// It acts, but is never amber: a button that must not be the loudest
  /// thing (a quiet action beside the screen's own).
  quiet,

  /// It acts, and it is on: a toggle the player has pressed (08's "Ready ✓",
  /// tapped again to take it back). Dressed up, dark navy paper pressed a
  /// little into the ground where the amber was, its words in bone; never
  /// amber, never the locked form.
  on,
}

/// The one main action of a screen: lantern amber with a hard shadow (and an
/// ink edge on day grounds), pressed down while held, when [phase] is ready.
/// Waiting, locked and quiet are an outline with no fill; done is no
/// button at all, a check and its word in quiet ink: so the only amber on a
/// screen is a button that acts, and a finished step never looks like a gate
/// or a thing to tap. A label ending in [checkMark] is drawn with the check
/// before the words, in every phase. [busy] keeps a ready button filled and
/// readable but shows that the action is on its way and ignores more taps.
///
/// The night board's Choose waits as a slot ([PrimaryButton.locked] with
/// `slot`): the spec's outline with no fill (copy rule 10), cut into the
/// table, a dark lip along the inside of its top edge and its words in full
/// ink, so it reads as a place the amber paper is about to fill, not as a
/// broken button; and when the picks make it ready ([rises]) the amber paper
/// rises out of the slot over [Motion.quick] while it already takes the tap.
/// Taking the picks back cuts the amber out at once (no blend of the two).
class PrimaryButton extends StatefulWidget {
  /// It acts. A main button never sits silently disabled (the app's rule): a
  /// button that cannot act yet is [PrimaryButton.locked] (a tap leads to
  /// the fix) or [PrimaryButton.waiting] (it says why), never an `onPressed`
  /// of null, which this constructor does not take.
  const PrimaryButton({
    super.key,
    required this.label,
    required VoidCallback this.onPressed,
    this.busy = false,
    this.size = ButtonSize.regular,
    this.icon,
    this.rises = false,
    this.detail,
  }) : onLockedTap = null,
       reason = null,
       slot = false,
       _phase = ButtonPhase.ready;

  /// A toggle that is on ([ButtonPhase.on]): a tap takes it back.
  const PrimaryButton.on({
    super.key,
    required this.label,
    required VoidCallback this.onPressed,
    this.size = ButtonSize.regular,
    this.detail,
  }) : onLockedTap = null,
       reason = null,
       icon = null,
       busy = false,
       rises = false,
       slot = false,
       _phase = ButtonPhase.on;

  /// Nothing to do yet, and its label names what is missing ("Pick a name",
  /// "Need 3 players"): an outline with no fill that [reason] explains to a
  /// screen reader. Only where there is no fix a tap could lead to (else
  /// [PrimaryButton.locked]), or a change of this phone's is on its way.
  const PrimaryButton.waiting({
    super.key,
    required this.label,
    required String this.reason,
    this.size = ButtonSize.regular,
  }) : onPressed = null,
       onLockedTap = null,
       busy = false,
       icon = null,
       rises = false,
       slot = false,
       detail = null,
       _phase = ButtonPhase.waiting;

  /// A gate, locked: a tap calls [onLockedTap] (replay the cue) and does not
  /// act.
  const PrimaryButton.locked({
    super.key,
    required this.label,
    required VoidCallback this.onLockedTap,
    this.size = ButtonSize.regular,
    this.icon,
    this.slot = false,
    this.detail,
  }) : onPressed = null,
       reason = null,
       busy = false,
       rises = false,
       _phase = ButtonPhase.locked;

  /// It acts, outlined: never the screen's amber.
  const PrimaryButton.quiet({
    super.key,
    required this.label,
    required VoidCallback this.onPressed,
    this.size = ButtonSize.regular,
  }) : onLockedTap = null,
       reason = null,
       icon = null,
       busy = false,
       rises = false,
       slot = false,
       detail = null,
       _phase = ButtonPhase.quiet;

  /// After the action: [label] says the state, and it stays disabled.
  const PrimaryButton.done({
    super.key,
    required this.label,
    this.size = ButtonSize.regular,
    this.detail,
  }) : onPressed = null,
       icon = null,
       onLockedTap = null,
       reason = null,
       busy = false,
       rises = false,
       slot = false,
       _phase = ButtonPhase.done;

  /// The regular minimum height.
  static const height = 56.0;

  /// A waiting slot's dark lip along the inside of its top edge, as a share
  /// of its height (about 5 px at the regular size).
  static const slotLip = 0.09;

  /// A check mark at the end of a label ("Ready ✓"): the skin's fonts have
  /// no such glyph, so it is drawn as an icon after the words, the same on
  /// every phone (a device's fallback font would draw its own).
  static const checkMark = ' ✓';

  final Words label;
  final VoidCallback? onPressed;
  final VoidCallback? onLockedTap;

  /// Why a [PrimaryButton.waiting] waits, for a screen reader.
  final String? reason;
  final bool busy;
  final ButtonSize size;

  /// A locked button drawn as a slot (see above) instead of an outline.
  final bool slot;

  /// Coming from a locked [slot], the amber paper rises out of it.
  final bool rises;

  /// A glyph before the label (the padlock of "Lock in Cleo").
  final IconData? icon;

  /// A second line under the label, smaller (08's "2 of 6 ready", 09's "1 of
  /// 5 locked", ready, locked or done): it says something true, so it is in
  /// the label's full ink.
  final String? detail;
  final ButtonPhase _phase;

  ButtonPhase get phase => _phase;

  @override
  State<PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<PrimaryButton> {
  /// Keyboard focus (web): the paper lifts, no outline.
  var _focused = false;

  /// The button has just become ready from a slot: for this one frame it is
  /// drawn down in the slot, and the next build lets it rise.
  var _rising = false;

  /// Counts the rises: a rise is a new paper, amber from its first frame
  /// (the container is built afresh, so the slot's colour is never blended
  /// into the amber), drawn down in the slot and easing up.
  var _rises = 0;

  /// How long a change takes: `press`, but `quick` for the rise.
  var _duration = Motion.press;

  @override
  void didUpdateWidget(PrimaryButton old) {
    super.didUpdateWidget(old);
    final rise =
        widget.rises &&
        widget.phase == ButtonPhase.ready &&
        old.phase == ButtonPhase.locked &&
        old.slot;
    if (rise) {
      _rising = true;
      _rises++;
      _duration = Motion.quick;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _rising = false);
      });
    } else if (!_rising) {
      _duration = Motion.press;
    }
    // Taking the picks back: the slot is cut in again, not faded into.
    if (widget.phase == ButtonPhase.locked &&
        widget.slot &&
        old.phase == ButtonPhase.ready) {
      _rises++;
    }
  }

  bool get _acts =>
      (widget.phase == ButtonPhase.ready && !widget.busy) ||
      widget.phase == ButtonPhase.quiet ||
      widget.phase == ButtonPhase.on;

  VoidCallback? get _onTap => switch (widget.phase) {
    ButtonPhase.ready => widget.busy ? null : widget.onPressed,
    ButtonPhase.quiet || ButtonPhase.on => widget.onPressed,
    ButtonPhase.locked => widget.onLockedTap,
    ButtonPhase.waiting || ButtonPhase.done => null,
  };

  Widget _label(TextStyle style) {
    final label = widget.label;
    Widget words(String text) =>
        FitWords(text, textAlign: TextAlign.center, maxLines: 2, style: style);
    final scaled = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    // Dressed up the done mark is the paper's own (wax and a brush tick).
    final check = context.dress.isPaper
        ? PaperMark(size: scaled * context.skin.parts.markScale)
        : Icon(Icons.check, color: style.color, size: scaled);
    final bare = label.endsWith(PrimaryButton.checkMark)
        ? label.substring(0, label.length - PrimaryButton.checkMark.length)
        : label;
    if (widget.phase == ButtonPhase.done ||
        label.endsWith(PrimaryButton.checkMark)) {
      // The check first: one form of "Ready ✓" everywhere.
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.xs,
        children: [
          check,
          Flexible(child: words(bare)),
        ],
      );
    }
    return words(label);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final filled = widget.phase == ButtonPhase.ready;
    final radius = BorderRadius.circular(skin.shape.radius);
    final keep = skin.shape.pressKeep;
    final rest = filled
        ? ground.elevation.primary.scaled(widget.size.shadow)
        : Elevation.none;
    // Busy, it stays pressed into its shadow while it works; a rise (the
    // waiting slot's cut-in) presses it for the frame it appears. A finger
    // presses it from the frame it lands (`Pressable`), whatever its phase
    // but done: the plaque sinks into its backing, an outline dips.
    final down = widget.busy || _rising;
    final travel = rest.travel(keep);
    final sunk = down ? travel : Offset.zero;
    // Dressed up every phase but done is a piece of paper (`PaperPiece`): the
    // amber plaque when ready; when it waits or is locked (a slot too) the
    // quietest piece (dark indigo, barely lifted: one locked form), its label saying why; a
    // quiet button a bone scrap.
    final onPaper = context.dress.isPaper && widget.phase != ButtonPhase.done;
    final part = switch (widget.phase) {
      ButtonPhase.quiet => PaperPart.scrap,
      ButtonPhase.on => PaperPart.primaryOn,
      _ => PaperPart.primary,
    };
    final dim =
        widget.phase == ButtonPhase.waiting ||
        widget.phase == ButtonPhase.locked;
    final ink = onPaper
        ? PaperPiece.inkOf(context, part, locked: dim)
        : switch (widget.phase) {
            ButtonPhase.ready => ground.onAccent,
            ButtonPhase.waiting => ground.quietText,
            // Done says something true ("Nothing to do", "Locked"): full ink;
            // with no outline it still reads as nothing to press (playtest: the
            // quiet ink read as too pale).
            ButtonPhase.done ||
            ButtonPhase.locked ||
            ButtonPhase.quiet ||
            ButtonPhase.on => ground.text,
          };
    final style = widget.size.label(skin.typography);
    final edge = ground.accentEdge;
    Decoration decorated(bool down) => filled
        ? cutPaper(
            context,
            fill: ground.accent,
            radius: radius,
            elevation: down ? rest.pressed(keep) : rest,
          ).copyWith(
            border: edge != null && skin.shape.edgeWidth == 0
                ? Border.all(color: edge, width: skin.shape.stroke)
                : null,
          )
        : widget.phase == ButtonPhase.done
        ? const BoxDecoration()
        : BoxDecoration(
            // An outline pressed fills with a hairline (as a secondary does).
            color: down ? ground.hairline : null,
            borderRadius: radius,
            border: Border.all(color: ground.outline, width: skin.shape.stroke),
          );

    return Semantics(
      button: true,
      enabled: _acts,
      label: widget.label,
      hint: widget.reason,
      value: widget.busy ? SpokenCopy.working : widget.detail,
      // The words are this node's own, and so is the tap (the ink's tap is
      // left out with its words): a screen reader can press it.
      onTap: _onTap,
      excludeSemantics: true,
      child: Pressable(
        enabled: widget.phase != ButtonPhase.done,
        builder: (context, press, _) {
          final duration = Motion.within(context, _duration);
          final body = _paper(
            part: onPaper ? part : null,
            pressed: down,
            press: press,
            locked: dim,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: _onTap,
                focusColor: onPaper ? Colors.transparent : null,
                hoverColor: onPaper ? Colors.transparent : null,
                onFocusChange: (value) => setState(() => _focused = value),
                highlightColor: Colors.transparent,
                splashColor: Colors.transparent,
                borderRadius: radius,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Space.xl,
                        vertical: Space.sm,
                      ),
                      child: Center(
                        heightFactor: 1,
                        widthFactor: 1,
                        child: _words(
                          context,
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: Space.md,
                            children: [
                              if (widget.icon case final icon?)
                                Icon(icon, color: ink, size: style.fontSize),
                              Flexible(
                                child: _withDetail(
                                  _label(style.copyWith(color: ink)),
                                  ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Busy: the mark turns in the button's own end padding, so
                    // the label keeps its place and its line (it never wraps
                    // for the mark).
                    if (widget.busy)
                      PositionedDirectional(
                        end: Space.sm,
                        child: BusyMark(size: Space.xl, color: ink),
                      ),
                  ],
                ),
              ),
            ),
          );
          return AnimatedContainer(
            // A button that has done its thing is cut in, not blended from
            // the amber it was (a muddy middle for a few frames).
            key: ValueKey((_rises, widget.phase == ButtonPhase.done)),
            duration: duration,
            curve: Motion.curve,
            constraints: BoxConstraints(
              minHeight: widget.size.primaryHeight,
              minWidth: widget.size.minWidth,
            ),
            // A piece of paper sinks itself ([PaperPiece]).
            transform: onPaper
                ? null
                : Matrix4.translationValues(sunk.dx, sunk.dy, 0),
            foregroundDecoration:
                widget.phase == ButtonPhase.locked && widget.slot && !onPaper
                // The slot's cut edge: a hard dark lip along its top, the
                // paper above it casting into the recess.
                ? BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [
                        0,
                        PrimaryButton.slotLip,
                        PrimaryButton.slotLip,
                        1,
                      ],
                      colors: [
                        ground.shadow,
                        ground.shadow,
                        Colors.transparent,
                        Colors.transparent,
                      ],
                    ),
                  )
                : null,
            // Plain, the cut paper and its shadow pressed by paint: the
            // plaque into its shadow, an outline by a dip.
            child: onPaper
                ? body
                : PressSink(
                    press: press,
                    by: (filled ? travel : PressSink.dip) - sunk,
                    child: PressDecoration(
                      press: press,
                      rest: decorated(down),
                      down: decorated(true),
                      duration: duration,
                      child: body,
                    ),
                  ),
          );
        },
      ),
    );
  }

  /// In a screen's foot, its words are a part of their own
  /// ([ScreenPart.words]): a change can show them going and coming apart
  /// from the paper they are on.
  static Widget _words(BuildContext context, Widget words) =>
      ChangePart.within(context) == ScreenPart.foot
      ? ChangePart(name: ScreenPart.words, child: words)
      : words;

  /// The label, and under it the [PrimaryButton.detail] line where there is
  /// one.
  Widget _withDetail(Widget label, Color ink) {
    final detail = widget.detail;
    if (detail == null) return label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        label,
        FitWords(
          detail,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: context.skin.typography.caption.copyWith(color: ink),
        ),
      ],
    );
  }

  /// The paper under the button's [child] (dressed up: the same every build,
  /// from the label); plain, the child as it is.
  Widget _paper({
    required PaperPart? part,
    required bool pressed,
    required Animation<double> press,
    required bool locked,
    required Widget child,
  }) => part == null
      ? child
      : PaperPiece(
          part: part,
          id: widget.label,
          pressed: pressed,
          press: press,
          lifted: _focused && !pressed,
          locked: locked,
          enabled: widget.phase != ButtonPhase.waiting,
          duration: Motion.within(context, _duration),
          child: child,
        );
}
