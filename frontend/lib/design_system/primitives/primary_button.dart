import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../feel/foot_guard.dart';
import '../feel/phase_change.dart';
import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/elevation.dart';
import '../skin/skin.dart';
import 'busy_glow.dart';
import 'button_keys.dart';
import 'cut_paper.dart';
import 'paper_piece.dart';
import 'primary_button_kinds.dart';
import 'primary_button_words.dart';

// A caller that makes this button can name what its label is.
export '../copy/copy.dart' show Words;
export 'primary_button_kinds.dart';

/// The one main action of a screen: lantern amber with a hard shadow (and an
/// ink edge on day grounds), pressed down while held, when [phase] is ready.
/// Waiting, locked and quiet are an outline with no fill; done is no
/// button at all, a check and its word in full ink. One that [stays] (04's
/// and 08's Ready) keeps its amber paper once done or on, pressed down and
/// darker ([DownShade]), the check hung left of words that never move. A label
/// ending in [checkMark] is drawn with the check before the words, in every
/// phase. [busy] keeps a ready button filled and
/// readable, pressed in and lit from inside ([BusyGlow]) while the action is
/// on its way, and ignores more taps. A tap the server must have before
/// anything says it is done is [tap]: the button stays down, still, until
/// then.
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
    this.roomForDetail = false,
    this.roomForMark = false,
    this.againNames = false,
    this.tap = ButtonTap.rest,
    this.stays = false,
  }) : onLockedTap = null,
       reason = null,
       slot = false,
       roomFor = null,
       tries = null,
       _phase = ButtonPhase.ready;

  /// A toggle that is on ([ButtonPhase.on]): it [stays] down, and a tap takes
  /// it back.
  const PrimaryButton.on({
    super.key,
    required this.label,
    required VoidCallback this.onPressed,
    this.size = ButtonSize.regular,
    this.detail,
    this.roomForDetail = false,
    this.roomForMark = false,
    this.roomFor,
    this.tap = ButtonTap.rest,
    required Words this.tries,
  }) : onLockedTap = null,
       reason = null,
       againNames = false,
       icon = null,
       busy = false,
       rises = false,
       slot = false,
       stays = true,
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
       roomForDetail = false,
       roomForMark = false,
       roomFor = null,
       againNames = false,
       tap = ButtonTap.rest,
       tries = null,
       stays = false,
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
    this.roomForDetail = false,
    this.roomForMark = false,
    this.againNames = false,
  }) : onPressed = null,
       reason = null,
       busy = false,
       rises = false,
       roomFor = null,
       tap = ButtonTap.rest,
       tries = null,
       stays = false,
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
       roomForDetail = false,
       roomForMark = false,
       roomFor = null,
       againNames = false,
       tap = ButtonTap.rest,
       tries = null,
       stays = false,
       _phase = ButtonPhase.quiet;

  /// After the action: [label] says the state, and it stays disabled.
  const PrimaryButton.done({
    super.key,
    required this.label,
    this.size = ButtonSize.regular,
    this.detail,
    this.roomForDetail = false,
    this.roomForMark = false,
    this.roomFor,
    this.againNames = false,
    this.stays = false,
  }) : onPressed = null,
       icon = null,
       onLockedTap = null,
       reason = null,
       busy = false,
       rises = false,
       slot = false,
       tap = ButtonTap.rest,
       tries = null,
       _phase = ButtonPhase.done;

  /// The regular minimum height.
  static const height = 56.0;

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

  /// A glyph before the label.
  final IconData? icon;

  /// A second line under the label, smaller (08's "2 of 6 ready", 09's "1 of
  /// 5 voted", ready, locked or done): it says something true, so it is in
  /// the label's full ink.
  final String? detail;

  /// As tall with a [detail] or none, with the check mark or none: the label
  /// stays centred and the screen above does not move when a detail or the
  /// mark comes and goes (04, 08 and 09: two lines while the button asks, one
  /// with the check once it is done).
  final bool roomForDetail;

  /// As tall with the check mark or none, a detail's line aside: the screen
  /// above does not move when the mark comes and goes.
  final bool roomForMark;

  /// As tall as with these words, where they need two lines: the ones the
  /// button asked with, once its answer is shorter.
  final Words? roomFor;

  /// Its words can take two lines under "Try again" too ("Vote for" and a
  /// long name): in every phase it is as tall as with them there.
  final bool againNames;

  /// Where the tap on it stands. Held, it stays down as the finger left it
  /// and takes no other tap; lost, it says "Try again" on the same paper over
  /// what is tried, in the [detail]'s place: its own words, or [tries]. One
  /// that is on is still on then: down, with its check.
  final ButtonTap tap;

  /// What a tap on one that is on asks for ("Take it back"): its own words say
  /// what is so, not what it does.
  final Words? tries;

  /// Pressed, it stays down: the same amber paper, darker, from the finger to
  /// the server's answer and after ([PrimaryButton.done], [PrimaryButton.on]).
  final bool stays;
  final ButtonPhase _phase;

  ButtonPhase get phase => _phase;

  @override
  State<PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<PrimaryButton> {
  /// Keyboard focus (web): the paper lifts, no outline; one that is down stays
  /// down and is lit.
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

  /// Its check came while it stood here: it is pressed on. One that is there
  /// from the first frame (a reload) lies still.
  var _checked = false;

  /// A finger is on it while it stays down.
  var _again = false;

  @override
  void didUpdateWidget(PrimaryButton old) {
    super.didUpdateWidget(old);
    _checked = _staysDown(widget) && (_checked || !_staysDown(old));
    if (widget.phase != ButtonPhase.on) _again = false;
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

  /// Done or on, on its amber paper: down with no finger on it.
  static bool _staysDown(PrimaryButton button) =>
      button.stays &&
      (button.phase == ButtonPhase.done || button.phase == ButtonPhase.on);

  bool get _acts =>
      !widget.tap.held &&
      ((widget.phase == ButtonPhase.ready && !widget.busy) ||
          widget.phase == ButtonPhase.quiet ||
          widget.phase == ButtonPhase.on);

  /// Its words are "Try again" in place of its own.
  bool get _lost => widget.tap.again;

  Words get _tries => widget.tries ?? widget.label;

  /// The line under its words: under "Try again" what it tries, never a count.
  String? get _under => !_lost
      ? widget.detail
      : widget.roomForDetail || widget.againNames
      ? _tries
      : null;

  VoidCallback? get _onTap => switch (widget.phase) {
    _ when widget.tap.held => null,
    ButtonPhase.ready => widget.busy ? null : widget.onPressed,
    ButtonPhase.quiet || ButtonPhase.on => widget.onPressed,
    ButtonPhase.locked => widget.onLockedTap,
    ButtonPhase.waiting || ButtonPhase.done => null,
  };

  /// What its value says: that its tap is on its way, that it is pressed.
  String? get _value => widget.busy || widget.tap.held
      ? SpokenCopy.working
      : _staysDown(widget)
      ? SpokenCopy.pressed(_lost ? null : widget.detail)
      : _lost
      ? null
      : widget.detail;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final phase = widget.phase;
    final stays = widget.stays;
    final filled = phase == ButtonPhase.ready || stays;
    final dark = stays
        ? DownShade.of(
            context,
            ground.accent,
            again: _again || (phase == ButtonPhase.on && widget.tap.held),
            lit: _focused,
          )
        : null;
    final radius = BorderRadius.circular(skin.shape.radius);
    final keep = skin.shape.pressKeep;
    final rest = filled
        ? ground.elevation.primary.scaled(widget.size.shadow)
        : Elevation.none;
    // Busy, it stays pressed into its shadow while it works; a rise (the
    // waiting slot's cut-in) presses it for the frame it appears. A finger
    // presses it from the frame it lands (`Pressable`), whatever its phase
    // but done: on paper it sinks by the thickness of the amber's backing,
    // amber and bone alike, so it never slides over what is under it; plain,
    // the plaque sinks into its shadow and an outline dips.
    final down = widget.busy || _rising;
    final travel = rest.travel(keep);
    final sunk = down ? travel : Offset.zero;
    // Dressed up every phase but done is a piece of paper (`PaperPiece`): the
    // amber plaque when ready or down to stay; when it waits or is locked (a
    // slot too) the quietest piece (dark indigo, barely lifted: one locked
    // form), its label saying why; a quiet button a bone scrap.
    final bare = phase == ButtonPhase.done && !stays;
    final onPaper = context.dress.isPaper && !bare;
    final part = switch (widget.phase) {
      ButtonPhase.quiet => PaperPart.scrap,
      _ => PaperPart.primary,
    };
    final dim =
        widget.phase == ButtonPhase.waiting ||
        widget.phase == ButtonPhase.locked;
    final ink = stays
        ? skin.parts.downInk
        : onPaper
        ? PaperPiece.inkOf(context, part, locked: dim)
        : phase.inkOn(ground);
    final style = widget.size.label(skin.typography);
    final edge = ground.accentEdge;
    final thick = ground.elevation.primary.edge;
    Decoration decorated(bool down) => filled
        ? cutPaper(
            context,
            fill: down && dark != null ? dark.fill : ground.accent,
            radius: radius,
            elevation: down ? rest.pressed(keep) : rest,
          ).copyWith(
            border: edge != null && skin.shape.edgeWidth == 0
                ? Border.all(color: edge, width: skin.shape.stroke)
                : null,
          )
        : bare
        ? const BoxDecoration()
        : BoxDecoration(
            // An outline pressed fills with a hairline (as a secondary does).
            color: down ? ground.hairline : null,
            borderRadius: radius,
            border: Border.all(color: ground.outline, width: skin.shape.stroke),
          );

    final outline = decorated(false).padding.vertical;
    final onTap = _acts ? FootGuardScope.telling(context, _onTap) : _onTap;

    return Semantics(
      button: true,
      enabled: _acts,
      label: _lost ? SpokenCopy.again(_tries) : widget.label,
      liveRegion: _lost && !widget.tap.held,
      hint: phase == ButtonPhase.on && _acts && !_lost
          ? widget.tries
          : widget.reason,
      value: _value,
      // The words are this node's own, and so is the tap (the ink's tap is
      // left out with its words): a screen reader can press it.
      onTap: onTap,
      excludeSemantics: true,
      child: ButtonKeys(
        onTap: onTap,
        held: widget.tap.held,
        onFocus: (value) => setState(() => _focused = value),
        child: Pressable(
          enabled: widget.phase != ButtonPhase.done,
          held: widget.tap.held || _staysDown(widget),
          onAgain: phase == ButtonPhase.on && _acts
              ? (finger) => setState(() => _again = finger)
              : null,
          builder: (context, press, _) {
            final duration = Motion.within(context, _duration);
            final body = _paper(
              part: onPaper ? part : null,
              pressed: down,
              press: press,
              locked: dim,
              dark: dark,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  canRequestFocus: false,
                  hoverColor: onPaper ? Colors.transparent : null,
                  highlightColor: Colors.transparent,
                  splashColor: Colors.transparent,
                  borderRadius: radius,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (_focused && !onPaper)
                        Positioned.fill(child: PlainFocus(radius: radius)),
                      if (widget.busy)
                        Positioned.fill(
                          child: BusyGlow(colour: context.ground.paper),
                        ),
                      Padding(
                        // An outline is a part of its height, so every form of
                        // it is as tall.
                        padding: EdgeInsets.symmetric(
                          horizontal: stays ? Space.sm : Space.xl,
                          vertical: Space.sm - (onPaper ? 0 : outline / 2),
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
                                  child: ButtonWords(
                                    detail: _under,
                                    size: widget.size,
                                    ink: ink,
                                    roomForDetail: widget.roomForDetail,
                                    roomForMark: widget.roomForMark,
                                    roomForAgain: widget.againNames,
                                    roomFor:
                                        widget.roomFor ??
                                        (_lost || widget.againNames
                                            ? widget.label
                                            : null),
                                    hangs: stays,
                                    child: ButtonLabel(
                                      _lost
                                          ? BannerCopy.tryAgain
                                          : widget.label,
                                      style: style.copyWith(color: ink),
                                      checked:
                                          phase == ButtonPhase.on ||
                                          phase == ButtonPhase.done,
                                      hangs: dark,
                                      lands: _checked,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            return AnimatedContainer(
              // A button that has done its thing is cut in, not blended from
              // the amber it was (a muddy middle for a few frames). A finger
              // that came down before the change lifts on nothing: its tap meant
              // the button that was there ("Try again", not taking back).
              key: ValueKey((_rises, bare, widget.phase == ButtonPhase.on)),
              duration: duration,
              curve: Motion.curve,
              constraints: BoxConstraints(
                minHeight: widget.size.heightOf(sunk: stays ? thick : 0),
                minWidth: widget.size.minWidth,
              ),
              // A piece of paper sinks itself ([PaperPiece]).
              transform: onPaper
                  ? null
                  : Matrix4.translationValues(sunk.dx, sunk.dy, 0),
              foregroundDecoration:
                  widget.phase == ButtonPhase.locked && widget.slot && !onPaper
                  ? slotEdge(ground, radius)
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

  /// The paper under the button's [child] (dressed up: the same every build,
  /// from the label); plain, the child as it is.
  Widget _paper({
    required PaperPart? part,
    required bool pressed,
    required Animation<double> press,
    required bool locked,
    required DownShade? dark,
    required Widget child,
  }) => part == null
      ? child
      : PaperPiece(
          part: part,
          id: widget.label,
          pressed: pressed,
          press: press,
          sink: context.ground.elevation.primary.edge,
          // One that stays down shows the focus by its shade ([DownShade]).
          lifted: _focused && !pressed && !_staysDown(widget),
          locked: locked,
          enabled: widget.phase != ButtonPhase.waiting,
          // A finger on it once more is dark in its first frame.
          duration: _again ? Duration.zero : Motion.within(context, _duration),
          dark: dark,
          child: child,
        );
}
