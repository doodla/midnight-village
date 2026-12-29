"""Whether a measured step did what the map pass saw the same step do.

The measured pass cannot read the screen's words (semantics is off: a friend's phone
never has it on), so on its own it cannot tell a step that worked from one that lost a
race: a card hold let go before it counted leaves the phone on 04, and every later
moment then times a different screen than it names, in plausible numbers. So the map
pass (semantics on, unslowed) records what each step does, and the measured pass checks
it did the same, outside the timed window:

- its actions: the requests that change something (not reads) the map pass's step sent
  at once (within ACT_SOON of the finger), e.g. `POST /onuw/games/{id}/ready/`;
- Ready and Vote for: the count belongs to this phone and its vote is for Bea,
  checked against the local server outside the timed window (`check_stored`);
- its answer: the picture of the words the step waited for ("Ready"), cropped where the
  map pass saw them, must be the same picture (at most ANSWER_DIFF of it differs); the
  map pass keeps that picture only once it is drawn and holds still (`Settling`);
- a hold shows something while it is held; a tap that opens a screen opens one; the
  page got the finger at all.

A step that fails one is lost: the run stops there and says which and why
(`moments.Lost`); no number is kept for it or for anything after it.
"""

import base64
import io
import re

import field_samples
from moment_plan import Lost

# The map pass counts an action as the step's own when it left this soon after the
# finger (s); the measured pass, slowed, gets ACT_WAIT to send it.
ACT_SOON = 1.0
ACT_WAIT = 8.0
# A share of the answer's box that may differ (`differs`: blurred 2 px, best of 2 px
# shifts). Measured on the map's crops and live frames: the same words at most 0.025
# (a live JPEG frame, a crop 1 px off); other words 0.055 ("Ready ✓" | "Locked") to
# 0.97 ("Look first" | "Ready", the card hold's own test); "Ready ✓" against the vote's
# "Pick a name" 0.072.
ANSWER_DIFF = 0.04
# A hold shows something while held: this share of the screen changes.
HOLD_SHOWS = 0.03
# A held card's face is up: this share of its box differs (`differs`) from before
# the touch. Measured on a film's 04: the face 0.63, the back pressed or its ring
# gone at most 0.27. The slowed phone has drawn it 9 s after the touch.
HOLD_FACE = 0.5
HOLD_SHOWS_MOST = 20.0
HOLD_CHECKED = 0.3  # holds at least this long (s) are checked so
# The map pass waits at most this long (s) for a step's answer to be drawn and still.
ANSWER_DRAWN_MOST = 10.0

_UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
_CODE = re.compile(r"/[A-Z0-9]{6}(?=/|$)")
_NUMBER = re.compile(r"/\d+(?=/|$)")


def action(method, url):
    """A request that changes something, as a template without its ids
    (`POST /onuw/games/{id}/ready/`); None for a read or a request that is not the app's."""
    if method.upper() in ("GET", "HEAD", "OPTIONS") or "/api/" not in url:
        return None
    if field_samples.is_beacon(url):
        return None
    path = url.split("/api", 1)[1].split("?", 1)[0]
    path = _UUID.sub("{id}", path)
    path = _CODE.sub("/{code}", path)
    path = _NUMBER.sub("/{n}", path)
    return f"{method.upper()} {path}"


def actions(sent, since, until=None):
    """The action templates among `sent` [(url, method, epoch s)] that left from
    `since` (until `until`), in order, each once."""
    out = []
    for url, method, at in sent:
        if at < since - 0.005 or (until is not None and at > until):
            continue
        a = action(method, url)
        if a and a not in out:
            out.append(a)
    return out


def missing(expected, sent):
    return [a for a in expected if a not in sent]


def _deltas(a, b, blur, shift):
    """Aligned differences in CSS pixels. A fractional crop and JPEG noise
    can account for 9% of a speckled answer without alignment and smoothing."""
    from PIL import ImageChops, ImageFilter  # here: the rest runs without Pillow

    a, b = a.convert("L"), b.convert("L")
    if a.size != b.size:
        b = b.resize(a.size)
    if blur:
        a, b = a.filter(ImageFilter.BoxBlur(blur)), b.filter(ImageFilter.BoxBlur(blur))
    w, h = a.size
    for dx in range(-shift, shift + 1):
        for dy in range(-shift, shift + 1):
            here = (max(0, dx), max(0, dy), w + min(0, dx), h + min(0, dy))
            there = (max(0, -dx), max(0, -dy), w + min(0, -dx), h + min(0, -dy))
            yield ImageChops.difference(a.crop(here), b.crop(there))


def differs(a, b, threshold=24, blur=2, shift=2):
    """Smallest share of pixels over the threshold at any alignment."""
    return min(
        sum(diff.histogram()[threshold + 1 :]) / max(1, diff.width * diff.height)
        for diff in _deltas(a, b, blur, shift)
    )


_COUNTS = {
    "04 Ready": ("ready", "night"),
    "08 Ready to vote": ("ready", "discussion"),
    "09 Vote for": ("vote", "voting"),
}


def count_action(name):
    """Actions whose confirmation is a new count with a check mark."""
    return _COUNTS.get(name.rpartition(": ")[-1], (None, None))[0]


def vote_pick(name):
    return name.rpartition(": ")[-1] == "09 pick Bea"


def _matches_table(state, table, game, phase, after, pick):
    """Nobody has confirmed before the tap. Only this phone has afterwards."""
    if state["game_id"] != game or state["phase"] != phase:
        return False
    if phase == "night" and state["current_wave"] != 0:
        return False
    phone = table.me["id"]
    others = {n: table.bots.players[n][0] for n in table.names}
    seats = {phone, *others.values()}
    players = state["players"]
    if len(players) != len(seats) or len(seats) != len(others) + 1:
        return False
    ids = [p["user_id"] for p in players]
    if set(ids) != seats or any(type(i) is not int for i in (*ids, *seats)):
        return False
    if phase != "voting":
        return all(p["ready"] is (after and p["user_id"] == phone) for p in players)
    locked = state["vote_locked"]
    if any(locked[str(i)] is not (after and not pick and i == phone) for i in ids):
        return False
    if state["vote_no_one"][str(phone)] is not False:
        return False
    target = state["votes"][str(phone)]
    if pick and not after:
        return target is None
    # A lock is allowed to overtake its pick. A stored pick must still be Bea.
    if target is None:
        return not after
    return type(target) is int and target == others["Bea"]


async def check_stored(name, table, app, *, after, key=None, tap=None):
    """A seated bot reads the existing DEBUG oracle. Never send it to the phone
    or save its contents (all roles and votes), including on an error. Bind
    both checks to the same deal, phone and target even across a rematch."""
    when = "after" if after else "before"
    try:
        bots, game = table.bots, table.seen["game"]
        field_samples.require_local(app, bots.api.removesuffix("/api"))
        current = (game, table.me["id"], bots.players["Bea"][0])
        if not _UUID.fullmatch(game) or (key is not None and key != current):
            raise ValueError
        reply = await bots.call("GET", f"/onuw/games/{game}/debug-state/", "Bea")
        if reply.status_code != 200:
            raise ValueError
        pick = vote_pick(name)
        phase = "voting" if pick else _COUNTS[name.rpartition(": ")[-1]][1]
        state = reply.json()
        matches = _matches_table(state, table, game, phase, after, pick)
        if (
            pick
            and after
            and not matches
            and _matches_table(state, table, game, phase, False, pick)
        ):
            # Let the lock proceed with an outstanding draft. No credit for
            # persistence until Bea is actually stored.
            if any(
                a.get("kind") == "vote"
                and a.get("lock") is False
                and a.get("status") is None
                and a.get("reply_ms") is None
                for a in (tap or {}).get("actions", ())
            ):
                return None
    except Exception:  # noqa: BLE001 - no HTTP error, game id or private body in Lost
        raise Lost(name, f"cannot verify local game state {when} the tap") from None
    if not matches:
        raise Lost(name, f"stored state differs from the script {when} the tap")
    return current


async def before_tap(name, table, app, expected, final):
    if count_action(name):
        answer = expected.get(name, {}).get("answer") or {}
        if answer.get("word") not in answer_words(final):
            raise Lost(name, "missing or mismatched count, map the run again")
    return await check_stored(name, table, app, after=False)


def _count_matches(reference, crop, kind):
    """Compare the seal and the digits at the same alignment. The 13 px
    seal check accepts its entrance animation but misses a lone 6 vs 8.
    The 3 px check sees those digits. Ready has its own lower count line
    below the animated check. On a locked vote the count is the title.
    """
    from PIL import ImageFilter

    # Meet the softer screencast JPEG part way. Allow up to two CSS px
    # of crop shift plus one of existing rounding, ignoring the perimeter.
    reference = reference.filter(ImageFilter.GaussianBlur(0.4))
    top = 2 * reference.height // 3 if kind == "ready" else 7
    for delta in _deltas(reference, crop, blur=1, shift=3):
        w, h = delta.size
        if w <= 14 or h <= top + 7:
            continue
        means = delta.filter(ImageFilter.BoxBlur(6))
        if means.crop((7, 7, w - 7, h - 7)).getextrema()[1] > 48:
            continue
        fine = delta.filter(ImageFilter.BoxBlur(1))
        if fine.crop((7, top, w - 7, h - 7)).getextrema()[1] <= 10:
            return True
    return False


def png(data):
    """A picture from its bytes (PNG or JPEG)."""
    from PIL import Image

    return Image.open(io.BytesIO(data))


def cut(img, box, k=1.0):
    """Match the CSS clip used for the reference screenshot, at k pixels per CSS px.

    Chrome truncates the clip dimensions. Including an extra row and column
    stretched a 48x23 seat count to 49x24, failing even on identical text.
    """
    x, y = int(box["x"] * k), int(box["y"] * k)
    w, h = (max(1, round(int(box[key]) * k)) for key in ("w", "h"))
    return img.crop((x, y, x + w, y + h))


def answer_words(markers):
    """Labels and plain text can be pictured. Disappearance and change cannot."""
    return [m.removeprefix("=") for m in markers if not m.startswith(("!", "~"))]


def transition(steps, markers):
    """Keep settling distinct from both first movement and a recognisable answer."""
    return {
        "kind": "transition",
        "answer_expected": bool(answer_words(markers)),
        "content_ms": steps[-1][0],
        "first_change_ms": steps[0][0],
        "steps": steps[:12],
    }


class Settling:
    """The map pass's crops of a step's answer, word by word: one is kept once it is
    the answer drawn and holding still.

    Drawn: it differs from the same box in `before` (the screen before a step that
    brings another; None when its words were there already). A fast page puts the words
    in semantics before it draws them: the map pass of "Play again" cropped the vote's
    "4 of 4 locked", which the vote's "1 of 4 locked" also matched, so the end board was
    "on the screen before it began" and the run was lost.

    Still: the same as the crop before it, and the drawing thread owed the page no frame
    while it was taken (`owed`, page_probe.OWING). The WebAssembly build draws on a
    thread of its own and shows the frame when that thread answers, after the page's own
    frame has ended: its map pass kept "Need 3 players" half-drawn, the same in two crops
    in a row, the button's last frame still to come, and the measured pass, right, was
    lost ("never came", phone-frames-72); a step with no screen before it kept its first
    crop ("Ready" dim, phone-frames-71)."""

    def __init__(self, before):
        self.before, self.last, self.changed = before, {}, before is None

    def kept(self, word, box, now, owed):
        was, then = self.last.get(word, (None, None))
        self.last[word] = (box, now)
        if (
            self.before is not None
            and differs(cut(self.before, box), now) <= ANSWER_DIFF
        ):
            return False
        self.changed = True
        return not owed and was == box and differs(then, now) <= ANSWER_DIFF

    def why(self, words):
        if not self.changed:
            return f"{words} never looked different from before it"
        return (
            f"{words} never held still: no two crops in a row alike with no frame owed"
            f" by the drawing thread within {ANSWER_DRAWN_MOST:.0f} s"
        )


def settled_answer(name, answer, got):
    reference = png(base64.b64decode(answer["png"]))
    share = differs(reference, got)
    why = lost_answer(answer["word"], share)
    count = count_action(name)
    if not why and count and not _count_matches(reference, got, count):
        why = "the settled count or check mark differs from the mapped answer"
    return share, why


def shows(answer, frame, width, *, detail=False, count=None):
    """Does a screencast frame (JPEG bytes, of a phone `width` CSS px wide) show the
    answer (the map pass's PNG crop, at CSS scale) where the map pass saw it? The width
    is the run's own: a box read at another one is read at the wrong scale (a film at
    the owner's width was lost at "Done -> 02" with its screen there, read at the
    speed width)."""
    img = png(frame)
    crop = cut(img, answer["box"], img.size[0] / width)
    reference = png(base64.b64decode(answer["png"]))
    if count:
        return _count_matches(reference, crop, count)
    if differs(reference, crop) > ANSWER_DIFF:
        return False
    return not detail or differs(reference, crop, blur=1) <= ANSWER_DIFF


def tap_answer(name, answer, shots, baseline, down, width):
    count = count_action(name)
    ms = answer_ms(answer, shots, baseline, down, width, count=count)
    proof = {"count_checked": True} if count and ms is not None else {}
    return {"answer_ms": ms, **proof}


def answer_ms(answer, shots, baseline, down, width, *, count=None):
    """After the settled crop passes, time the start of the last uninterrupted
    run of matching frames. Work back so earlier animation needs no inspection.
    The explicit screenshot from Page.base is essential: an initial screencast
    frame can be stale, and the first frame after the tap may be the answer.
    """
    if not answer or baseline is None or baseline[0] >= down:
        return None
    # Blurring the paper can hide a change in a short label on a wide button
    # ("Choose 2 cards" to "Choose 1 more"). If they look alike, require both
    # comparisons on the entire sequence. An unchanged baseline still vetoes it.
    detail = not count and shows(answer, baseline[1], width)

    def matches(frame):
        return shows(answer, frame, width, detail=detail, count=count)

    if ((count or detail) and matches(baseline[1])) or any(
        matches(frame)
        for at, frame in shots
        if baseline[0] <= at <= down and frame is not baseline[1]
    ):
        return None
    return _sustained(shots, down, matches)


def opening_ms(answer, shots, origin, width):
    """A new page has no before picture. Start its clock at navigation."""
    if not answer:
        return None
    return _sustained(shots, origin, lambda frame: shows(answer, frame, width))


def _sustained(shots, down, matches):
    first = None
    for at, frame in sorted(shots, key=lambda s: s[0], reverse=True):
        if at <= down:
            break
        if not matches(frame):
            if at == first:  # conflicting pictures at the same instant
                return None
            break
        first = at
    return None if first is None else round((first - down) * 1000)


def held_showed(steps, hold):
    """Did anything show while the finger was down? `steps`: [(s after the finger,
    share of the screen changed)]."""
    return any(t <= hold + 0.05 and s >= HOLD_SHOWS for t, s in steps)


def lost_actions(name, expected, sent):
    miss = missing(expected, sent)
    if not miss:
        return None
    return (
        f"it sent no {', '.join(miss)} (the map pass's step did at once): the step did"
        " not happen. Fix: see what the screen showed instead (`--dump`), and give the"
        " step what it needs (a longer hold, a wait for its control)"
    )


def lost_answer(word, share):
    if share <= ANSWER_DIFF:
        return None
    return (
        f"its answer ({word!r}) is not where the map pass saw it: {share:.0%} of that"
        f" box differs (at most {ANSWER_DIFF:.0%} may). The step did not end where it"
        " should: a hold let go too soon, a tap that missed, a screen not yet there"
    )
