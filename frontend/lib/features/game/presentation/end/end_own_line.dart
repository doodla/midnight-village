import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/feel/press.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/primitives/art_picture.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/primitives/swap_arrows.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../domain/end_reveal.dart';
import '../../domain/end_story.dart';
import '../../domain/game_outcome.dart';
import '../../domain/my_card.dart';
import '../../domain/own_line.dart';
import 'end_night.dart';
import 'end_reveal.dart';
import 'end_words.dart';

/// This phone's line, planned once for its width and its words.
class OwnLinePlan {
  (Object, OwnLine?)? _kept;

  /// The line of [viewerId] in [story], on a page [width] across; null while
  /// the results tell no night.
  OwnLine? of(
    BuildContext context, {
    required GameOutcome outcome,
    required EndStory? story,
    required int viewerId,
    required double width,
  }) {
    final words = EndWords.of(context);
    final key = (outcome, story, viewerId, width, words);
    if (_kept case (final kept, final line) when kept == key) return line;
    final type = words.type;
    final names = {for (final s in outcome.seats) s.id: s.name};
    final card = story == null ? null : myCardOf(story, viewerId);
    final line = card == null
        ? null
        : ownLineOf(
            card,
            viewerId: viewerId,
            names: (id) => names[id] ?? '',
            room: width - 2 * Space.sm,
            nameLine: words.line(type.name),
            roleLine: words.line(type.tag),
            least: math.max(words.least(type.name), words.least(type.tag)),
            measure: words.measure,
          );
    _kept = (key, line);
    return line;
  }
}

/// What the night did to this player's own card, on one line over the foot
/// (`ownLineOf`; docs/specs/frontend/end-board.md, section 3a): light words on
/// the stone, and small cards. No paper under it: paper there is a button's.
/// Its room is there from the first frame, and it comes in as the reveal ends,
/// so it never moves the board. While What happened plays it is put away: the
/// threads down to the middle cards cross its place.
class EndOwnLine extends StatelessWidget {
  const EndOwnLine({super.key, required this.line, required this.onTell});

  final OwnLine line;

  /// A tap on the folded line: What happened, which tells its swaps. A finger's
  /// only once the night has lifted ([EndNight.lifting]).
  final VoidCallback onTell;

  @override
  Widget build(BuildContext context) {
    final driver = EndRevealScope.maybeOf(context);
    final night = EndNightScope.maybeOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final takes =
        line.kind == OwnLineKind.folded &&
        driver == null &&
        !(night?.on ?? false);
    // The line's words, all of them at its one share.
    final words = MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scaler.scale(1) * line.share)),
      child: Builder(builder: _words),
    );
    final piece = Semantics(
      container: true,
      label: line.spoken,
      // Pressed by a screen reader too, and no button there either.
      onTap: takes ? onTell : null,
      excludeSemantics: true,
      child: words,
    );
    final shown = NightHides(
      child: driver == null
          ? piece
          : revealFade(driver, RevealBeat.grow, piece),
    );
    if (line.kind != OwnLineKind.folded) return shown;
    // Outside what hides it, which lets no touch through.
    return ValueListenableBuilder(
      valueListenable: night?.lifting ?? const AlwaysStoppedAnimation(false),
      builder: (context, lifting, shown) {
        final touch = takes && !lifting;
        return Pressable(
          enabled: touch,
          builder: (context, press, child) =>
              PressFade(press: press, to: context.skin.dimmed, child: child),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: touch ? onTell : null,
            child: shown,
          ),
        );
      },
      child: shown,
    );
  }

  Widget _words(BuildContext context) => SizedBox(
    width: line.width,
    height: line.height,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: OwnLineMetrics.down),
      child: Row(children: _parts(context)),
    ),
  );

  List<Widget> _parts(BuildContext context) {
    final skin = context.skin;
    final type = skin.typography;
    final ink = context.ground.text;
    const air = SizedBox(width: OwnLineMetrics.air);
    const tie = SizedBox(width: OwnLineMetrics.tie);
    const apart = SizedBox(width: OwnLineMetrics.apart);
    Widget words(String text, {bool small = false}) => Text(
      text,
      style: (small ? type.tag : type.name).copyWith(color: ink),
      maxLines: 1,
      softWrap: false,
    );
    Widget name(OwnName name, {String? under}) => SizedBox(
      width: name.width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in [...name.lines, ?under]) words(l, small: name.small),
        ],
      ),
    );
    Widget face(RoleId role, {required bool dealt}) => Container(
      width: OwnLineMetrics.face.width,
      height: OwnLineMetrics.face.height,
      padding: const EdgeInsets.all(OwnLineMetrics.edge),
      decoration: BoxDecoration(
        color: dealt ? skin.parts.loserPaper : skin.parts.winnerPaper,
        borderRadius: BorderRadius.circular(skin.shape.radiusTiny),
      ),
      child: ArtPicture(context.roleArt(role), focus: BoardCard.portraitFocus),
    );
    Widget card(OwnCard c, {required bool held}) => BoardCard(
      role: c.face.face,
      strip: c.face.strip.displayName,
      paper: held ? BoardPaper.winner : BoardPaper.loser,
      size: c.size,
      portraitWidth: OwnLineMetrics.portrait,
      rect: Offset.zero & c.size,
      stripHeight: c.strip,
    );
    return switch (line.kind) {
      OwnLineKind.stayed => [
        words(EndCopy.cardStayed),
        air,
        card(line.held!, held: true),
      ],
      OwnLineKind.folded => [
        words(NightCopy.you),
        air,
        card(line.dealt!, held: false),
        apart,
        words(EndCopy.now),
        air,
        card(line.held!, held: true),
        apart,
        words(line.count!),
      ],
      OwnLineKind.swap => [
        if (line.doer case final by?) ...[
          if (line.doerFaced) ...[face(line.role!, dealt: false), tie],
          name(by, under: line.swapped ? EndCopy.swapped : null),
          if (line.other != null) apart,
        ],
        if (line.other case final other?) name(other),
        air,
        CustomPaint(size: OwnLineMetrics.arrows, painter: SwapArrows(ink)),
        air,
        if (line.faced) ...[face(line.dealt!.face.face, dealt: true), tie],
        words(EndCopy.youNow),
        air,
        card(line.held!, held: true),
      ],
    };
  }
}
