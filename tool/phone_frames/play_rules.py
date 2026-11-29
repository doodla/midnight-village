"""`rules.md`: the rules a frame of a play-through can break, made from their sources.

`just play-through` writes it beside the strips (beside.py) for the play-tester
(`.claude/agents/play-tester.md`), who quotes one rule word for word in each finding.
Nothing in it is written by hand but the two rules the ticket gave on every frame
(EVERY_FRAME). The rest is quoted:
- the bold rules of frontend/docs/app-rules.md (brief_docs.app_rules, as `just brief`
  quotes them) that a picture can show (FRAME_RULES; the others are about code);
- the numbered principles of docs/design/feel.md section 1 that a picture can show
  (FEEL: the first three are about touch, timing and reduce motion, which a film at
  rest or slowed cannot judge);
- for each screen a changed moment shows (screens_of: the moment's two-digit numbers,
  else the spec section its words name, as `just brief end-board` finds it), that
  screen's section of the spec, by brief.py's own spec_sections, and the parts of a
  spec file of its own the screen's section says win (OWN).
A rule named here that its source no longer has stops the play-through with the line
to fix (Missing), so the selection cannot go stale in silence.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tool"))
import brief  # noqa: E402
from brief_docs import APP_RULES, DOCS, app_rules  # noqa: E402

FEEL_DOC = "docs/design/feel.md"
EVERY_FRAME = (
    "Nobody beside the player can read their role or their night from a frame at"
    " rest (CLAUDE.md, hidden information). The one exception the spec states: the"
    " talk opens once with My night up, on the board, until the first touch"
    f' ({brief.SPEC}, 08, "Opening", quoted under 08 below when 08 is reached).',
    'A player\'s name is never truncated or covered (CLAUDE.md, "How we work"; feel.md'
    " principle 5).",
)
FRAME_RULES = (
    "A screen's main action never sits silently disabled",
    "A paper component draws no stroke, outline or border",
    "Reading floor:",
    "No uppercase micro-labels",
    "One amber fill per screen",
    "Secrets are held, not tapped",
    "Information a player asks for opens as a sheet from the bottom edge",
)
FEEL = ("4", "5", "6", "7")
OWN = {
    "10": (
        "docs/specs/frontend/end-board.md",
        ("## 1. Rules that hold everywhere", "### The reveal, in place"),
    ),
}
TAG = re.compile(r"^(?:g\d+ \w+|guest(?: \w+)?): ")


class Missing(Exception):
    """A rule this file names is gone from its source: the line to fix."""


def frame_rules():
    """The app's rules a picture can show, as `just brief` quotes them."""
    quoted = [line for line in app_rules() if line.startswith("- ")]
    out = []
    for lead in FRAME_RULES:
        found = [line for line in quoted if line[2:].startswith(lead)]
        if not found:
            raise Missing(
                f"tool/phone_frames/play_rules.py: FRAME_RULES names {lead!r}, which"
                f" {APP_RULES} no longer has in bold. Fix: name its new words or drop it"
            )
        out.append(found[0])
    return out


def feel_principles(text=None):
    """feel.md section 1's principles FEEL, each whole."""
    text = DOCS.text(FEEL_DOC) if text is None else text
    part = text.split("## 1. Principles", 1)[-1].split("\n## ", 1)[0]
    items = dict(re.findall(r"^(\d+)\. (.*?)(?=^\d+\. |\Z)", part, re.M | re.S))
    missing = [n for n in FEEL if n not in items]
    if missing:
        raise Missing(
            f"tool/phone_frames/play_rules.py: FEEL names principle(s) {', '.join(missing)},"
            f" which {FEEL_DOC} section 1 no longer numbers. Fix: renumber FEEL"
        )
    return [f"{n}. " + " ".join(items[n].split()) for n in FEEL]


def screens_of(moment, sections):
    """The spec's screens a moment shows: its two-digit numbers that have a section,
    and the screens whose names (brief.the_names) hold two of its words in a row ("end
    board" is 10); else those holding one of its longer words whole ("night")."""
    name = TAG.sub("", moment)
    found = {n for n in re.findall(r"(?<!\d)(\d\d)(?!\d)", name) if n in sections}
    titles = {
        n: " " + " ".join(re.findall(r"[a-z']+", t.lower())) + " "
        for n in sections
        for t in brief.the_names([n], sections)
    }
    words = re.findall(r"[a-z']+", name.lower())
    pairs = [f" {a} {b} " for a, b in zip(words, words[1:])]
    found |= {n for n, t in titles.items() if any(p in t for p in pairs)}
    if not found:
        found = {
            n
            for n, t in titles.items()
            if any(f" {w} " in t for w in words if len(w) > 3)
        }
    return sorted(found)


def own_parts(path, headings):
    """[(line, heading's words, the part)] of `path` under each heading of `headings`,
    to the next heading of its level or above."""
    lines = DOCS.text(path).splitlines()
    out = []
    for heading in headings:
        at = next((i for i, x in enumerate(lines) if x.startswith(heading)), None)
        if at is None:
            raise Missing(
                f"tool/phone_frames/play_rules.py: OWN names {heading!r}, which {path} no"
                " longer has. Fix: name its heading now"
            )
        level = len(heading) - len(heading.lstrip("#"))
        end = next(
            (
                j
                for j in range(at + 1, len(lines))
                if re.match(rf"^#{{1,{level}}} ", lines[j])
            ),
            len(lines),
        )
        title = lines[at].lstrip("#").strip()
        out.append((at + 1, title, "\n".join(lines[at + 1 : end]).strip()))
    return out


def screen_parts(moments):
    """[(heading, text)] for each screen the moments show, in the spec's order."""
    sections = brief.spec_sections(DOCS.text(brief.SPEC))
    numbers = sorted({n for m in moments for n in screens_of(m, sections)})
    out = []
    for number in numbers:
        line, block = sections[number]
        out.append((f"{number} ({brief.SPEC}, line {line})", block))
        if number in OWN:
            path, headings = OWN[number]
            for at, title, part in own_parts(path, headings):
                out.append((f"{number}, {title} ({path}, line {at})", part))
    return out


def text(changed_moments):
    """rules.md for a play-through whose changed moments are `changed_moments`."""
    out = ["# The rules a frame can break\n"]
    out.append(
        "Quote one of these word for word in each finding. A frame at rest is a still"
        " (`at rest` under it); a frame in a burst is mid-motion.\n"
    )
    out.append("## On every frame\n")
    out += [f"- {rule}" for rule in EVERY_FRAME]
    out.append(f"\n## The app's rules ({APP_RULES}, the ones a picture can show)\n")
    out += frame_rules()
    out.append(f"\n## How the game feels ({FEEL_DOC}, section 1)\n")
    out += feel_principles()
    out.append("\n## The screens the changed moments show\n")
    parts = screen_parts(changed_moments)
    if not parts:
        out.append("No moment differs from main's, so no screen's spec is given.")
    for heading, block in parts:
        out.append(f"### {heading}\n\n{block}\n")
    return "\n".join(out).rstrip() + "\n"
