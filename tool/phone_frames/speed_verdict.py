#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Is a change faster or slower on a phone? One command, one verdict per moment.

    just speed-verdict <base> [<head>] [--moments a,b] [--runs N] [--cpu C] [--out dir]
    just speed-verdict --list                      the moments, from the script itself
    just speed-verdict origin/main --require-targets --table eight --guest
    just speed-verdict HEAD HEAD --base-env PHONE_FRAMES_BUILD=js
                                                   one checkout, two builds

`base` and `head` are git refs; `head` defaults to this working tree (uncommitted
changes and all). Each ref gets a checkout of its own (a cached worktree), its app built
once (as phone-frames builds it) and its own server. The game is played by THIS tree's
phone-frames (one instrument for both sides): first a map pass per side, then the
measured runs, alternated A B B A A B ..., N a side, so a machine that slows down over
the hour slows both sides alike. The whole command holds every slot of the heavy queue
(`tool/heavy.py --alone`): no test suite or build runs beside it. So a default verdict
stops every other builder's heavy work for about 34 minutes: run it when the machine is
free, never as a routine step of a piece. Without `--alone` its numbers are not proved
honest: other jobs' load lands on random runs, and no same-code runs were taken that way.

Per moment it prints better / level / worse, the median and range of each side and
the gap, under one rule (verdict.RULE); "level" says no measurable difference. Then
one line across all moments (verdict.across: how many lean each way, and the odds)
and one sentence for the owner, and the same in `verdict.json` and `verdict.md` beside the
runs. A run whose step was lost (moments.Lost: a hold that did not register, a tap that
sent nothing, an answer that never came) keeps no number from that step on, and is
replaced once a side; a moment still short of N numbers a side is "not measured", with
the reason. Exit 0 when every moment asked for was measured, whatever the verdict;
1 when one was not; 2 when a side could not be built or played at all.
--require-targets also requires a full game over the controlled API link,
complete attempts on both sides and a passing absolute score on every head run.
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import api_link  # noqa: E402
import bench_sources  # noqa: E402
import lab_vitals  # noqa: E402
import script  # noqa: E402
import verdict  # noqa: E402
from checks import count_action  # noqa: E402

# Same code on both sides (13 runs of main, every split): at 3 a side a verdict called
# something in 33% of them, at 4 in 5.2%, at 5 in 0.8% (verdict.py's docstring; all of
# the JavaScript build, not measured again on the WebAssembly one, the default now). A
# default verdict is about 34 min of the whole heavy queue (8 runs of 4 min, a build and
# a map pass); `--moments` of a few, the cheapest that holds, ends each run early.
DEFAULT_RUNS = 4
DEFAULT_GAMES = 1
OUTPUT = re.compile(
    r"verdict\.(?:json|md)|(?:base|head)(?:\.map\.(?:json|log)"
    r"|\d+\.(?:json|log|raw\.json|md|lost\.jpg|lost\.answer\.png))"
)
SCOPE = (
    "Taps measure first control feedback. Ready and Vote also compare the later"
    " of a successful reply and a verified visible count (tap.answer_ms)."
    " The server must store the intended action. These separate readings share a"
    " gesture and are excluded from the direction count. See tool/phone_frames/bar.py."
)


def options():
    a = argparse.ArgumentParser(
        prog="just speed-verdict", description=__doc__.split("\n\n")[0]
    )
    a.add_argument("base", nargs="?", help="the ref to compare against (origin/main)")
    a.add_argument("head", nargs="?", help="the ref measured (default: this tree)")
    a.add_argument("--moments", default="", help="only these (parts of names, a,b)")
    a.add_argument(
        "--table", choices=script.TABLES, help="which role mix to play (four)"
    )
    lab_vitals.add_option(a)
    a.add_argument("--guest", action="store_true", help="play the invited seat")
    a.add_argument("--runs", type=int, default=DEFAULT_RUNS, help="runs a side")
    a.add_argument("--games", type=int, default=DEFAULT_GAMES, help="games (1 to 3)")
    a.add_argument("--cpu", type=float, default=4, help="CPU slowdown (4)")
    a.add_argument(
        "--api-link", action="store_true", help="delay local HTTP and WebSocket traffic"
    )
    a.add_argument(
        "--require-targets",
        action="store_true",
        help="enable --api-link and fail on incomplete attempts or missed head targets",
    )
    a.add_argument(
        "--out", default="", help="directory free of prior verdicts and runs"
    )
    a.add_argument("--list", action="store_true", help="print the moments and stop")
    for side in ("base", "head"):
        a.add_argument(
            f"--{side}-env",
            action="append",
            default=[],
            metavar="NAME=value",
            help=f"set for {side}'s build and runs only (again for more), e.g."
            " PHONE_FRAMES_BUILD=js (build_kind.sh's settings)",
        )
    return a


def env_of(items):
    """{NAME: value} from --base-env/--head-env's NAME=value items."""
    out = {}
    for item in items:
        name, eq, value = item.partition("=")
        if not eq or not name:
            raise SystemExit(f"[speed-verdict] {item!r} is not NAME=value")
        out[name] = value
    return out


def git(*args, cwd=ROOT):
    return subprocess.run(
        ["git", *args], cwd=cwd, capture_output=True, text=True, check=True
    ).stdout.strip()


def commit(ref):
    try:
        return git("rev-parse", "--verify", f"{ref}^{{commit}}")
    except subprocess.CalledProcessError:
        raise SystemExit(
            f"[speed-verdict] {ref!r} is not a commit here (git fetch?)"
        ) from None


def cache_dir():
    return Path(
        os.environ.get("SPEED_VERDICT_DIR")
        or Path.home() / ".cache" / "midnight-village" / "speed-verdict"
    )


def checkout(sha):
    """A worktree of `sha` of its own (kept, so its build is reused next time)."""
    place = cache_dir() / sha[:12]
    if place.exists():
        try:
            if git("rev-parse", "HEAD", cwd=place) == sha:
                return place
        except subprocess.CalledProcessError:
            pass
        git("worktree", "remove", "--force", str(place))
    place.parent.mkdir(parents=True, exist_ok=True)
    git("worktree", "prune")
    git("worktree", "add", "--detach", "--force", str(place), sha)
    return place


def port_for(place):
    """A port that stays the same for a checkout (its build names the server's port,
    so a new port is a new build), or a free one when that is taken."""
    preferred = (
        20000
        + int(hashlib.sha1(str(place).encode(), usedforsecurity=False).hexdigest(), 16)
        % 9000
    )
    for port in (preferred, 0):
        s = socket.socket()
        try:
            s.bind(("127.0.0.1", port))
            return s.getsockname()[1]
        except OSError:
            continue
        finally:
            s.close()
    raise SystemExit("[speed-verdict] no free port")


class Side:
    def __init__(self, label, ref, sha, place, env=None):
        self.env = env or {}
        if self.env:
            label += " with " + " ".join(f"{k}={v}" for k, v in self.env.items())
        self.label, self.ref, self.sha, self.place = label, ref, sha, place
        self.port = port_for(place)
        self.runs = []

    def describe(self):
        out = {"ref": self.ref, "commit": self.sha, "checkout": str(self.place)}
        return {**out, "env": self.env} if self.env else out

    def same_build(self, other):
        return self.place == other.place and self.env == other.env


def phone_frames(side, out, name, extra):
    """One call of run.sh for a side: (exit code, the json it wrote or None, its log)."""
    env = {
        **os.environ,
        **side.env,
        "PHONE_FRAMES_FRONTEND": str(side.place / "frontend"),
        "PHONE_FRAMES_BACKEND": str(side.place),
        "PHONE_FRAMES_PORT": str(side.port),
    }
    log = out / f"{name}.log"
    with open(log, "w") as f:
        code = subprocess.run(
            [str(HERE / "run.sh"), *extra], cwd=ROOT, env=env, stdout=f, stderr=f
        ).returncode
    got = out / f"{name}.json"
    result = None
    if code in (0, 3) and got.is_file():
        try:
            result = json.loads(got.read_text())
        except json.JSONDecodeError:
            with log.open("a") as f:
                print(f"Invalid JSON in {got}", file=f)
    return code, result, log


def tail(log, lines=6):
    text = [x for x in log.read_text().splitlines() if x.strip()]
    return " | ".join(text[-lines:])


def values(result, chosen):
    """Each moment's number in one run: a tap's first control feedback, an
    event's first change, a cold load's content."""
    rows = {r["name"]: r for r in result["rows"]}
    out = {}
    for m in chosen:
        if m["name"] == (result.get("lost") or {}).get("at"):
            break
        r = rows.get(m["name"])
        if r is None:
            continue
        if m["kind"] == "tap":
            out[m["name"]] = (r.get("tap") or {}).get("first_ms")
        elif m["kind"] == "event":
            first = r.get("first_change_ms")
            out[m["name"]] = _first_step(r) if first is None else first
        else:
            out[m["name"]] = r.get("content_ms")
    return out


def failure(code, result, log):
    """Exit 3 keeps only the checked prefix. Older files had no summary fields."""
    if (
        not isinstance(result, dict)
        or not isinstance(result.get("rows"), list)
        or code not in (0, 3)
        or (code == 3 and not result.get("lost"))
    ):
        return f"exit {code}: {tail(log, 3)}"
    if result.get("gave_up") or any(r.get("gave_up") for r in result["rows"]):
        return "a wait gave up"
    reason = result.get("summary_unavailable")
    if result.get("lost") and reason in (None, "a step was lost"):
        return None
    if reason or not result.get("summary", True) or not result["rows"]:
        return reason or "no usable measurements"
    return None


def _first_step(row):
    steps = row.get("steps") or []
    return steps[0][0] if steps else None


def write(path, data):
    path.write_text(json.dumps(data, indent=1) + "\n")


def exit_code(rows):
    return 1 if any(r["verdict"] == "not measured" for r in rows) else 0


def score_attempt(run, result, linked, vitals=False):
    """Keep the absolute score of every attempt, including one later replaced."""
    rating = result.get("bar") if isinstance(result, dict) else None
    rating = rating if isinstance(rating, dict) else {}
    checks = rating.get("checks", {})
    run["confirmations"] = {}
    status = rating.get("status") or "unscored"
    if run["failed"] or run["lost"]:
        status = "failed" if run["failed"] else "lost"
    elif linked and (
        result.get("api_link") != api_link.MODE or api_link.problem(result)
    ):
        status = "invalid link"
    else:
        if status in ("pass", "partial", "miss"):
            for key in ("vote_ms", "ready_ms"):
                run["confirmations"].update(checks.get(key, {}).get("by_moment", {}))
        if vitals and (
            not isinstance(result, dict)
            or result.get("lab_vitals") is not True
            or not lab_vitals.complete(result, checks)
        ):
            status = "missing Web Vitals"
    if vitals and isinstance(result, dict):
        run["lab_vitals"] = (result.get("summary") or {}).get("lab_vitals_by_page")
    run["targets"] = {
        "status": status,
        "reason": rating.get("reason", ""),
        "misses": [k for k, c in checks.items() if c.get("misses")],
        "missing": [k for k, c in checks.items() if c.get("missing")],
    }


def confirmations(chosen, pool, runs):
    actions = [dict(m, kind="confirmation") for m in chosen if count_action(m["name"])]

    def readings(label):
        return [dict(r, values=r["confirmations"]) for r in pool[label]]

    return verdict.compare(actions, readings("base"), readings("head"), runs)


def order(runs):
    """A B B A A B ...: a drift over the hour falls on both sides alike."""
    out = []
    for i in range(runs):
        out += ["base", "head"] if i % 2 == 0 else ["head", "base"]
    return out


def main(argv):
    args = options().parse_args(argv)
    table = args.table or "four"
    if args.list:
        try:
            print(script.describe(args.table, args.guest))
            return 0
        except LookupError as e:
            print(f"[speed-verdict] {e}", file=sys.stderr)
            return 2
    if not args.base:
        options().print_usage(sys.stderr)
        print("[speed-verdict] name a base ref (origin/main)", file=sys.stderr)
        return 2
    try:
        if args.vitals_js is not None:
            lab_vitals.bundle_at(args.vitals_js)
        available = 1 if args.guest else len(script.TABLES[table].games)
        if not args.moments and not 1 <= args.games <= available:
            raise LookupError(f"This seat supports 1 to {available} games.")
        chosen, games = script.pick(args.moments, args.games, table, guest=args.guest)
    except LookupError as e:
        print(f"[speed-verdict] {e}", file=sys.stderr)
        return 2
    if args.runs < 2:
        print("[speed-verdict] a verdict needs at least 2 runs a side", file=sys.stderr)
        return 2
    if args.require_targets and args.moments:
        print(
            "[speed-verdict] --require-targets needs the whole game. Omit --moments.",
            file=sys.stderr,
        )
        return 2
    base_env, head_env = env_of(args.base_env), env_of(args.head_env)
    when = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    out = Path(
        args.out or ROOT / "frontend" / "build" / "speed_verdict" / when
    ).resolve()
    # --map-only reads existing --boxes instead of regenerating them. Check both
    # before queuing and once we own the queue, before touching any prior files.
    if out.is_dir():
        for path in out.iterdir():
            if OUTPUT.fullmatch(path.name):
                print(
                    f"[speed-verdict] {path} already exists. Choose a fresh --out directory.",
                    file=sys.stderr,
                )
                return 2
    if not os.environ.get("HEAVY_SLOT"):
        # Every slot of the heavy queue for the whole verdict: nothing runs beside it.
        heavy = [sys.executable, str(ROOT / "tool" / "heavy.py"), "--alone"]
        heavy += ["--name", "speed-verdict", "--", sys.executable, __file__, *argv]
        os.execv(sys.executable, heavy)
    for m in chosen:
        m["plain"] = script.plain(m["name"])
    started = time.monotonic()
    base_sha = commit(args.base)
    base = Side(
        f"{args.base} ({base_sha[:7]})",
        args.base,
        base_sha,
        checkout(base_sha),
        base_env,
    )
    if args.head:
        head_sha = commit(args.head)
        head = Side(
            f"{args.head} ({head_sha[:7]})",
            args.head,
            head_sha,
            checkout(head_sha),
            head_env,
        )
    else:
        head_sha = git("rev-parse", "HEAD")
        dirty = " + changes" if git("status", "--porcelain") else ""
        head = Side(
            f"this tree ({head_sha[:7]}{dirty})",
            "working tree",
            head_sha,
            ROOT,
            head_env,
        )
    out.mkdir(parents=True, exist_ok=True)
    sides = {"base": base, "head": head}
    frozen = (
        bench_sources.freeze(ROOT, sides.values()) if args.require_targets else None
    )
    common = ["--cpu", str(args.cpu), "--games", str(games), "--table", table]
    if args.vitals_js:
        common += ["--vitals-js", args.vitals_js]
    if args.guest:
        common.append("--guest")
    linked = args.api_link or args.require_targets
    if linked:
        common.append("--api-link")
    if args.moments:
        common += ["--moments", ",".join(m["name"] for m in chosen)]
    print(f"[speed-verdict] base {base.label}, head {head.label}", flush=True)
    print(
        f"[speed-verdict] {len(chosen)} moments, {args.runs} runs a side, CPU {args.cpu}x;"
        f" runs and logs in {out}",
        flush=True,
    )
    # Each side once: its build (cached by content) and its map pass.
    for label, side in sides.items():
        maps = out / f"{label}.map.json"
        if side is head and base.same_build(head):
            maps.write_text((out / "base.map.json").read_text())
            continue
        print(f"[speed-verdict] {label}: build and map pass", flush=True)
        code, mapped, log = phone_frames(
            side, out, f"{label}.map", [*common, "--boxes", str(maps), "--map-only"]
        )
        if frozen:
            frozen()
        if code != 0 or not isinstance(mapped, dict) or not maps.exists():
            print(
                f"[speed-verdict] {label} ({side.label}) could not be built or played:"
                f" {tail(log)}\n  the whole log: {log}",
                file=sys.stderr,
            )
            return 2
    plan = order(args.runs)
    done = []
    spare = {"base": 1, "head": 1}
    i = 0
    while i < len(plan):
        label = plan[i]
        side = sides[label]
        n = sum(1 for x in plan[: i + 1] if x == label)
        name = f"{label}{n}"
        t0 = time.monotonic()
        code, result, log = phone_frames(
            side,
            out,
            name,
            [
                *common,
                "--boxes",
                str(out / f"{label}.map.json"),
                "--out",
                str(out / f"{name}.json"),
            ],
        )
        if frozen:
            frozen()
        took = time.monotonic() - t0
        run: dict[str, Any] = {
            "name": name,
            "code": code,
            "seconds": round(took),
            "lost": None,
            "failed": None,
        }
        if problem := failure(code, result, log):
            run["failed"] = f"run {name} failed: {problem}"
            run["values"] = {}
        else:
            run["lost"] = result.get("lost")
            run["values"] = values(result, chosen)
        score_attempt(run, result, linked, bool(args.vitals_js))
        side.runs.append(run)
        done.append(name)
        said = "measured" if not (run["lost"] or run["failed"]) else "LOST"
        print(f"[speed-verdict] {name}: {said} in {took / 60:.1f} min", flush=True)
        if run["lost"] or run["failed"]:
            lost = run["lost"] or {}
            why = run["failed"] or f"lost at {lost.get('at')!r}: {lost.get('why')}"
            print(f"  {why}\n  log: {log}", file=sys.stderr, flush=True)
            if spare[label]:
                spare[label] -= 1
                plan.append(label)
                print(f"  one more {label} run replaces it", flush=True)
        i += 1
    good = {
        k: [r for r in s.runs if not (r["lost"] or r["failed"])]
        for k, s in sides.items()
    }
    # A lost run still counts for the moments it measured before it was lost.
    pool = {
        k: sorted(s.runs, key=lambda r: bool(r["lost"] or r["failed"]))
        for k, s in sides.items()
    }
    rows = verdict.compare(chosen, pool["base"], pool["head"], args.runs)
    answers = confirmations(chosen, pool, args.runs)
    passed, targets = verdict.target_summary(sides)
    passed = passed and not exit_code(rows + answers)
    text = verdict.table(rows, base.label, head.label)
    said = "Initial response · " + verdict.sentence(rows)
    if answers:
        text += "\n\n" + verdict.table(answers, base.label, head.label)
        said += "\nReady and Vote · " + verdict.sentence(answers)
    if args.require_targets:
        decision = "passed" if passed else "failed"
        targets += f"\nCandidate check {decision} for {table} as " + (
            "guest" if args.guest else "host"
        )
    else:
        targets += "\nExit status covers initial responses only. Use --require-targets for the full check."
    said += "\n" + targets
    if args.vitals_js:
        for side in sides.values():
            for run in side.runs:
                pages = lab_vitals.describe(run.get("lab_vitals"))
                said += f"\n{run['name']} · " + (
                    "\n".join(pages) or "Web Vitals unavailable"
                )
    lean = verdict.across(rows)
    leans = f"\n\n{lean['line']}" if lean["line"] else ""
    minutes = (time.monotonic() - started) / 60
    print()
    print(text)
    scope = SCOPE + (
        " Lab Web Vitals requested." if args.vitals_js else " Web Vitals not measured."
    )
    print(f"\n{scope}")
    print(f"\nRule: {verdict.RULE}.{leans}")
    print(f"\n{said}")
    print(
        f"\n[speed-verdict] {minutes:.0f} min; {len(good['base'])}+{len(good['head'])}"
        f" whole runs; verdict in {out / 'verdict.json'}"
    )
    result = {
        "base": base.describe(),
        "head": head.describe(),
        "cpu": args.cpu,
        "games": games,
        "table": table,
        "guest": args.guest,
        "runs_a_side": args.runs,
        "order": done,
        "rule": verdict.RULE,
        "scope": scope,
        "lab_vitals": bool(args.vitals_js),
        "rows": rows,
        "confirmations": answers,
        "target_summary": targets,
        "require_targets": args.require_targets,
        "api_link": linked,
        "targets_met": passed,
        "across": lean,
        "sentence": said,
        "minutes": round(minutes, 1),
        "runs": {k: s.runs for k, s in sides.items()},
    }
    write(out / "verdict.json", result)
    (out / "verdict.md").write_text(
        f"base {base.label}, head {head.label}, {args.runs} runs a side, CPU {args.cpu}x\n\n"
        f"```\n{text}\n```\n\n{scope}\n\nRule: {verdict.RULE}.{leans}\n\n{said}\n"
    )
    return int(not passed) if args.require_targets else exit_code(rows)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
