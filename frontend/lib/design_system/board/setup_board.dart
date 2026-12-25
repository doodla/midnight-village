import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/art_picture.dart';
import '../primitives/finger_hold.dart';
import '../primitives/fit_line.dart';
import '../primitives/paper_scrap.dart';
import '../primitives/role_card.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'board_said.dart';
import 'board_stage.dart';

import 'lobby_paper.dart';

part 'setup_roles.dart';
part 'setup_steps.dart';

/// A role on the page: how many are in, of how many at most.
typedef SetupRole = ({RoleId role, int count, int most});

/// Reads a role: its sheet, opened from under the page.
typedef ReadRole = void Function(BuildContext context, RoleId role);

/// Tonight's game on the painted board: the blue paper taken down from the
/// table and held close, the board dark behind it. Its two sides are the roles
/// and the times; over them hangs how many cards there are, and for how many.
///
/// Everything is on the page at once. At large text the roles are three to a
/// row and scroll; then half a row shows that there is more.
class SetupBoard extends StatefulWidget {
  const SetupBoard({
    super.key,
    this.title,
    required this.cards,
    required this.players,
    this.sets = const [],
    this.set,
    this.onSet,
    required this.roles,
    this.onRole,
    required this.onLongPress,
    required this.counts,
    required this.times,
    this.lacks = 0,
    this.notice,
    required this.foot,
    this.startsAtTimes = false,
  });

  /// The set's name, where [sets] are not offered (a guest).
  final Words? title;
  final Words cards;
  final Words players;

  final List<String> sets;
  final int? set;
  final ValueChanged<int>? onSet;

  /// Every role, in the deck's order.
  final List<SetupRole> roles;

  /// A tap puts one more in, and past the most takes them out; null: a tap
  /// reads the card, as a hold does.
  final ValueChanged<RoleId>? onRole;
  final ReadRole onLongPress;

  /// Under the roles: the players, and the practice players.
  final List<SetupStep> counts;
  final List<SetupStep> times;

  /// How many cards are missing (over 0) or too many (under 0): the ones
  /// [SetupBoardState.point] lights.
  final int lacks;
  final BoardSaid? notice;
  final Widget foot;
  final bool startsAtTimes;

  @override
  State<SetupBoard> createState() => SetupBoardState();
}

class SetupBoardState extends State<SetupBoard>
    with SingleTickerProviderStateMixin {
  late var _times = widget.startsAtTimes;
  late final _point = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  /// Lights once the cards that can go in, or those that can come out.
  void point() {
    if (_times) setState(() => _times = false);
    unawaited(_point.forward(from: 0));
  }

  @override
  void dispose() {
    _point.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BoardStage(foot: widget.foot, layer: _layer);

  Widget _layer(BuildContext context, Size size, double foot) {
    final big = size.height > 720;
    final guest = widget.onRole == null;
    final text = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);
    final large = text > 1.1;
    final bar = MediaQuery.paddingOf(context).top;
    const side = Space.sm;
    final bottom = size.height - foot - (big ? 2 : 1);
    final tab = (big ? 58.0 : 46.0) * (large ? 1.25 : 1);
    // What went wrong hangs over the page. The room for "Try again" is there
    // from the start, so nothing moves for it; a longer word makes its own.
    final said = widget.notice;
    final over = said == null || said.beside
        ? PaperScrap.touchHeight
        : BoardSaid.heightFor(text, big: big);
    final highest = bar + tab + over + Space.xs;
    final tall = guest ? 396.0 : (big ? 548.0 : double.infinity);
    final top = large
        ? math.max(highest, big ? 198.0 : 0.0)
        : math.max(highest, bottom - tall);
    final sheet = Rect.fromLTRB(side, top, size.width - side, bottom);
    final tabWide = (big ? 86.0 : 76.0) * (large ? 1.15 : 1);
    final tabs = sheet.top - tab - (big ? 6 : 3);
    Widget paper(Rect rect, Widget child) =>
        Positioned.fromRect(rect: rect, child: child);
    Widget turn(Words label, double left, {required bool times}) {
      final open = _times == times;
      return paper(
        Rect.fromLTRB(
          left,
          tabs,
          left + tabWide,
          open ? sheet.top + (big ? 10 : 8) : sheet.top,
        ),
        _Tab(
          label: label,
          open: open,
          big: big,
          onTap: () => setState(() => _times = times),
        ),
      );
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0x99000000))),
          paper(sheet, const PaperSheet(LobbyPaper.navy, child: SizedBox())),
          turn(DeckCopy.roles, sheet.right - 2 * tabWide - 8, times: false),
          turn(DeckCopy.times, sheet.right - tabWide, times: true),
          paper(
            Rect.fromLTRB(
              sheet.left,
              tabs,
              sheet.right - 2 * tabWide - 16,
              tabs + tab,
            ),
            _Held(
              title: widget.title ?? widget.cards,
              line: widget.title == null
                  ? widget.players
                  : '${widget.cards} · ${widget.players}',
              big: big,
            ),
          ),
          paper(
            sheet,
            GroundScope(
              ground: GroundKind.night,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  _times ? Space.md : Space.sm,
                  big ? Space.md : Space.xs,
                  _times ? Space.md : Space.sm,
                  big ? Space.sm : Space.xs,
                ),
                child: _times ? _timesSide(big, large) : _rolesSide(big, large),
              ),
            ),
          ),
          ?widget.notice?.over(
            left: sheet.left,
            right: sheet.right,
            papers: tabs,
            screen: size.width,
            text: text,
            big: big,
          ),
        ],
      ),
    );
  }

  Widget _rolesSide(bool big, bool large) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.sets.isNotEmpty) ...[
        _Sets(
          labels: widget.sets,
          selected: widget.set,
          onTap: widget.onSet,
          big: big,
        ),
        SizedBox(height: big ? Space.sm : Space.xxs),
      ],
      Expanded(
        child: _Roles(
          roles: widget.roles,
          columns: large ? 3 : 4,
          big: big,
          onRole: widget.onRole,
          onLongPress: widget.onLongPress,
          point: _point,
          pointsOut: widget.lacks < 0,
        ),
      ),
      if (widget.counts.isNotEmpty) ...[
        SizedBox(height: big ? Space.sm : Space.xxs),
        for (final step in widget.counts)
          SizedBox(
            height: Sizes.finger,
            child: _StepRow(step, big: big, widest: _widest(widget.counts)),
          ),
      ],
    ],
  );

  /// Every length on the page; at large text in its own size, and scrolled.
  Widget _timesSide(bool big, bool large) => LayoutBuilder(
    builder: (context, room) {
      final widest = _widest(widget.times);
      final fit = _StepRow.fitting(
        context,
        widget.times,
        widest: widest,
        room: room.maxWidth,
        big: big,
        byWord: large,
      );
      if (large) {
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Space.md,
            children: [
              for (final step in widget.times)
                _StepRow(step, big: big, widest: widest, fit: fit, lines: 2),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final step in widget.times)
            Expanded(
              child: _StepRow(step, big: big, widest: widest, fit: fit),
            ),
        ],
      );
    },
  );

  static String _widest(List<SetupStep> steps) => steps
      .map((step) => step.widest)
      .reduce((a, b) => b.length > a.length ? b : a);
}

/// How many cards there are, on the paper over the page.
class _Held extends StatelessWidget {
  const _Held({required this.title, required this.line, required this.big});

  final String title;
  final String line;
  final bool big;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: PaperSheet(
      LobbyPaper.bone,
      child: Builder(
        builder: (context) {
          final type = context.skin.typography;
          final ink = context.ground.text;
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: big ? Space.lg : Space.md,
              vertical: Space.xxs,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: FitLine(
                    title,
                    alignment: AlignmentDirectional.centerStart,
                    style: type.name.copyWith(
                      color: ink,
                      fontSize: big ? 22 : 18,
                      height: 1.05,
                    ),
                  ),
                ),
                FitLine(
                  line,
                  alignment: AlignmentDirectional.centerStart,
                  style: type.bodyStrong.copyWith(
                    color: ink,
                    fontSize: big ? 15 : 14,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// One of the page's two sides: the open one is part of the blue paper.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.open,
    required this.big,
    required this.onTap,
  });

  final Words label;
  final bool open;
  final bool big;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _PaperButton(
    label: label,
    selected: open,
    onTap: onTap,
    paper: open ? LobbyPaper.navy : LobbyPaper.dusk,
    runsOn: open ? 24 : 0,
    under: open ? 0 : (big ? 9 : 6),
    style: context.skin.typography.name.copyWith(
      fontSize: big ? 20 : 17.5,
      height: 1,
    ),
  );
}

/// Cuts a paper off at its lower side alone.
class _RunsOn extends CustomClipper<Rect> {
  const _RunsOn();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-40, -40, size.width + 40, size.height);

  @override
  bool shouldReclip(_RunsOn old) => false;
}

/// The sets of cards to choose from.
class _Sets extends StatelessWidget {
  const _Sets({
    required this.labels,
    required this.selected,
    required this.onTap,
    required this.big,
  });

  final List<String> labels;
  final int? selected;
  final ValueChanged<int>? onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: Sizes.finger,
    child: Row(
      spacing: Space.xs,
      children: [
        for (final (i, label) in labels.indexed)
          Expanded(
            child: _PaperButton(
              label: label,
              selected: i == selected,
              onTap: () => onTap?.call(i),
              paper: i == selected ? LobbyPaper.bone : LobbyPaper.dusk,
              inset: big ? 3 : 7,
              style: context.skin.typography.bodyStrong.copyWith(
                fontSize: big ? 17 : 15,
                height: 1,
              ),
            ),
          ),
      ],
    ),
  );
}

/// A word on its own paper that is one of a few: tapped, it is the one.
class _PaperButton extends StatelessWidget {
  const _PaperButton({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.paper,
    required this.style,
    this.inset = 0,
    this.under = 0,
    this.runsOn = 0,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final LobbyPaper paper;
  final TextStyle style;

  /// How much higher than its paper the finger's room is, above and below.
  final double inset;

  /// The same, below alone.
  final double under;

  /// How far its paper runs on, unseen, under what it is part of.
  final double runsOn;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: selected,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      builder: (context, press, child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: PressSink(press: press, by: PressSink.dip, child: child!),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: inset, bottom: inset + under),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRect(
                clipper: const _RunsOn(),
                clipBehavior: runsOn == 0 ? Clip.none : Clip.hardEdge,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      bottom: -runsOn,
                      child: PaperSheet(paper, child: const SizedBox()),
                    ),
                  ],
                ),
              ),
            ),
            GroundScope(
              ground: paper == LobbyPaper.bone
                  ? GroundKind.paper
                  : GroundKind.night,
              child: Builder(
                builder: (context) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                  child: Center(
                    child: FitLine(
                      label,
                      style: style.copyWith(color: context.ground.text),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
