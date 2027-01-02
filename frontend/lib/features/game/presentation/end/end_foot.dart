import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/set_words.dart';
import '../../../../design_system/primitives/pending.dart' show RequestFailure;
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/double_press.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/foot_row.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/paper_scrap.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_story.dart';
import '../../domain/night_timeline.dart';
import '../../domain/own_line.dart';

import 'end_night.dart';
import 'end_night_foot.dart';
import 'end_own_line.dart';
import 'end_reveal.dart';
import 'end_words.dart';

// The foot of the end board, on the cobbles, under the board's window: what
// the night did to this player's own card, on one line (`EndOwnLine`); "What
// happened" and the three cards nobody held on a row; then "Leave" and "Play
// again" on every phone, Play again the amber plaque (a guest's sets their
// mark and stays pressed down; a later tap clears it), a guest's with
// who starts the next game on a slip above them. Its rows are as tall as what
// is in them, measured at the phone's text size, and its air is less on a short
// phone; the board's window is what is left above it, and where that is too
// low the slip shares the row of "What happened". Its torn lip lies over
// the board's foot.

/// The middle cards' portrait, the least a middle card is wide, and the paper
/// beside its role's tab (the tab is the role and 5 each side).
const _middlePortrait = Size(44, 33);
const _middleLeast = 52.0;
const _middleRoom = 2 * BoardCard.stripPad + 2;

/// How far apart the middle cards stand, and how much each is turned.
const _middleApart = 3.0;
const _middleTurn = 1.5 * math.pi / 180;

/// How far the card of a role nobody woke for comes up out of its row: at
/// night no line lies over it.
const _asleepUp = 18.0;
const _whatHappenedTurn = -3 * math.pi / 180;

/// What a control at the foot asks for: the one on its way shows busy, and
/// the others take no second request.
enum EndAct { playAgain, leave }

class EndFootBand extends StatelessWidget {
  const EndFootBand({
    super.key,
    required this.foot,
    required this.centre,
    required this.screenHeight,
    this.own,
    required this.busy,
    required this.onWhatHappened,
    required this.onPlayAgain,
    required this.onLeave,
    this.marked = false,
    this.onMark,
    this.newGame = false,
    this.failure,
    this.onTryAgain,
  });

  final EndFoot foot;
  final List<RoleId> centre;
  final double screenHeight;

  /// What the night did to this player's own card, on one line over the
  /// rest; null while the results tell no night.
  final OwnLine? own;
  final EndAct? busy;

  /// The last request did not work: one quiet line over the controls, with
  /// "Try again" where it may be sent again.
  final RequestFailure? failure;
  final VoidCallback? onTryAgain;
  final VoidCallback onWhatHappened;

  /// The host's "Play again": the table goes back to waiting, whoever is
  /// marked.
  final VoidCallback onPlayAgain;
  final VoidCallback onLeave;

  /// A guest's own mark is on: their "Play again" is a tag of paper.
  final bool marked;

  /// A guest's "Play again": sets or clears their mark.
  final VoidCallback? onMark;

  /// The host has played again and the banner says so: who starts the next
  /// game is not said twice (its room is kept, so the board stays put).
  final bool newGame;

  static double _air(double screenHeight) =>
      lerpDouble(Space.sm, Space.lgPlus, EndMetrics.tallness(screenHeight))!;

  /// How much taller the foot is for [own]: what the board's window gets
  /// back while the night plays on a board that scrolls.
  static double lineCost(OwnLine? own, double screenHeight) =>
      own == null ? 0 : Space.xxs + own.height + Space.xs - _air(screenHeight);

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    if (night == null) return _band(context, own);
    return ValueListenableBuilder(
      valueListenable: night.laidOut,
      builder: (context, _, _) => _band(context, night.tallWindow ? null : own),
    );
  }

  Widget _band(BuildContext context, OwnLine? own) {
    final bare = own == null && failure == null;
    final tall = EndMetrics.tallness(screenHeight);
    final between = lerpDouble(Space.sm, Space.md, tall)!;
    final lift = FootRow.clearOfCorner(over: between, end: _air(screenHeight));
    // The line lies close under the lip: the board gives up no more for it,
    // and it moves up a hair for the turned corner of a scrap lifted under it.
    final up = lift > 0 ? Space.hairline : 0.0;
    final top = own == null ? _air(screenHeight) : Space.xxs - up;
    final bottom = _air(screenHeight) + MediaQuery.paddingOf(context).bottom;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Positioned(
          left: 0,
          right: 0,
          top: -EndMetrics.lip,
          bottom: 0,
          // No touch is theirs: it goes to the page under them.
          child: IgnorePointer(child: BoardFoot(height: double.infinity)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            Space.sm,
            bare ? 0 : top,
            Space.sm,
            bottom,
          ),
          child: UntilFootTaken(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (failure case final failure?) ...[
                  EndRead.foot.part(
                    Notice(
                      message: failure.words,
                      action: failure.canRetry ? BannerCopy.tryAgain : null,
                      onAction: failure.canRetry ? onTryAgain : null,
                    ),
                  ),
                  if (own != null) SizedBox(height: between),
                ],
                if (own != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EndRead.own.part(
                      EndOwnLine(line: own, onTell: onWhatHappened),
                    ),
                  ),
                LayoutBuilder(
                  builder: (context, box) => _rows(
                    context,
                    box.maxWidth,
                    between,
                    lift: lift,
                    over: own != null ? Space.xs + up : (bare ? top : between),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// "What happened" left of the middle cards when it fits there (on two lines
  /// if that makes it fit), else under them; who starts the next game on its
  /// slip, beside it on a low phone ([EndMetrics.lowPhone]); then the buttons.
  /// The room [over] them is theirs: a scrap lifted into it is hit there too.
  Widget _rows(
    BuildContext context,
    double width,
    double between, {
    required double lift,
    required double over,
  }) {
    final cards = _MiddleCards(roles: centre);
    final fitted = IgnorePointer(
      child: FittedBox(fit: BoxFit.scaleDown, child: cards),
    );
    // While the night plays the same scrap leads back to the result: as wide
    // as the wider of its two labels, so nothing beside it moves.
    double wide(String day) => math.max(
      _scrapWidth(context, day),
      _scrapWidth(context, nightBackOf(day)),
    );
    const one = EndCopy.whatHappened, two = EndCopy.whatHappenedTwoLines;
    final room = width - Space.xs - cards.widthIn(context);
    final beside = [
      if (foot.whatHappened) ...[one, two],
    ].where((label) => wide(label) <= room).firstOrNull;
    final under = foot.whatHappened && beside == null;
    final taken = beside == null ? 0.0 : lift;
    final slip = _slip();
    final taller = foot.host ? 0.0 : _taller(context);
    // Under the cards it stands on the taller button, so that much higher.
    final raised = under ? math.max(0.0, lift - taller) : lift;
    Widget lifted(Widget child) => Padding(
      padding: EdgeInsets.only(bottom: raised),
      child: child,
    );
    Widget scrap(Words label) => lifted(
      Transform.rotate(
        angle: _whatHappenedTurn,
        child: NightScrap(
          day: label,
          width: wide(label),
          onTap: onWhatHappened,
        ),
      ),
    );
    final paired =
        under &&
        slip != null &&
        EndMetrics.lowPhone(
          screenHeight,
          MediaQuery.textScalerOf(context).scale(1),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: over - taken),
        EndRead.foot.part(
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (beside != null) ...[scrap(beside), const Spacer()],
              Flexible(
                flex: beside == null ? 1 : 0,
                child: Padding(
                  padding: EdgeInsets.only(top: taken),
                  child: fitted,
                ),
              ),
            ],
          ),
        ),
        if (under) ...[
          // Clear of the turned scrap's corners.
          SizedBox(height: Space.md - raised - taller),
          EndRead.foot.part(
            Row(
              children: [
                scrap(paired ? two : one),
                if (paired) ...[
                  const SizedBox(width: Space.xs),
                  Expanded(child: lifted(slip)),
                ],
              ],
            ),
          ),
        ],
        SizedBox(height: between - (under ? 0 : taller)),
        if (slip != null && !paired) ...[
          EndRead.foot.part(slip),
          SizedBox(height: between),
        ],
        EndRead.foot.part(foot.host ? _hostRow() : _guestRow()),
      ],
    );
  }

  /// How much taller a guest's Play again is than the host's, because it can
  /// lie down: out of the air under the cards, so the board has the same room.
  static double _taller(BuildContext context) {
    const size = ButtonSize.large;
    final words = SetWords.of(
      context,
      EndCopy.playAgain,
      size.label(context.skin.typography),
    ).lineHeight;
    final plain = math.max(size.primaryHeight, words + 2 * Space.sm);
    final sunk = context.ground.elevation.primary.edge;
    return math.max(0, size.heightOf(sunk: sunk) - plain);
  }

  /// "Leave" for the host's phone and this phone's alike: the table goes on
  /// without it.
  Widget _leave() => PaperScrap(
    label: EndCopy.leave,
    onTap: onLeave,
    pinned: false,
    snug: true,
    sends: true,
    busy: busy == EndAct.leave,
  );

  /// "Play again": amber, and for a guest who has marked it, pressed down;
  /// "Leave" in the corner at its right. While Leave is on its way "Play again"
  /// stays as it is (the screen takes no second request).
  Widget _row(Widget playAgain) => FootRow(aside: _leave(), child: playAgain);

  Widget _hostRow() => _row(
    PrimaryButton(
      label: EndCopy.playAgain,
      onPressed: onPlayAgain,
      busy: busy == EndAct.playAgain,
      size: ButtonSize.large,
    ),
  );

  Widget _guestRow() {
    final mark = onMark ?? () {};
    return _row(
      DoublePressOnce(
        child: marked
            ? PrimaryButton.on(
                label: EndCopy.playAgain,
                onPressed: mark,
                size: ButtonSize.large,
                roomForMark: true,
                tries: TalkCopy.takeBack,
              )
            : PrimaryButton(
                label: EndCopy.playAgain,
                onPressed: mark,
                size: ButtonSize.large,
                roomForMark: true,
                stays: true,
              ),
      ),
    );
  }

  /// Who starts the next game, on a guest's phone while the host is at the
  /// table; null on any other.
  Widget? _slip() {
    final host = foot.host ? null : foot.hostName;
    if (host == null) return null;
    return Visibility(
      visible: !newGame,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: Align(
        alignment: Alignment.centerRight,
        heightFactor: 1,
        child: PaperSlip(
          label: EndCopy.hostDealsNext.fill({'host': host}),
          pinned: false,
          small: true,
          maxLines: 2,
        ),
      ),
    );
  }

  /// How wide a pinned scrap of [label] is: its widest line, its padding,
  /// its pin.
  static double _scrapWidth(BuildContext context, String label) {
    final skin = context.skin;
    return label
            .split('\n')
            .map((line) => _textWidth(context, line, skin.typography.name))
            .fold(0.0, math.max) +
        2 * Space.md +
        skin.parts.pinSize;
  }
}

double _textWidth(BuildContext context, String text, TextStyle style) =>
    SetWords.of(context, text, style).width;

/// The three cards nobody held, face up, side by side and level; past the
/// width they have, they wrap to a second row, right-aligned.
class _MiddleCards extends StatelessWidget {
  const _MiddleCards({required this.roles});

  final List<RoleId> roles;

  /// Each card's size at this phone's text size.
  List<Size> _sizes(BuildContext context) {
    final type = context.skin.typography;
    final scaler = MediaQuery.textScalerOf(context);
    final strip = math.max(
      EndMetrics.stripHeight,
      scaler.scale(type.tag.fontSize!) * (type.tag.height ?? 1.2) + 2,
    );
    final height =
        BoardCard.inset +
        _middlePortrait.height +
        EndMetrics.cardFoot +
        (strip - EndMetrics.stripHeight);
    // Each as wide as every role it shows, the night's too (What happened
    // turns it in place).
    final story = EndNightScope.read(context)?.story;
    List<RoleId> held(int i) => [
      roles[i],
      if (story != null)
        for (final faces in [story.dealt, ...story.steps.map((s) => s.after)])
          if (i < faces.centre.length) faces.centre[i].strip,
    ];
    return [
      for (var i = 0; i < roles.length; i++)
        Size(
          held(i)
                  .map((r) => _textWidth(context, r.displayName, type.tag))
                  .fold(_middleLeast - _middleRoom, math.max) +
              _middleRoom,
          height,
        ),
    ];
  }

  double widthIn(BuildContext context) {
    final sizes = _sizes(context);
    return sizes.fold(0.0, (a, s) => a + s.width) +
        _middleApart * math.max(0, sizes.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final scaler = MediaQuery.textScalerOf(context);
    final strip = math.max(
      EndMetrics.stripHeight,
      scaler.scale(type.tag.fontSize!) * (type.tag.height ?? 1.2) + 2,
    );
    final sizes = _sizes(context);
    final night = EndNightScope.maybeOf(context);
    if (night != null && night.on && night.story != null) {
      return ValueListenableBuilder(
        valueListenable: night.laidOut,
        builder: (context, _, _) => _atNight(context, night, sizes, strip),
      );
    }
    final driver = EndRevealScope.maybeOf(context);
    // In the reveal they lie face down and turn with the last row.
    Widget turning(int i, Widget face) => driver == null
        ? face
        : revealMiddleTurn(
            driver,
            size: sizes[i],
            portraitWidth: _middlePortrait.width,
            angle: (i - 1) * _middleTurn,
            face: face,
          );
    return Semantics(
      label: EndCopy.middle.fill({
        'roles': roles.map((r) => r.displayName).join(EndCopy.listComma),
      }),
      excludeSemantics: true,
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: _middleApart,
        runSpacing: Space.xs,
        children: [
          for (var i = 0; i < roles.length; i++)
            SizedBox.fromSize(
              size: sizes[i],
              child: turning(
                i,
                BoardCard(
                  role: roles[i],
                  strip: roles[i].displayName,
                  paper: BoardPaper.winner,
                  size: sizes[i],
                  portraitWidth: _middlePortrait.width,
                  rect: Offset.zero & sizes[i],
                  angle: (i - 1) * _middleTurn,
                  stripHeight: strip,
                  semantics: roles[i].displayName,
                ),
              ),
            ),
        ],
      ),
    );
  }

  BoardCard _card(
    int i,
    Size size,
    double strip,
    StoryFace f,
    BoardPaper p, {
    bool raised = false,
  }) => BoardCard(
    role: f.face,
    strip: f.strip.displayName,
    paper: p,
    size: size,
    portraitWidth: _middlePortrait.width,
    rect: Offset.zero & size,
    angle: (i - 1) * _middleTurn,
    raised: raised,
    stripHeight: strip,
    semantics: f.strip.displayName,
  );

  /// At night: the cards in the middle at this step, turning as the step
  /// moves one (and at the night's opening from the result to the deal).
  Widget _atNight(
    BuildContext context,
    EndNight night,
    List<Size> sizes,
    double strip,
  ) {
    final before = night.before.centre, after = night.after.centre;
    // The step's middle cards: lifted onto the board, or kept here raised
    // where the window is too low (end_night_foot.dart).
    final raised = nightFootRaised(night);
    final lifted = {
      for (final p in night.current?.places ?? const <CardPlace>[])
        if (p is CenterPlace && !raised.contains(p.index)) p.index,
    };
    final asleep = night.current?.asleep ?? const <int>[];
    Widget turned(int i) {
      final size = sizes[i];
      final box = Offset.zero & size;
      Widget face(StoryFace f) =>
          _card(i, size, strip, f, paperAtNight(f), raised: raised.contains(i));
      Widget card = before[i] == after[i]
          ? face(after[i])
          : RevealTurn(
              driver: night.driver,
              value: night.moveTurn,
              backAt: box,
              back: face(before[i]),
              face: face(after[i]),
            );
      if (night.opening) {
        final role = roles[i];
        card = RevealTurn(
          driver: night.driver,
          value: night.dealTurn,
          backAt: box,
          back: _card(i, size, strip, (
            face: role,
            strip: role,
          ), BoardPaper.winner),
          face: card,
        );
      }
      return card;
    }

    return Semantics(
      label: EndCopy.middle.fill({
        'roles': after.map((f) => f.strip.displayName).join(EndCopy.listComma),
      }),
      excludeSemantics: true,
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: _middleApart,
        runSpacing: Space.xs,
        children: [
          for (var i = 0; i < roles.length; i++)
            if (lifted.contains(i))
              // Lifted onto the board under the one who acted, for the step
              // (`NightBoard`): its place here stands empty.
              SizedBox.fromSize(size: sizes[i])
            else
              SizedBox.fromSize(
                key: night.placeKey(CenterPlace(i)),
                size: sizes[i],
                child: AnimatedSlide(
                  offset: asleep.contains(i)
                      ? Offset(0, -_asleepUp / sizes[i].height)
                      : Offset.zero,
                  duration: night.cut ? Duration.zero : Motion.quick,
                  curve: Motion.curve,
                  child: turned(i),
                ),
              ),
        ],
      ),
    );
  }
}
