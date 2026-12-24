import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/game_result.dart';
import '../../../design_system/models/role.dart';
import '../../../design_system/skin/end_art.dart' show EndArt;
import 'end_banner.dart';
import 'end_board_cards.dart';
import 'end_board_head.dart';
import 'end_board_marks.dart';
import 'end_board_metrics.dart';
import 'end_board_open.dart';
import 'end_board_rows.dart';
import 'end_board_slip.dart';
import 'end_story.dart';
import 'game_outcome.dart';
import 'my_card.dart';
import 'outcome_view.dart';

export 'end_board_cards.dart';
export 'end_board_head.dart';

part 'end_board_pinned.dart';

// The end board's layout (docs/specs/frontend/end-board.md, section 3), pure:
// from the results body, who "you" are, the size of the screen and the words
// measured at the phone's text size, to where every card, tag, ribbon and seal
// lies, in the board's own coordinates (0,0 is its top left). Computed once:
// night faces, hidden tags and the reveal never move a card. Nothing here
// draws; `presentation/end/` does, from this plan.
//
// What it decides: the order (living winners, living losers, the dead, and
// No one's piece when a vote went to no one: in the hanged card's place when
// nobody hanged, else last), rows
// of two, a name too long for its slot alone on its row, sizes (a winner's
// portrait 90, a loser's 64; with five players or fewer each row grows up to
// 1.3 times while it keeps its cards and the board still fits; never
// smaller), the air above and below each row (a small group stands centred),
// the seeded tilt and how far it really leans, where each vote tag hangs (in
// two columns past three, when two fit), the Hunter's picks, the centre cards,
// whether the board scrolls (and then, opened at its top, that a card is cut
// by the bottom edge) and where it stands scrolled when it opens (the hanged
// in view).

/// The board for [viewerId] of [outcome] on a screen of [screen], its frame
/// beginning [boardTop] down the screen and its window [viewHeight] tall (to
/// the foot's top). [measure] sets a text at this phone's size; [nameLine],
/// [roleLine] and [wordLine] are how tall a line of a name, of a role and of
/// a card's stamp are at it; [wordLeast], how much smaller a stamp may be set
/// (the reading floor over this phone's text size).
EndBoardPlan planEndBoard({
  required GameOutcome outcome,
  required int viewerId,
  required bool isHost,
  required String? hostName,
  required Size screen,
  required double boardTop,
  required double viewHeight,
  required EndMeasure measure,
  double nameLine = 17.6,
  double roleLine = 14.4,
  double wordLine = 14.4,
  double wordLeast = 1,
}) {
  Size stampOf(String w) => Size(
    EndMetrics.stampAcross + measure(EndText.word, w),
    wordLine + EndMetrics.stampDown,
  );
  // Every card keeps room for its stamp, the wider of its two words; your own
  // card can only be marked (a player who has left sees no board).
  final again = stampOf(EndCopy.againTag);
  final left = stampOf(EndCopy.leftTag);
  final word = again.width >= left.width ? again : left;
  final seats = endSeatsOf(outcome);
  // What happened replays the night on these cards, in these seats: each card
  // is wide enough for every role it shows through the night.
  final story = endStoryOf(outcome);
  final names = {for (final s in seats) s.seat.id: s.seat.name};
  final boardWidth = screen.width - EndMetrics.boardMargin;
  final head = story == null || !names.containsKey(viewerId)
      ? null
      : endHeadOf(
          myCardOf(story, viewerId),
          names: (id) => names[id] ?? '',
          boardWidth: boardWidth,
          nameLine: nameLine,
          roleLine: roleLine,
          measure: measure,
        );
  final banner = endBannerOf(outcome, viewerId);
  final deaths = deathsOf(seats);
  final nobody = deaths.nobody;
  final view = math.max(0.0, viewHeight);
  final tagHeight = EndMetrics.tagHeightFor(nameLine);
  final slot = (boardWidth - 2 * EndMetrics.insetX) / 2 - 2 * EndMetrics.clear;

  // The order: living winners, living losers, then the dead.
  final living = [
    for (final s in seats)
      if (!s.died && s.won) s,
    for (final s in seats)
      if (!s.died && !s.won) s,
  ];
  // No one (null in the order) is a piece only when a vote went to no one.
  final noOneVoters = [
    for (final s in seats)
      if (s.votedNoOne) s,
  ];
  final noOne = noOneVoters.isNotEmpty;
  final dead = <EndSeat?>[...deaths.all, if (noOne && nobody) null];
  // A single living card joins the dead in the last row, the dead on the left.
  if (living.length.isOdd && dead.isNotEmpty) dead.add(living.removeLast());
  final firstDead = living.length;
  final order = <EndSeat?>[...living, ...dead, if (noOne && !nobody) null];
  int idOf(EndSeat? s) => s?.seat.id ?? EndCard.noOneId;

  // Who each Hunter took: the vote's dead Hunter whose vote was for them.
  final hunters = <(EndSeat, EndSeat)>[
    for (final chosen in deaths.chosen)
      for (final hunter in deaths.voted.where(
        (s) => s.plays == RoleId.hunter && s.votedFor == chosen.seat.id,
      ))
        (hunter, chosen),
  ];

  Iterable<EndSeat> votersOf(EndSeat? s) =>
      s == null ? noOneVoters : seats.where((v) => v.votedFor == s.seat.id);
  bool tagged(EndSeat? s) =>
      s == null || nobody || s.diedBy == EliminationReason.vote;

  // A card with more than three tags beside one with none hangs its strand
  // across the whole row (set once the rows are known), unless the other is
  // the Hunter's pick. How hard the board works to fit is the fit (`EndFit`).
  // The most columns each wide strand takes.
  final wide = <int, int>{};
  SizedCard sized(int index, double growth, EndFit fit) {
    final s = order[index];
    final isWide = wide.containsKey(index);
    return sizeCard(
      id: idOf(s),
      pw:
          (s?.won ?? false
              ? EndMetrics.winnerPortrait
              : EndMetrics.loserPortrait) *
          growth,
      name: s?.seat.name ?? VoteCopy.noOne,
      stripWords: [
        if (s != null) ...[
          _roleWords(_heldFace(s).strip),
          if (s.moved) _roleWords(s.dealt),
          if (story != null)
            for (final faces in [
              story.dealt,
              ...story.steps.map((t) => t.after),
            ])
              if (faces.players[s.seat.id] case final f?) _roleWords(f.strip),
        ],
      ],
      tagNames: tagged(s) ? [for (final v in votersOf(s)) v.seat.name] : [],
      dealt: s?.moved ?? false,
      you: s != null && s.seat.id == viewerId,
      hanged: s?.died ?? false,
      maxWidth: boardWidth - 2 * EndMetrics.insetX - 2 * EndMetrics.clear,
      header: EndMetrics.headerFor(nameLine),
      tagHeight: tagHeight,
      angle: EndMetrics.angleOf(idOf(s), hanged: s?.died ?? false),
      slot: isWide ? slot * 2 + 2 * EndMetrics.clear : slot,
      wideStrand: isWide,
      across: fit.across,
      mostColumns: wide[index] ?? EndMetrics.mostTagColumns,
      measure: measure,
      stamp: word,
      marked: again,
      least: wordLeast,
    );
  }

  List<SizedCard> sizedAll(List<double> growths, EndFit fit) => [
    for (var i = 0; i < order.length; i++) sized(i, growths[i], fit),
  ];

  // Sizes are fixed; with five or fewer each row grows as far as its own room
  // lets it (the first stops at the lantern), then all of them less until the
  // board fits its window. Never smaller.
  final headDown = head?.bottom ?? 0.0;
  _Laid layout(EndFit fit) {
    wide.clear();
    final growths = List.filled(order.length, 1.0);
    var cards = sizedAll(growths, fit);
    final rows = packRows(cards, boardWidth, firstDead);
    for (final row in rows.rows) {
      // A card alone on its row has the row's width for its strand.
      if (row.length == 1 && cards[row.first].tagNames.length > fit.across) {
        wide[row.first] = EndMetrics.mostTagColumns;
      }
      if (row.length != 2) continue;
      final [a, b] = row;
      // Beside the Hunter's pick only when the board must close up: the slip
      // then hangs between the two cards, where it costs no height.
      final pick = row.any(
        (i) => order[i]?.diedBy == EliminationReason.hunterChain,
      );
      if (pick && !fit.besidePick) continue;
      const most = EndMetrics.mostTagColumns;
      final many = cards[a].tagNames.length > fit.across;
      final manyB = cards[b].tagNames.length > fit.across;
      if (many && cards[b].tagNames.isEmpty) wide[a] = most;
      if (manyB && cards[a].tagNames.isEmpty) wide[b] = most;
    }
    if (wide.isNotEmpty) cards = sizedAll(growths, fit);
    if (seats.length <= EndMetrics.growsUpTo) {
      final most = List.filled(order.length, 1.0);
      for (final row in rows.rows) {
        for (
          var g = EndMetrics.mostGrowth;
          g > 1 + 1e-9;
          g -= EndMetrics.growthStep
        ) {
          final trial = [...most];
          for (final i in row) {
            trial[i] = g;
          }
          final c = sizedAll(trial, fit);
          if (_sameRows(packRows(c, boardWidth, firstDead).rows, rows.rows)) {
            for (final i in row) {
              most[i] = g;
            }
            break;
          }
        }
      }
      for (var k = 1.0; k > 1e-9; k -= 0.05) {
        final trial = [for (final g in most) 1 + (g - 1) * k];
        final c = sizedAll(trial, fit);
        if (rowTopsOf(
              rows,
              c,
              boardWidth,
              fit: fit,
              head: headDown,
            ).contentHeight <=
            view) {
          growths.setAll(0, trial);
          cards = c;
          break;
        }
      }
    }
    final slides = <int, double>{};
    final tops = rowTopsOf(
      rows,
      cards,
      boardWidth,
      fit: fit,
      slides: slides,
      head: headDown,
    );
    return (
      cards: cards,
      rows: rows,
      tops: tops,
      growths: growths,
      slides: slides,
    );
  }

  // The board laid at [fit], every card placed and what hangs on it; [cut],
  // the bottom edge cutting a card when it opens at its top.
  EndBoardPlan place(
    EndFit fit,
    List<EndBoardPlan> refused, {
    bool cut = true,
  }) {
    final (:cards, :rows, tops: rowTops, :growths, :slides) = layout(fit);

    final scrolls = rowTops.contentHeight > view + 0.01;
    final tops = [...rowTops.tops];
    var content = rowTops.contentHeight;
    var added = 0.0;
    var headAt = 0.0;
    if (scrolls) {
      if (cut) {
        added = cutByTheEdge(tops, rows, cards, view - EndMetrics.lip);
        content += added;
      }
    } else {
      // Spare height is shared between the rows, up to a point; what is left
      // goes above and below, so a small group stands centred.
      final spare = view - content;
      // The rows of a card that moved stand with the cards; the quiet slip
      // keeps its place on the beam.
      final over = head != null && head.moved ? 1 : 0;
      final n = rows.rows.length + over;
      final each = math.min(spare / n, EndMetrics.mostSpare);
      final offset = (spare - each * (n - 1)) / 2;
      if (over > 0) headAt = offset;
      for (var r = 0; r < tops.length; r++) {
        tops[r] += each * (r + over) + offset;
      }
    }

    final lantern = Rect.fromLTWH(
      boardWidth - EndMetrics.lanternLeftFromRight,
      EndMetrics.lanternTop,
      EndMetrics.lanternSize.width,
      EndMetrics.lanternSize.height,
    );
    // The light is the centre of the lantern's panes.
    final light = Offset(
      lantern.left + EndArt.lanternLight.dx * lantern.width,
      lantern.top + EndArt.lanternLight.dy * lantern.height,
    );

    final placed = <EndCard>[];
    for (var r = 0; r < rows.rows.length; r++) {
      final row = rows.rows[r];
      final xs = rowPositions(rows, r, cards, boardWidth, slides: slides);
      for (var i = 0; i < row.length; i++) {
        final c = cards[row[i]];
        final s = order[row[i]];
        final top = tops[r] + EndMetrics.jitterOf(c.id);
        final rect = Rect.fromLTWH(xs.lefts[i], top, c.width, c.height);
        final lowest = [
          for (final j in row)
            tops[r] +
                EndMetrics.jitterOf(cards[j].id) +
                cards[j].height +
                cards[j].lean.height,
        ].fold(0.0, math.max);
        final tagList = _tags(
          voters: tagged(s) ? votersOf(s).toList() : const [],
          card: c,
          rect: rect,
          column: c.wideStrand ? spanOf(r, boardWidth) : xs.columns[i],
          from: c.wideStrand ? lowest : rect.bottom + c.lean.height,
          measure: measure,
        );
        placed.add(
          _card(
            s,
            c,
            r,
            rect,
            c.wideStrand ? spanOf(r, boardWidth) : xs.columns[i],
            tagList,
            // Your own is in the head, with every card you held. Its room
            // stays: the cards hang in the same places on every phone.
            dealt: c.dealt && !(c.you && head != null),
            roleLine: roleLine,
            word: c.you ? again : word,
            wordLeast: wordLeast,
          ),
        );
      }
    }
    // How crooked each card may hang once its player leaves, one after the
    // other: each clear of the others either way they hang.
    for (var i = 0; i < placed.length; i++) {
      placed[i] = crookedOf(placed[i], placed);
    }
    // Back in the order of [order] (rows are in it already, left to right).
    final byId = {for (final c in placed) c.id: c};
    final cardsInOrder = [for (final s in order) byId[idOf(s)]!];

    final picks = [
      for (final (hunter, chosen) in hunters)
        EndPick(
          hunterId: hunter.seat.id,
          pickId: chosen.seat.id,
          hunterName: hunter.seat.name,
          slip: placeSlip(
            from: byId[hunter.seat.id]!,
            to: byId[chosen.seat.id]!,
            all: cardsInOrder,
            boardWidth: boardWidth,
            boardHeight: scrolls ? double.infinity : view,
            width: measure(
              EndText.slip,
              EndCopy.picked.fill({'hunter': hunter.seat.name}),
            ),
          ),
        ),
    ];
    // A board that scrolls is as long as its slip needs.
    var boardHeight = scrolls
        ? picks
              .map((p) => p.slip.bottom + EndMetrics.lip)
              .fold(content, math.max)
        : view;

    var opening = scrolls
        ? openingOf(cardsInOrder, viewerId, view, boardHeight)
        : 0.0;
    // A head that tells how the card moved pushes the cards down: the hanged
    // may hang under the lip on a board too short to scroll to them.
    final under =
        scrolls &&
        opening == 0 &&
        (head?.moved ?? false) &&
        cardsInOrder.any(
          (c) =>
              c.hanged &&
              c.leaned.bottom > view - EndMetrics.lip - EndMetrics.clear,
        );
    if (under && added == 0) {
      // As much longer as it takes to open on them.
      opening = openingOf(cardsInOrder, viewerId, view, double.infinity);
      boardHeight = math.max(boardHeight, opening + view);
    }
    // The edge's cut is for a board that opens at its top. One that pushes
    // the hanged so low the board opens down it is not taken: opened down the
    // board, a card cut under the eave says there is more, and the air the
    // cut added would stand open between two rows. Where the hanged are is
    // the same on every phone, so no card moves with who is looking.
    if (added > 0 &&
        (under || openingOf(cardsInOrder, null, view, boardHeight) > 0)) {
      return place(fit, refused, cut: false);
    }

    EndBoardPlan planOf(List<EndCard> laid, {EndBoardPlan? nightOnly}) =>
        EndBoardPlan(
          banner: banner,
          cards: laid,
          rows: [
            for (final row in rows.rows)
              if (row.any((i) => laid.any((c) => c.id == cards[i].id)))
                [
                  for (final i in row)
                    if (laid.indexWhere((c) => c.id == cards[i].id)
                        case final at when at >= 0)
                      at,
                ],
          ],
          picks: picks,
          centre: outcome.result.centerCards,
          foot: EndFoot(
            host: isHost,
            whatHappened: outcome.timeline != null,
            hostName: hostName,
          ),
          screen: screen,
          boardWidth: boardWidth,
          boardTop: boardTop,
          viewHeight: view,
          boardHeight: boardHeight,
          scrolls: scrolls,
          growth: growths.fold(1.0, math.max),
          lantern: lantern,
          light: light,
          nobodyHanged: nobody,
          initialScroll: opening,
          fit: fit,
          refused: refused,
          nightOnly: nightOnly,
          head: head?.shift(headAt),
        );
    if (!noOne) return planOf(cardsInOrder);
    // The night replays the players' cards only; No one's place stays empty.
    return planOf(
      cardsInOrder,
      nightOnly: planOf([
        for (final c in cardsInOrder)
          if (!c.noOne) c,
      ]),
    );
  }

  // Six or fewer fit one screen as far as they can (spec 3, rule 9): a board
  // that would scroll closes up, a step at a time (`EndFit.levels`). A step
  // whose pieces would cover a card, a name or a tag is not taken (the hard
  // rule never bends); a board that still scrolls stands at the tightest
  // clean step, and keeps the tighter ones it refused.
  final levels = seats.length <= EndMetrics.fitsUpTo
      ? EndFit.levels
      : const [EndFit.loose];
  final tried = <(EndBoardPlan, List<EndBoardPlan>)>[];
  (EndBoardPlan, List<EndBoardPlan>)? chosen;
  for (final level in levels) {
    final refused = <EndBoardPlan>[];
    final plan = (place(level, refused), refused);
    tried.add(plan);
    if (!coversNothing(plan.$1)) continue;
    chosen = plan;
    if (!plan.$1.scrolls) break;
  }
  // Nothing clean at all: the board as the rules lay it.
  final (board, refused) = chosen ?? tried.first;
  refused.addAll([
    for (final (p, _) in tried.skip(tried.indexWhere((t) => t.$1 == board) + 1))
      p,
  ]);
  return board;
}

/// What [s]'s card shows at the end: the card they hold, by [cardFace], the
/// one rule the night's replay draws with too.
StoryFace _heldFace(EndSeat s) => cardFace(s.now, copied: s.copied, held: true);

/// The words on a role's strip.
String _roleWords(RoleId role) => role.displayName;

EndCardLook _lookOf(EndSeat s) => s.team == TeamId.werewolf
    ? (s.won ? EndCardLook.werewolfWon : EndCardLook.werewolfLost)
    : (s.won ? EndCardLook.winner : EndCardLook.loser);

typedef _Laid = ({
  List<SizedCard> cards,
  Rows rows,
  RowTops tops,
  List<double> growths,
  Map<int, double> slides,
});

/// The same cards stand together in both.
bool _sameRows(List<List<int>> a, List<List<int>> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].length != b[i].length) return false;
    for (var j = 0; j < a[i].length; j++) {
      if (a[i][j] != b[i][j]) return false;
    }
  }
  return true;
}
