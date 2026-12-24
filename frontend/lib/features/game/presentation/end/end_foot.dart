import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/pending.dart' show RequestFailure;
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/paper_scrap.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_story.dart';
import '../../domain/night_timeline.dart';
import '../../domain/own_line.dart';

import 'end_marked_again.dart';
import 'end_night.dart';
import 'end_night_foot.dart';
import 'end_own_line.dart';
import 'end_reveal.dart';
import 'end_words.dart';

// The foot of the end board, on the cobbles, under the board's window: what
// the night did to this player's own card, on one line (`EndOwnLine`); "What
// happened" and the three cards nobody held on a row; then "Leave" and "Play
// again" on every phone, Play again the amber plaque (a guest's sets their
// mark, and once set lies as a tag of paper that clears it), a guest's with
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

  static double _topAir(double screenHeight) =>
      lerpDouble(Space.sm, Space.lgPlus, EndMetrics.tallness(screenHeight))!;

  /// How much taller the foot is for [own]: what the board's window gets
  /// back while the night plays on a board that scrolls.
  static double lineCost(OwnLine? own, double screenHeight) => own == null
      ? 0
      : Space.xxs + own.height + Space.xs - _topAir(screenHeight);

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
    final tall = EndMetrics.tallness(screenHeight);
    double air(double short, double tallAir) =>
        lerpDouble(short, tallAir, tall)!;
    // The line lies close under the lip: the board gives up no more for it.
    final top = own == null ? _topAir(screenHeight) : Space.xxs;
    final between = air(Space.sm, Space.md);
    final bottom =
        air(Space.sm, Space.lgPlus) + MediaQuery.paddingOf(context).bottom;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Positioned(
          left: 0,
          right: 0,
          top: -EndMetrics.lip,
          bottom: 0,
          child: BoardFoot(height: double.infinity),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(Space.sm, top, Space.sm, bottom),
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
                SizedBox(height: between),
              ],
              if (own != null) ...[
                // At night the line is away, and "Go on" lies in its place
                // where it has none beside the way back.
                Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    EndRead.own.part(
                      EndOwnLine(line: own, onTell: onWhatHappened),
                    ),
                    if (EndNightScope.read(context)?.keepsLine ?? false)
                      Positioned.fill(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: EndRead.foot.part(const NightCue()),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Space.xs),
              ],
              LayoutBuilder(
                builder: (context, box) =>
                    _rows(context, box.maxWidth, between),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// While the night plays the same scrap leads back to the result: as wide
  /// as the wider of its two labels, so nothing beside it moves.
  static double _wide(BuildContext context, Words day) => math.max(
    _scrapWidth(context, day),
    _scrapWidth(context, nightBackOf(day)),
  );

  /// "What happened" as it stands at the left of the middle cards, in [width];
  /// null: not there, but under them if at all.
  Words? _beside(BuildContext context, double width) {
    final room =
        width - Space.xs - _MiddleCards(roles: centre).widthIn(context);
    return [
      if (foot.whatHappened) ...[
        EndCopy.whatHappened,
        EndCopy.whatHappenedTwoLines,
      ],
    ].where((label) => _wide(context, label) <= room).firstOrNull;
  }

  /// Under the cards on a low phone, the slip stands beside it.
  bool _paired(BuildContext context) =>
      _slip() != null &&
      EndMetrics.lowPhone(
        screenHeight,
        MediaQuery.textScalerOf(context).scale(1),
      );

  Words _under(BuildContext context) =>
      _paired(context) ? EndCopy.whatHappenedTwoLines : EndCopy.whatHappened;

  /// On a page [page] across, "Go on" stands beside the way back: that scrap
  /// is under the middle cards, with room at its right. Elsewhere the foot
  /// keeps the room of the player's own line for it ([EndNight.keepsLine]).
  bool cueBeside(BuildContext context, double page) {
    final width = page - 2 * Space.sm;
    return foot.whatHappened &&
        _beside(context, width) == null &&
        _wide(context, _under(context)) +
                Space.sm +
                2 * Space.md +
                EndWords.of(
                  context,
                ).width(context.skin.typography.name, StoryCopy.goOn) <=
            width;
  }

  /// "What happened" and the middle cards, who starts the next game on its
  /// slip, then the buttons. "What happened" stands at the left of the cards
  /// when it fits there (on two lines if that makes it fit), else under them;
  /// there, on a low phone ([EndMetrics.lowPhone]), the slip stands beside it.
  Widget _rows(BuildContext context, double width, double between) {
    final cards = _MiddleCards(roles: centre);
    Widget scrap(Words label) => Transform.rotate(
      angle: _whatHappenedTurn,
      child: NightScrap(
        day: label,
        width: _wide(context, label),
        onTap: onWhatHappened,
      ),
    );
    final beside = _beside(context, width);
    final under = foot.whatHappened && beside == null;
    final slip = _slip();
    final paired = under && _paired(context);
    final night = EndNightScope.maybeOf(context);
    final cue = night != null && night.on && night.cue && !night.keepsLine;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EndRead.foot.part(
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (beside != null) ...[scrap(beside), const Spacer()],
              cards,
            ],
          ),
        ),
        if (under) ...[
          // Clear of the turned scrap's corners.
          const SizedBox(height: Space.md),
          EndRead.foot.part(
            Row(
              children: [
                scrap(_under(context)),
                if (paired) ...[
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Stack(
                      alignment: Alignment.centerRight,
                      children: [
                        // The slip gives its place, not its room, to "Go on".
                        Visibility.maintain(visible: !cue, child: slip!),
                        if (cue) const NightCue(),
                      ],
                    ),
                  ),
                ] else if (cue) ...[
                  const SizedBox(width: Space.sm),
                  const NightCue(),
                ],
              ],
            ),
          ),
        ],
        SizedBox(height: between),
        if (slip != null && !paired) ...[
          EndRead.foot.part(slip),
          SizedBox(height: between),
        ],
        EndRead.foot.part(foot.host ? _hostRow() : _guestRow()),
      ],
    );
  }

  /// "Leave" for the host's phone and this phone's alike: the table goes on
  /// without it.
  Widget _leave() => PaperScrap(
    label: EndCopy.leave,
    onTap: onLeave,
    pinned: false,
    sends: true,
    busy: busy == EndAct.leave,
  );

  /// "Leave", then "Play again" across the rest of the row: amber, and for a
  /// guest who has marked it, the tag of paper. While Leave is on its way it
  /// stays as it is (the screen takes no second request).
  Widget _row(Widget playAgain) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      _leave(),
      const SizedBox(width: Space.md),
      Expanded(child: playAgain),
    ],
  );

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
      marked
          ? MarkedAgain(onTap: mark)
          : PrimaryButton(
              label: EndCopy.playAgain,
              onPressed: mark,
              size: ButtonSize.large,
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
            .map(
              (line) => EndWords.of(context).width(skin.typography.name, line),
            )
            .fold(0.0, math.max) +
        2 * Space.md +
        skin.parts.pinSize;
  }
}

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
                  .map(
                    (r) => EndWords.of(context).width(type.tag, r.displayName),
                  )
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
    // where no lift leaves every name clear (end_night_foot.dart).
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
              // Lifted onto the board beside the one who acted, for the step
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
