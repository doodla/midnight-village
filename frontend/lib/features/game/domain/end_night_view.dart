import 'dart:math' as math;
import 'dart:ui';

import 'end_board_cards.dart';
import 'end_board_metrics.dart';

// What happened, on a board that scrolls (docs/specs/frontend/end-board.md,
// section 8): where the board stands for a step, so every card the step is
// about is whole in the window before it plays. Pure: from the plan alone,
// so the board and its tests agree.

/// How far from the window's edges a card of the step is kept.
const nightClear = EndMetrics.clear + EndMetrics.clear;

/// Where the board stands for a step about the cards of [players], in the
/// board's frame (its scroll), and the cards lifted from their seats for the
/// step because they cannot be in view with the first of them ([docked]: by
/// how far each is moved). The step's cards are centred in the window;
/// where they cannot all be in it together, the first (the one who acted)
/// stands at the window's edge away from the others, and each other card is
/// lifted to the window's opposite edge, in front, for the step (or the
/// first place in the window clear of the step's other cards, and of the
/// other players' names and seals where one is). [deal]: the
/// board as near its top as it can stand with the cards in view ("you", as
/// the night begins).
({double scroll, Map<int, Offset> docked}) nightViewOf(
  EndBoardPlan plan,
  List<int> players, {
  bool deal = false,
}) {
  if (!plan.scrolls || players.isEmpty) return (scroll: 0, docked: const {});
  final seen = plan.viewHeight - EndMetrics.lip;
  final most = nightMostScroll(plan);
  Rect bounds(int id) {
    final c = plan.card(id);
    final seal = c.sealRect;
    return seal == null ? c.leaned : c.leaned.expandToInclude(seal);
  }

  final rects = {for (final id in players) id: bounds(id)};
  final top = rects.values.map((r) => r.top).reduce(math.min);
  final bottom = rects.values.map((r) => r.bottom).reduce(math.max);
  if (bottom - top + 2 * nightClear <= seen) {
    final scroll = deal
        ? bottom + nightClear - seen
        : (top + bottom) / 2 - seen / 2;
    return (scroll: scroll.clamp(0.0, most), docked: const {});
  }
  final first = rects[players.first]!;
  final others = [
    for (final MapEntry(:key, :value) in rects.entries)
      if (key != players.first) value,
  ];
  final below = others.every((r) => r.center.dy >= first.center.dy);
  final above = others.every((r) => r.center.dy <= first.center.dy);
  final scroll =
      (below
              ? first.top - nightClear
              : above
              ? first.bottom + nightClear - seen
              : (first.top + first.bottom) / 2 - seen / 2)
          .clamp(0.0, most);
  final placed = [first];
  final docked = <int, Offset>{};
  // The names and seals of the cards the step is not about: a card lifted
  // over them leaves them clear where it can.
  final names = [
    for (final c in plan.cards)
      if (!rects.containsKey(c.id)) ...nightKeptOf(c),
  ];
  for (final MapEntry(key: id, value: r) in rects.entries) {
    if (id == players.first) continue;
    var dy = 0.0;
    if (r.top < scroll + nightClear) {
      dy = scroll + nightClear - r.top;
    } else if (r.bottom > scroll + seen - nightClear) {
      dy = scroll + seen - nightClear - r.bottom;
    }
    final edge = r.shift(Offset(0, dy));
    // Where it would lie on a card of the step: the first place in the
    // window, on the board, clear of them (its own edge first, then the
    // other, then the middle; its own column first, then the sides).
    bool free(Rect c) =>
        c.left >= EndMetrics.clear &&
        c.right <= plan.boardWidth - EndMetrics.clear &&
        c.top >= scroll + nightClear - 0.5 &&
        c.bottom <= scroll + seen - nightClear + 0.5 &&
        !placed.any((p) => p.inflate(EndMetrics.clear).overlaps(c));
    final w = r.width, h = r.height;
    final spots = [
      for (final y in [
        edge.top,
        if (dy >= 0) scroll + seen - nightClear - h else scroll + nightClear,
        scroll + (seen - h) / 2,
      ])
        for (final x in [
          r.left,
          EndMetrics.clear,
          plan.boardWidth - EndMetrics.clear - w,
          (plan.boardWidth - w) / 2,
        ])
          Rect.fromLTWH(x, y, w, h),
    ].where(free);
    final at =
        spots
            .where((c) => !names.any((n) => n.deflate(0.5).overlaps(c)))
            .firstOrNull ??
        spots.firstOrNull;
    if (at == null) {
      return (
        scroll: scroll,
        docked: _flowed(
          plan,
          {for (final id in rects.keys) id: plan.card(id).rect},
          scroll: scroll,
          seen: seen,
        ),
      );
    }
    placed.add(at);
    if (at != r) docked[id] = at.topLeft - r.topLeft;
  }
  return (scroll: scroll, docked: docked);
}

/// The board standing for a step whose middle cards stay in the foot: as
/// low as it can with the step's cards whole in the window, but no lower
/// than leaves the cards under them hidden under the foot's lip, so the
/// one who acted is the lowest card in view and its thread runs straight
/// down.
({double scroll, Map<int, Offset> docked}) nightLowView(
  EndBoardPlan plan,
  List<int> players,
) {
  final view = nightViewOf(plan, players, deal: true);
  if (!plan.scrolls || players.isEmpty) return view;
  final seen = plan.viewHeight - EndMetrics.lip;
  final step = [
    for (final id in players)
      if (plan.card(id).sealRect case final seal?)
        plan.card(id).leaned.expandToInclude(seal)
      else
        plan.card(id).leaned,
  ];
  final bottom = step.map((r) => r.bottom).reduce(math.max);
  final under = [
    for (final c in plan.cards)
      if (!players.contains(c.id) && c.leaned.center.dy > bottom) c.leaned.top,
  ];
  if (under.isEmpty) return view;
  final top = step.map((r) => r.top).reduce(math.min);
  // The cards under them just under the lip: lower than the board stands
  // for the deal, where their tops would peek over it.
  final low = under.reduce(math.min) - seen;
  // Only while the step's cards stay whole in the window.
  if (low < 0 || low >= view.scroll || top < low) return view;
  return (scroll: low, docked: view.docked);
}

/// Every card of the step lifted into the window together, where even
/// lifting the others leaves no room beside the first: in rows across the
/// board, the first first, a little apart, the rows centred in the window;
/// lifted level ([nightLevel]), so each takes only its own height.
Map<int, Offset> _flowed(
  EndBoardPlan plan,
  Map<int, Rect> rects, {
  required double scroll,
  required double seen,
}) {
  // Close: this is the smallest window (a short phone at large text).
  const gap = EndMetrics.clear / 3;
  double heightOf(List<int> row) =>
      row.map((id) => rects[id]!.height).reduce(math.max);
  double tall(List<List<int>> rows) =>
      rows.map(heightOf).fold(0.0, (a, b) => a + b) + gap * (rows.length - 1);
  // In the order given; too tall for the window, a later card fills the room
  // left beside an earlier one.
  List<List<int>> rowsOf({required bool fill}) {
    final rows = <List<int>>[];
    final ends = <double>[];
    for (final MapEntry(key: id, value: r) in rects.entries) {
      final from = fill ? 0 : math.max(0, rows.length - 1);
      final at = ends.indexWhere(
        (x) => x + r.width + gap <= plan.boardWidth,
        from,
      );
      if (at < 0) {
        rows.add([id]);
        ends.add(gap + r.width + gap);
      } else {
        rows[at].add(id);
        ends[at] += r.width + gap;
      }
    }
    return rows;
  }

  var rows = rowsOf(fill: false);
  if (tall(rows) + 2 * gap > seen) rows = rowsOf(fill: true);
  final total = tall(rows);
  var y = scroll + math.max(gap, (seen - total) / 2);
  final docked = <int, Offset>{};
  for (final row in rows) {
    final width =
        row.map((id) => rects[id]!.width).fold(0.0, (a, b) => a + b) +
        gap * (row.length - 1);
    var left = (plan.boardWidth - width) / 2;
    for (final id in row) {
      final r = rects[id]!;
      docked[id] = Offset(left, y) - r.topLeft;
      left += r.width + gap;
    }
    y += heightOf(row) + gap;
  }
  return docked;
}

/// How far the board may scroll at night: as far as by day, and far enough
/// that its lowest card stands whole above the foot's lip.
double nightMostScroll(EndBoardPlan plan) {
  final day = math.max(
    0.0,
    plan.boardHeight - plan.viewHeight + plan.nightMore,
  );
  final lowest = plan.cards.map((c) => c.leaned.bottom).fold(0.0, math.max);
  final seen = plan.viewHeight - EndMetrics.lip;
  return math.max(day, lowest + nightClear - seen);
}

/// How much further down a board that scrolls runs at night, frame and all:
/// its window is taller then ([EndBoardPlan.nightMore]) and its lowest card
/// can stand above the lip, and no sky shows between it and the foot.
/// [gap]: how far a step slides its rows down (`nightGapOf`).
double nightRoomOf(EndBoardPlan plan, {required double gap}) =>
    gap +
    (plan.scrolls
        ? nightMostScroll(plan) - (plan.boardHeight - plan.viewHeight)
        : 0);

/// A card lifted into the window for a step is drawn level (no tilt): all
/// of the step's cards were lifted together ([nightViewOf]'s last resort).
bool nightLevel(Map<int, Offset> docked, int players) =>
    docked.length == players && players > 1;

/// Where the far card of a step's thread lies when it is lifted beside the
/// near one ([actor], as it lies for the step), because the thread cannot run
/// clear to its seat. Clear of every card and seal ([taken], as they lie) and
/// of the frame's edges, in the window the board stands at ([scroll]); the
/// first of: right of the actor, left, below, above, then the free place in
/// the window nearest the actor, the line to it crossing nothing. Where no
/// place is clear of every card, it is lifted in front of the cards the step
/// is not about, as [nightViewOf] lifts a card: clear of the step's own cards
/// and seals ([step]) and of every player's name and seal ([names],
/// [nightKeptOf]); where that leaves no room, over the picture of a step's
/// player card ([under]), still clear of every name; only where even that
/// leaves none, clear of the step's own cards alone. A middle card is never
/// lifted over another ([nightClearAt]).
Rect nightFarAt(
  EndBoardPlan plan, {
  required Rect actor,
  required Size size,
  required List<Rect> taken,
  List<Rect> step = const [],
  List<Rect> names = const [],
  List<Rect> under = const [],
  double scroll = 0,
}) {
  const gap = EndMetrics.clear;
  final seen = math.min(plan.boardHeight, plan.viewHeight - EndMetrics.lip);
  final window = Rect.fromLTRB(
    gap,
    scroll + gap,
    plan.boardWidth - gap,
    scroll + seen - gap,
  );
  // Room for the thread and its two ends between the actor and the card
  // (less, where the window is small).
  const room = EndMetrics.clear * 6;
  for (final (tier, keepNames, least, reach) in [
    (taken, false, room, true),
    (step, true, room, true),
    (step, true, EndMetrics.clear * 3, true),
    (step, true, EndMetrics.clear, true),
    (step, true, EndMetrics.clear, false),
    // No room off the step's cards: over the picture of a step's card it
    // may lie on ([under]), still clear of every name.
    (
      [
        for (final t in step)
          if (!under.contains(t)) t,
      ],
      true,
      EndMetrics.clear,
      false,
    ),
    (step, false, room, true),
    (step, false, EndMetrics.clear * 3, true),
    (step, false, EndMetrics.clear, false),
  ]) {
    final at = _placeIn(
      window,
      actor: actor,
      size: size,
      clearOf: tier,
      names: keepNames ? names : const [],
      room: least,
      mustReach: reach,
    );
    if (at != null) return at;
  }
  return _slidIn(window, _beside(actor, size, room).first);
}

/// Where in [window] a middle card lies for its step, beside [actor] and
/// clear of all of [taken] (every card, seal and the lantern, as they lie),
/// the line to it crossing nothing; the first of [rooms] (the air between the
/// two) that finds a place. Null where none does.
Rect? nightClearAt({
  required Rect actor,
  required Size size,
  required List<Rect> taken,
  required Rect window,
  required List<double> rooms,
}) {
  for (final room in rooms) {
    final at = _placeIn(
      window,
      actor: actor,
      size: size,
      clearOf: taken,
      room: room,
    );
    if (at != null) return at;
  }
  return null;
}

/// Right of [actor], left, below, above, [room] apart.
List<Rect> _beside(Rect actor, Size size, double room) {
  final w = size.width, h = size.height;
  return [
    Rect.fromLTWH(actor.right + room, actor.center.dy - h / 2, w, h),
    Rect.fromLTWH(actor.left - room - w, actor.center.dy - h / 2, w, h),
    Rect.fromLTWH(actor.center.dx - w / 2, actor.bottom + room, w, h),
    Rect.fromLTWH(actor.center.dx - w / 2, actor.top - room - h, w, h),
  ];
}

/// [r] slid into [window] along its side, if it is only a little out.
Rect _slidIn(Rect window, Rect r) {
  final dy = r.top < window.top
      ? window.top - r.top
      : math.min(0.0, window.bottom - r.bottom);
  final dx = r.left < window.left
      ? window.left - r.left
      : math.min(0.0, window.right - r.right);
  return r.shift(Offset(dx, dy));
}

/// The first place beside [actor] ([_beside]), or else the nearest in
/// [window], where a card of [size] is clear of [clearOf], and of [names] to
/// the hair (a name's band is all a card lifted over the others must leave);
/// [mustReach]: a thread can run to it. Null where there is none.
Rect? _placeIn(
  Rect window, {
  required Rect actor,
  required Size size,
  required List<Rect> clearOf,
  required double room,
  List<Rect> names = const [],
  bool mustReach = true,
}) {
  const gap = EndMetrics.clear;
  final edges = window.inflate(0.5);
  // The line between the two crosses nothing.
  bool reaches(Rect r) {
    const steps = 32;
    for (var i = 1; i < steps; i++) {
      final p = Offset.lerp(actor.center, r.center, i / steps)!;
      if (actor.contains(p) || r.contains(p)) continue;
      if (clearOf.any((t) => t.inflate(gap / 2).contains(p))) return false;
    }
    return true;
  }

  // All a card keeps clear of, as far as it keeps from each.
  final blocks = [
    actor.inflate(room - 0.5),
    for (final t in clearOf) t.inflate(gap),
    for (final n in names) n.deflate(0.5),
  ];
  for (final r in _beside(actor, size, room)) {
    final slid = _slidIn(window, r);
    if (edges.contains(slid.topLeft) &&
        edges.contains(slid.bottomRight) &&
        !blocks.any((b) => b.overlaps(slid)) &&
        (!mustReach || reaches(slid))) {
      return slid;
    }
  }
  const stride = EndMetrics.clear / 2;
  final w = size.width, h = size.height;
  Rect? best;
  var nearest = double.infinity;
  for (var y = window.top; y + h <= window.bottom + 0.5; y += stride) {
    if ((y + h / 2 - actor.center.dy).abs() >= nearest) continue;
    // A row at a time, past each block in one step: every stride of a phone's
    // board, for every card of ten players, was a picture missed.
    final inRow = [
      for (final b in blocks)
        if (b.top < y + h && y < b.bottom) b,
    ];
    var x = window.left;
    while (x + w <= window.right + 0.5) {
      final r = Rect.fromLTWH(x, y, w, h);
      var past = x;
      for (final b in inRow) {
        if (b.overlaps(r)) past = math.max(past, b.right);
      }
      if (past > x) {
        x += ((past - x) / stride).ceil() * stride;
        continue;
      }
      final far = (r.center - actor.center).distance;
      if (far < nearest && (!mustReach || reaches(r))) {
        best = r;
        nearest = far;
      }
      x += stride;
    }
  }
  return best;
}

/// What a card lifted for the step never lies on, of [card] as it lies
/// ([lift]): its name ([nightNameOf]) and its seal, which is drawn over
/// every card, a lifted one too (spec section 8: lifting never covers a
/// seal).
List<Rect> nightKeptOf(EndCard card, [Offset lift = Offset.zero]) => [
  nightNameOf(card, lift),
  if (card.sealRect case final seal?) seal.shift(lift),
];

/// Where [card]'s name is drawn as the card lies ([lift]: its offset for the
/// step): the room its letters have ([EndCard.nameText]), turned with the
/// card about its middle, as a box. What a card lifted for the step keeps
/// clear of ([nightFarAt]'s names, [nightViewOf]).
Rect nightNameOf(EndCard card, [Offset lift = Offset.zero]) {
  final r = card.rect, letters = card.nameText;
  final d = letters.center - r.center;
  final cos = math.cos(card.angle), sin = math.sin(card.angle);
  final turned =
      r.center + Offset(d.dx * cos - d.dy * sin, d.dx * sin + d.dy * cos);
  return EndMetrics.leaned(
    Rect.fromCenter(
      center: turned,
      width: letters.width,
      height: letters.height,
    ),
    card.angle,
  ).shift(lift);
}
