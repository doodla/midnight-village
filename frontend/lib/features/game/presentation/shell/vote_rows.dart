import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/layout/set_words.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/player_row.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/vote_slip.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/teach/cue_wave.dart';
import '../../domain/game_me.dart';

/// The vote's slips ([VoteSlip]: every player but this phone's own, then
/// [VoteSlip.noOne] last), sized to the room they are given: [PlayerRowSize.grand]
/// or [PlayerRowSize.large] with [Space.md] between when every row fits,
/// else [PlayerRowSize.compact] with [Space.sm], else the compact rows
/// scrolling ([FadingScroll]). Each row's height is measured from its name at
/// the text size (a name wraps to two lines before it is set smaller). A
/// lifted row keeps its place in the column, so the gaps stay even. No one
/// stands [overNoOne] further off: a choice, not one more friend.
///
/// What room is left is shared between the rows by one rule: a row grows by
/// at most [maxStretch] of its size's height and never past [maxRowHeight];
/// what is still left widens each gap between rows by as much as a share of
/// it above, between and below the rows, at most doubling the gap; the rest
/// stays above and below the rows, which stand in the middle of it, so two
/// rows are never two slabs and the board's foot is never empty.
class VoteRows extends StatefulWidget {
  const VoteRows({
    super.key,
    required this.seats,
    required this.pick,
    required this.sealed,
    this.sent,
    required this.nudge,
    required this.onPick,
    this.practice = const {},
    this.states = const {},
    this.accepts = defaultAccepts,
    this.onFits,
    this.noOneDetail,
    this.headTakes = 0,
    this.onHeadCosts,
  });

  /// Every tap is taken (a view with no one to decline it).
  static bool defaultAccepts() => true;

  final List<NightSeat> seats;

  /// The practice players among [seats], tagged "Practice".
  final Set<int> practice;

  /// Where each of [seats] is in the vote, by id: the hourglass or "Left" at
  /// the row's end. A row is laid out the same in every state.
  final Map<int, TagState> states;

  /// The row lifted as picked.
  final VoteChoice? pick;

  /// The row of the vote the server has: red, with the seal.
  final VoteChoice? sealed;

  /// The row a vote on its way is put on: the board's one seal is there until
  /// the answer.
  final VoteChoice? sent;
  final bool nudge;

  /// A row tapped that is not [pick]. Every row stays a button.
  final ValueChanged<VoteChoice> onPick;

  /// Whether a tap would be taken now; a declined tap ticks nothing.
  final bool Function() accepts;

  /// Told after each layout whether every row is in view with no scroll: who
  /// asks may have forgotten the answer while the room stayed the same (a very
  /// short phone's board keeps its least height).
  final ValueChanged<bool>? onFits;

  /// The line on No one. It is there only where it costs the names nothing:
  /// not their size, nor their all being in view.
  final String? noOneDetail;

  /// What a line in the screen's head takes of the rows' room now, and who is
  /// told after a layout that it costs them something: their all being in
  /// view, [noOneDetail], or a size above the smallest.
  final double headTakes;
  final VoidCallback? onHeadCosts;

  /// Every size, tallest first, with the gap it is set at.
  static const sizes = [
    (PlayerRowSize.grand, Space.md),
    (PlayerRowSize.large, Space.md),
    (PlayerRowSize.compact, Space.sm),
  ];

  /// How many names have been measured, ever (a test reads it: the screen's
  /// timer must not make the rows measure their names again).
  @visibleForTesting
  static var measured = 0;

  /// The height [seats] and the No one row take at [size] with [gap]
  /// between, [width] wide.
  static double heightOf(
    BuildContext context,
    List<NightSeat> seats,
    PlayerRowSize size,
    double gap,
    double width, {
    Set<int> practice = const {},
    double stretch = 0,
    String? noOneDetail,
  }) {
    final skin = context.skin;
    final scaler = MediaQuery.textScalerOf(context);
    final style = size.nameStyle(skin.typography);
    double nameRoom({bool practice = false}) =>
        width -
        Space.sm -
        size.token.size -
        size.gap -
        VoteSlip.signRoomOf(context, size, practice: practice) -
        size.endPadding;
    final forName = nameRoom();
    final forPractice = nameRoom(practice: true);
    var total = 0.0;
    final names = [
      for (final seat in seats)
        // A practice player's tag sits on the name's line: measured as one
        // more word in the name's face (wider than the tag's own).
        practice.contains(seat.id)
            ? ('${seat.name} ${TableCopy.practice}', forPractice)
            : (seat.name, forName),
      (VoteCopy.noOne, forName),
    ];
    for (final (name, room) in names) {
      measured++;
      final set = SetWords(
        TextSpan(text: name, style: style),
        direction: TextDirection.ltr,
        scaler: scaler,
        maxLines: 2,
      ).sizeIn(math.max(1, room));
      var words = set.height;
      if (noOneDetail != null && identical(name, VoteCopy.noOne)) {
        words += SetWords(
          TextSpan(text: noOneDetail, style: VoteSlip.detailStyle(context)),
          direction: TextDirection.ltr,
          scaler: scaler,
        ).sizeIn(math.max(1, forPractice)).height;
      }
      final content = math.max(size.token.size, words);
      total += math.max(size.height + stretch, content + 2 * Space.xxs) + _lift;
    }
    return total + (gap - _lift) * math.max(0, names.length - 1) + overNoOne;
  }

  /// The room each row keeps above it for the lift, lifted or not, so the
  /// gaps between the papers stay even; it is taken out of the gap, so the
  /// papers are still [sizes]' gap apart.
  static const _lift = Space.xs;

  /// The air above No one, over the gap between two players.
  static const overNoOne = Space.sm;

  /// The most a row grows to fill the room, as a share of its own size's
  /// height.
  static const maxStretch = 0.3;

  /// The tallest a row is made to stand: [PlayerRowSize.grand] 88 and a
  /// little.
  static const maxRowHeight = 96.0;

  @override
  State<VoteRows> createState() => _VoteRowsState();
}

/// How [VoteRows] lays its rows out.
typedef _Layout = ({
  PlayerRowSize size,
  double gap,
  bool fits,
  double stretch,
  double spread,
  bool detail,
});

class _VoteRowsState extends State<VoteRows> {
  /// The board's edge, kept inside the scroll: a picked slip slides into
  /// it, and a scroll cuts what hangs past its own box.
  static const _inset = EdgeInsets.all(Space.md);

  /// What [_layout] was measured for: the names (and who is practice), the
  /// room and the text scale. The screen rebuilds every second for its
  /// timer; the names are measured again only when one of these changes.
  (List<String>, Set<int>, Size, TextScaler, String?, double)? _measured;
  late _Layout _layout;
  var _headCosts = false;

  _Layout _layoutFor(BuildContext context, Size room) {
    final seats = widget.seats;
    final practice = widget.practice;
    final key = (
      [for (final seat in seats) seat.name],
      {...practice},
      room,
      MediaQuery.textScalerOf(context),
      widget.noOneDetail,
      widget.headTakes,
    );
    final last = _measured;
    if (last != null &&
        listEquals(last.$1, key.$1) &&
        setEquals(last.$2, key.$2) &&
        last.$3 == key.$3 &&
        last.$4 == key.$4 &&
        last.$5 == key.$5 &&
        last.$6 == key.$6) {
      return _layout;
    }
    _measured = key;
    _layout = _solve(context, room);
    _headCosts = false;
    if (widget.headTakes > 0) {
      final free = _solve(
        context,
        Size(room.width, room.height + widget.headTakes),
      );
      _headCosts =
          !_layout.fits ||
          (_layout.size == VoteRows.sizes.last.$1 &&
              free.size != _layout.size) ||
          _layout.detail != free.detail;
    }
    return _layout;
  }

  _Layout _solve(BuildContext context, Size room) {
    final seats = widget.seats;
    String? detail;
    double height(PlayerRowSize size, double gap, [double stretch = 0]) =>
        VoteRows.heightOf(
          context,
          seats,
          size,
          gap,
          room.width,
          practice: widget.practice,
          stretch: stretch,
          noOneDetail: detail,
        );
    final (size, gap) = VoteRows.sizes.firstWhere(
      (s) => height(s.$1, s.$2) <= room.height,
      orElse: () => VoteRows.sizes.last,
    );
    final fits = height(size, gap) <= room.height;
    if (fits) {
      detail = widget.noOneDetail;
      if (height(size, gap) > room.height) detail = null;
    }
    // What the room still holds is shared out between the rows, so a table
    // of few fills the screen instead of leaving the foot empty.
    final spare = room.height - height(size, gap);
    final rows = seats.length + 1;
    var stretch = !fits
        ? 0.0
        : math.max(
            0.0,
            math.min(
              spare / rows,
              math.min(
                size.height * VoteRows.maxStretch,
                VoteRows.maxRowHeight - size.height,
              ),
            ),
          );
    // A row whose name wraps is already taller than its size: take back
    // what that leaves too little room for.
    while (stretch > 0 && height(size, gap, stretch) > room.height) {
      stretch = math.max(0, stretch - 2);
    }
    final rest = math.max(0.0, room.height - height(size, gap, stretch));
    final spread = fits && rows > 1 ? math.min(rest / (rows + 1), gap) : 0.0;
    return (
      size: size,
      gap: gap,
      fits: fits,
      stretch: stretch,
      spread: spread,
      detail: detail != null,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final (:size, :gap, :fits, :stretch, :spread, :detail) = _layoutFor(
        context,
        _inset.deflateSize(room.biggest),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // The head's line goes first: what does not fit under it may fit then.
        if (widget.onHeadCosts case final costs? when _headCosts) {
          costs();
        } else {
          widget.onFits?.call(_layout.fits);
        }
      });
      final rows = Padding(
        padding: _inset,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap - VoteRows._lift + spread,
          children: [
            for (final (i, seat) in widget.seats.indexed)
              CueWave(
                play: widget.nudge,
                index: i,
                distance: CueWave.rowNudge,
                child: _row(context, i, seat, size, stretch),
              ),
            CueWave(
              play: widget.nudge,
              index: widget.seats.length,
              distance: CueWave.rowNudge,
              child: _row(
                context,
                widget.seats.length,
                null,
                size,
                stretch,
                detail: detail,
              ),
            ),
          ],
        ),
      );
      return Align(
        alignment: fits ? Alignment.center : Alignment.topCenter,
        child: fits ? rows : FadingScroll(child: rows),
      );
    },
  );

  Widget _row(
    BuildContext context,
    int index,
    NightSeat? seat,
    PlayerRowSize size,
    double stretch, {
    bool detail = false,
  }) {
    final choice = seat == null ? VoteChoice.noOne : VoteChoice.player(seat.id);
    final picked = choice == widget.pick;
    final sealed = choice == widget.sealed;
    final stamped = choice == (widget.sent ?? widget.sealed);
    // The picked slip stays a button (it reads as selected); a tap on it
    // changes nothing. A tick each time the pick moves; none for a tap the
    // phone declines.
    final onTap = picked
        ? () {}
        : () {
            if (widget.accepts()) Haptics.tick(context);
            widget.onPick(choice);
          };
    final row = seat == null
        ? VoteSlip.noOne(
            size: size,
            detail: detail ? widget.noOneDetail : null,
            stretch: stretch,
            picked: picked,
            sealed: sealed,
            stamped: stamped,
            onTap: onTap,
          )
        : VoteSlip(
            token: seat.token,
            name: seat.name,
            size: size,
            stretch: stretch,
            practice: widget.practice.contains(seat.id),
            state: widget.states[seat.id] ?? TagState.plain,
            picked: picked,
            sealed: sealed,
            stamped: stamped,
            onTap: onTap,
          );
    // The room a lift needs sits above every row (lifted or not), so the
    // gaps stay even and a pick rises into it ([PlayerRow] moves the paper).
    return Padding(
      padding: EdgeInsets.only(
        top: VoteRows._lift + (seat == null ? VoteRows.overNoOne : 0),
      ),
      child: ChangePart(name: ScreenPart.row(index), child: row),
    );
  }
}
