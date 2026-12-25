"""`just brief <area>`: the brief for work that is not a screen (tool/brief.py calls this).

An area is a row of AREAS: what it is, its files, its tests, its model slice if
it has one, and the rules that bite there. Nothing is written twice: files and
tests are globs (so the brief lists what is there today, with sizes), and a
rule is a place in a document, printed word for word from it. A glob that
matches nothing, or a rule that is no longer where the row says, fails
`.claude/guardrails/tests/test_brief.py`, so a row cannot quietly go stale.

A rule is (document, kind, start):
- "bullet": the `- **start...` bullet of the document, whole.
- "paragraph": the paragraph that starts `**start...`, whole.
- "section": the `## start...` section, whole (keep to short ones).
- "see": the heading only, with its line, for a section too long to print.
"""

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from brief_docs import DOCS, app_rules, capped, today

ROOT = Path(__file__).resolve().parents[1]
LIMIT = 600

APP_RULES = "frontend/docs/app-rules.md"
KIT = "frontend/lib/design_system/README.md"
MODELS = "docs/dev/models/README.md"
LOBBY_MODEL = "docs/dev/models/phone/lobby/README.md"
ARCH = "docs/claude-architecture.md"
DEPLOY = "docs/dev/deploy-vercel.md"

AREAS: dict[str, dict] = {
    "lobby-queue": {
        "what": "The lobby on the phone: the host's settings going out one at a "
        'time, reads, the socket, and the one shared "Try again".',
        "files": [
            "frontend/lib/features/lobby/presentation/lobby_*.dart",
            "frontend/lib/features/lobby/domain/*.dart",
            "frontend/lib/features/lobby/data/lobby_service.dart",
            "frontend/lib/core/requests/player_request.dart",
            "frontend/lib/core/healing/healing.dart",
        ],
        "tests": [
            "frontend/test/features/lobby/presentation/lobby_*_test.dart",
            "frontend/test/features/lobby/presentation/settings_lane*_test.dart",
            "frontend/test/features/lobby/presentation/practice_players_test.dart",
            "frontend/test/features/lobby/presentation/setup_page_test.dart",
            "frontend/test/features/lobby/presentation/read_failing_test.dart",
            "frontend/test/features/lobby/presentation/answers_used_test.dart",
            "frontend/test/features/lobby/domain/*_test.dart",
            "frontend/test/features/lobby/data/*_test.dart",
        ],
        "model": "docs/dev/models/phone/lobby",
        "rules": [
            (APP_RULES, "section", "Requests"),
            (MODELS, "section", "When"),
            (LOBBY_MODEL, "section", "Files"),
            (LOBBY_MODEL, "section", "Rules"),
            (LOBBY_MODEL, "section", "The rules the host can rely on"),
            (LOBBY_MODEL, "see", "How the gaps closed"),
        ],
        "app_rules": True,
    },
    "outbox": {
        "what": "The game on the phone: every tap through the one Outbox, the "
        "stage requests, `/me/` and the socket.",
        "files": [
            "frontend/lib/features/game/presentation/outbox.dart",
            "frontend/lib/features/game/presentation/live_game*.dart",
            "frontend/lib/features/game/presentation/game_socket.dart",
            "frontend/lib/features/game/data/*.dart",
            "frontend/lib/features/game/domain/game_me.dart",
            "frontend/lib/features/game/domain/screen_table.dart",
            "frontend/lib/core/requests/player_request.dart",
            "frontend/lib/core/websocket/*.dart",
        ],
        "tests": [
            "frontend/test/features/game/presentation/live_game*_test.dart",
            "frontend/test/features/game/presentation/waits_and_busy_test.dart",
            "frontend/test/features/game/data/*_test.dart",
            "frontend/test/features/game/domain/*_test.dart",
        ],
        "model": "docs/dev/models/phone",
        "rules": [
            (APP_RULES, "bullet", "A tap puts its button down at once"),
            (APP_RULES, "bullet", "Every such tap goes through the one"),
            (APP_RULES, "section", "Requests"),
            (MODELS, "section", "When"),
        ],
        "app_rules": True,
    },
    "design-system": {
        "what": "The kit every screen is built from: the primitives, the skin, "
        "the two dresses.",
        "files": [
            "frontend/lib/design_system/primitives/*.dart",
            "frontend/lib/design_system/skin/*.dart",
            "frontend/lib/design_system/layout/*.dart",
        ],
        "tests": [
            "frontend/test/design_system/primitives/*_test.dart",
            "frontend/test/design_system/skin/*_test.dart",
        ],
        "model": None,
        "rules": [
            (APP_RULES, "bullet", "Values from the skin"),
            (APP_RULES, "bullet", "Reading floor"),
            (APP_RULES, "section", "Main buttons"),
            (APP_RULES, "section", "The dress"),
            (KIT, "see", "The skin: one look, values from the skin"),
        ],
        "app_rules": True,
    },
    "copy": {
        "what": "Every word a player reads: the copy library, its types "
        "(`Words`, `Template`) and the rules that hold the words.",
        "files": [
            "frontend/lib/design_system/copy/*.dart",
            "tool/copy_page.py",
            "tool/words_added.py",
        ],
        "tests": ["frontend/test/design_system/copy/*.dart"],
        "model": None,
        "rules": [
            (APP_RULES, "bullet", "Words"),
            ("docs/specs/frontend/first-time-play.md", "see", "1."),
        ],
        "app_rules": True,
    },
    "models": {
        "what": "The model-checked slices of ordering and concurrency logic "
        "(the server's stages, the phone's queues).",
        "files": [
            "docs/dev/models/README.md",
            "docs/dev/models/*/README.md",
            "docs/dev/models/*/*.tla",
            "docs/dev/models/phone/*/*.tla",
            "docs/dev/models/phone/*/README.md",
        ],
        "tests": [],
        "model": "docs/dev/models",
        "rules": [
            (MODELS, "section", "When"),
            (MODELS, "section", "How"),
            (MODELS, "section", "Models"),
        ],
    },
    "tool": {
        "what": "The tools, hooks and guardrails: `tool/`, `.claude/hooks/`, "
        "`.claude/guardrails/` (the checks every agent runs into).",
        "files": [
            "tool/*.py",
            "tool/*.sh",
            ".claude/hooks/*.py",
            ".claude/hooks/*.sh",
            ".claude/hooks/lib/*.sh",
            ".claude/hooks/git/*",
            ".claude/guardrails/*.py",
        ],
        "tests": [
            ".claude/guardrails/tests/test_*.py",
            ".claude/hooks/test_gate_routing.sh",
        ],
        "model": None,
        "rules": [
            (ARCH, "paragraph", "A rule holds per change."),
            (ARCH, "paragraph", "File sizes."),
            (ARCH, "paragraph", "Guards."),
            (ARCH, "paragraph", "As GitHub's backend job runs it."),
            (ARCH, "section", "Adding a check"),
            (ARCH, "section", "Deleting a check"),
            (ARCH, "see", "The commit gate"),
            (ARCH, "see", "Claude Code hooks"),
        ],
    },
    "server": {
        "what": "The Django server: the lobby in `apps.core`, the game in "
        "`apps.onuw`, its payloads and migrations. It is LIVE.",
        "files": [
            "backend/apps/core/*.py",
            "backend/apps/onuw/*.py",
            "backend/apps/onuw/engine/*.py",
        ],
        "tests": ["backend/tests/**/test_*.py"],
        "model": "docs/dev/models/night2",
        "endpoints": True,
        "rules": [
            (DEPLOY, "section", "Deploy-safe changes"),
        ],
        "also": [
            "docs/specs/onuw/api-contract-v2.md: the owner of who may see what",
            "contract_samples/: the payloads tests use; `just samples` re-records them",
        ],
    },
}

COMMANDS = """\
  just piece-check          while building: fast checks + only the tests this change reaches
  just handover <file>      LAST, the only way to hand over; what piece-check passed is not run again
  just brief                every brief there is (screens and areas)
  just heavy --status [job] the heavy queue, or one job: queued behind how many, running, done
"""

# Said in every brief, once: the shape a builder hands back in (no narrative).
HANDBACK = """\
Hand over with `just handover <file>`, then reply in five short lists, nothing else:
done / not done / decided on my own / follow-ups / guard files edited (each with why).
A new check: docs/claude-architecture.md, "Adding a check" says when one is accepted."""

# Said in every brief: helpers burned half their steps polling a queued job.
WAITING = """\
A long check (whole test runs, screens, models, gate-full, piece-check's slow steps) is a job:
it returns at once with its name. Carry on, then ask once at the end: `just heavy --ask <job>`
answers under 4.5 minutes (exit 3: ask again). `just handover`: hand back on exit 3.
Your own script: `just heavy --start`. Never poll (a hook refuses it)."""


def files_of(globs: list[str]) -> list[str]:
    """The tracked-looking files the globs match, generated code left out."""
    found = set()
    for pattern in globs:
        for path in ROOT.glob(pattern):
            if path.is_file() and not path.name.endswith((".g.dart", ".freezed.dart")):
                found.add(str(path.relative_to(ROOT)))
    return sorted(found)


def rule_text(document: str, kind: str, start: str) -> tuple[int, str] | None:
    """(line, text) of the rule in the document, or None when it is not there."""
    lines = DOCS.text(document).splitlines()
    if kind == "bullet":
        for i, line in enumerate(lines):
            if line.startswith(f"- **{start}"):
                end = i + 1
                while end < len(lines) and lines[end].startswith("  "):
                    end += 1
                return i + 1, "\n".join(lines[i:end])
        return None
    if kind == "paragraph":
        for i, line in enumerate(lines):
            if line.startswith(f"**{start}"):
                end = i + 1
                while end < len(lines) and lines[end].strip():
                    end += 1
                return i + 1, "\n".join(lines[i:end])
        return None
    for i, line in enumerate(lines):
        if line.startswith("#") and line.lstrip("#").strip().startswith(start):
            if kind == "see":
                return i + 1, line.strip()
            depth = len(line) - len(line.lstrip("#"))
            end = i + 1
            while end < len(lines) and not (
                lines[end].startswith("#")
                and len(lines[end]) - len(lines[end].lstrip("#")) <= depth
            ):
                end += 1
            return i + 1, "\n".join(lines[i:end]).rstrip()
    return None


def listing() -> str:
    width = max(len(name) for name in AREAS)
    return "\n".join(
        f"  {name:<{width}}  {area['what']}" for name, area in AREAS.items()
    )


def size(path: str) -> str:
    lines = len((ROOT / path).read_text(errors="replace").splitlines())
    flag = (
        "  OVER THE LIMIT: may shrink, never grow"
        if lines > LIMIT
        else ("  near the limit" if lines > LIMIT - 60 else "")
    )
    return f"{lines:4d} lines  {path}{flag}"


MANY = 40


def listed(paths: list[str], line) -> str:
    """One line a file; past MANY, a line a folder, and only the files at the limit."""
    if len(paths) <= MANY:
        return "\n".join("  " + line(p) for p in paths)
    folders: dict[str, int] = {}
    for path in paths:
        folder = path.rsplit("/", 1)[0]
        folders[folder] = folders.get(folder, 0) + 1
    out = [
        f"  {count:3d} files  {folder}/" for folder, count in sorted(folders.items())
    ]
    flagged = [
        line(p) for p in paths if line(p).endswith(("never grow", "near the limit"))
    ]
    return "\n".join(out + [f"  {f}" for f in flagged])


# What each list an area's brief makes from code may cost, in tokens (counted by
# tool/context_budget.py, which measures without listing files).
CODE_CAPS = {"files": 700, "model": 150, "endpoints": 900, "tests": 500, "others": 200}


def brief(name: str, others_in, code: bool = True) -> str:
    """The brief of area `name`. `others_in` is tool/brief.py's (who else is in
    files). Without `code`, only what is quoted from documents (the budget's measure)."""
    out = doc_part(name)
    if code:
        out += code_part(name, others_in)
    out.append("\n## Commands\n\n" + COMMANDS)
    out.append("## Waiting\n\n" + WAITING + "\n")
    out.append("## Handing back\n\n" + HANDBACK + "\n")
    return "\n".join(out)


def doc_part(name: str) -> list[str]:
    """The part of an area's brief quoted from documents: its rules."""
    area = AREAS[name]
    look = today(DOCS.text("docs/dev/status.md")) if name == "design-system" else ""
    out = [
        f"# Brief: {name}\n",
        *([look] if look else []),
        area["what"] + "\n",
        "Everything below is copied from the sources named. Read the source before changing what it says.\n",
        "## The rules that bite here\n",
    ]
    for document, kind, start in area["rules"]:
        found = rule_text(document, kind, start)
        if found is None:
            out.append(
                f"({document}: no '{start}' any more; tell whoever keeps tool/brief_areas.py)\n"
            )
            continue
        line, text = found
        if kind == "see":
            out.append(f"Read: {document}:{line}  {text}\n")
        else:
            out.append(f"({document}:{line})\n\n{text}\n")
    if area.get("also"):
        out += [f"Also read: {line}\n" for line in area["also"]]
    if area.get("app_rules"):  # the ones the bullets above do not already quote
        out += app_rules("\n".join(out))
    return out


def code_part(name: str, others_in) -> list[str]:
    """The part made from the tree: files, the model slice, tests, who else.
    Each list is capped (CODE_CAPS)."""
    area = AREAS[name]
    files = files_of(area["files"])
    out = [f"## Files ({len(files)})\n"]
    out += [*capped(listed(files, size).splitlines(), CODE_CAPS["files"]), ""]
    if area["model"]:
        model = ROOT / area["model"]
        slices = sorted(
            str(p.relative_to(ROOT))
            for p in [
                *model.glob("*.tla"),
                *model.glob("README.md"),
                *model.glob("*.sh"),
            ]
        )
        out.append(f"## The model ({area['model']})\n")
        out.append(
            "Ordering or concurrency logic here is model-checked: change the model with the code"
            " (docs/dev/models/README.md says when and how).\n"
        )
        out += [*capped([f"  {p}" for p in slices], CODE_CAPS["model"]), ""]
    if area.get("endpoints"):
        out.append("## Where each endpoint is built (from the URL files)\n")
        out += [
            *capped(endpoints(), CODE_CAPS["endpoints"], "read backend/apps/*/urls.py"),
            "",
        ]
    tests = files_of(area["tests"])
    out.append(f"## Tests ({len(tests)})\n")
    listing = listed(tests, lambda p: p) or "  (none of its own)"
    out += [*capped(listing.splitlines(), CODE_CAPS["tests"]), ""]
    out.append("## Who else is in these files (branches on the remote, not merged)\n")
    others = others_in(set(files))
    lines = [f"  {branch}: " + ", ".join(theirs) for branch, theirs in others.items()]
    out += capped(lines or ["Nobody."], CODE_CAPS["others"])
    return out


def endpoints() -> list[str]:
    """`  /api/onuw/me/  views_read.MeView  backend/apps/onuw/views_read.py`, one an endpoint."""
    mounts = {
        app: prefix
        for prefix, app in re.findall(
            r'path\("([^"]*)", include\("apps\.(\w+)\.urls"\)',
            (ROOT / "backend/config/urls.py").read_text(),
        )
    }
    out = []
    for app, prefix in mounts.items():
        text = (ROOT / f"backend/apps/{app}/urls.py").read_text()
        for route, module, view in re.findall(
            r'path\(\s*"([^"]*)",\s*(\w+)\.(\w+)\.as_view\(', text
        ):
            where = (
                f"backend/apps/{app}/{module}.py"
                if module != "LobbyPlayAgainView"
                else ""
            )
            out.append(f"  /{prefix}{route}  {module}.{view}  {where}")
    return out
