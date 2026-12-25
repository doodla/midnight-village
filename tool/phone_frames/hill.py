"""How the app feels in Chrome on a phone, moment by moment (`just hill`).

Plays whole games on the build players get (WebAssembly, cross-origin isolated: a game
whose page says otherwise is no number), 411 wide, processor slowed 4x, at five and at
ten players; each game its own browser, server and database, and the same game every
time. Prints each moment's longest gap, touch and pictures on time, worst first, as the
median and range of the games, and writes hill.json. What each word means, and which of
the bench's steps is in which moment: hill_score.py.

It opens the app too, as often: first and second visit (tool/chrome_bench/openings.py).
One more game a table is played with every drawing call counted: its times are not used.
A lost game is played once more, said, never replaced for its number; the first two both
lost stop the table.
`--tables eight` is a table of its own with one moment more, "set-up": ten quick taps on
roles before its game, and from each tap to the next picture (quick_taps.py).
`--moments "card,night pick"` ends each game after the last of them and scores only them.
`--sides <checkout A> <checkout B>` plays two builds in turns (A B B A ...), each on its
own app and server, and says of each moment whether B is better, worse or no different
(hill_sides.py; `--on` names the measure before the run). One checkout twice: the noise.
`--twice` plays each game twice on one page and sets each moment's first time beside its
second (hill_twice.py); `--trace` adds a traced game, for what was compiled.
`--scene` plays a page that has its own entry point, without a server: hill_scene.py.
`--again <folder>` prints a folder's games once more, playing nothing.
Exit 0 every game counted, 3 fewer than asked, 2 none.
"""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

import hill_score as hill
import hill_sides as sides
import hill_twice as twice

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PORT = "8931"  # pinned: a new port is a new build
# As run.sh.
NEEDS = [
    "--with",
    "playwright==1.65.3",
    "--with",
    "httpx==0.29.0",
    "--with",
    "pillow==12.3.0",
]
COUNTING = 2  # counting games a side, so their figures have a range too


def options(argv):
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--games", type=int, default=5, help="games a table (5)")
    a.add_argument(
        "--tables",
        default="five,ten,openings",
        help="what to play: five, ten, openings (the app opened, first and second visit),"
        " eight (only when named: the set-up's ten quick taps, then a game of eight)",
    )
    a.add_argument("--cpu", default="4", help="processor slowdown (4)")
    a.add_argument("--out", default="", help="folder (frontend/build/hill)")
    a.add_argument("--again", default="", help="a folder's games, printed again")
    a.add_argument(
        "--moments",
        default="",
        help="only these of the score's moments, by comma: "
        + ", ".join(n for n, _, _ in hill.MOMENTS),
    )
    a.add_argument(
        "--sides", nargs=2, metavar=("A", "B"), help="two checkouts, in turns"
    )
    a.add_argument(
        "--on",
        default="work_ms",
        choices=list(sides.JUDGED),
        help="the measure two sides are judged on, named before the run (work_ms)",
    )
    a.add_argument(
        "--twice",
        action="store_true",
        help="each game, Play again and the same game on the same page: each moment's"
        " first time beside its second (no openings, no counting game)",
    )
    a.add_argument(
        "--trace",
        action="store_true",
        help="with --twice: one traced game more a table, for what was compiled in each"
        " moment's longest stretch",
    )
    args = a.parse_args(argv)
    if args.trace and not args.twice:
        a.error("--trace goes with --twice")
    if args.twice and args.sides:
        a.error("--twice plays one build: not with --sides")
    try:
        for table in args.tables.split(","):
            if table and table != "openings":
                asked = hill.wanted(args.moments, table)
                if args.twice and not set(asked) - set(hill.ONCE):
                    a.error(f"{', '.join(asked)}: played once, so there is no second")
    except LookupError as e:
        a.error(str(e))
    for place in args.sides or []:
        if not (Path(place) / "frontend" / "pubspec.yaml").exists():
            a.error(f"{place} is no checkout: it has no frontend/pubspec.yaml")
    return args


def tables_of(args):
    tables = [t for t in args.tables.split(",") if t]
    return [t for t in tables if not (args.twice and t == "openings")]


def play(out, table, name, *more, place=None):
    """One game by run.sh: its exit code. Its log is beside its file. `place`: the
    checkout whose app and server are played (this one)."""
    env = {"PHONE_FRAMES_PORT": PORT, **os.environ}
    env["PHONE_FRAMES_DRIVER"] = str(HERE / "hill_game.py")
    if place:
        env["PHONE_FRAMES_FRONTEND"] = str(Path(place).resolve() / "frontend")
        env["PHONE_FRAMES_BACKEND"] = str(Path(place).resolve())
    with open(out / f"{table}-{name}.log", "w") as log:
        return subprocess.run(
            [str(HERE / "run.sh"), "--table", table, "--boxes",
             str(out / f"{table}-map.json"), *more],
            cwd=ROOT, env=env, stdout=log, stderr=log, check=False,
        ).returncode  # fmt: skip


def last_words(out, table, name):
    lines = (out / f"{table}-{name}.log").read_text().strip().splitlines()
    return " / ".join(lines[-2:])


class Side:
    """A build's games at one table: where they are kept, and how many were lost."""

    def __init__(self, out, table, args, place=None):
        self.out, self.table, self.args, self.place = out, table, args, place
        self.said = f"{table} {out.name}" if place else table
        self.n, self.lost, self.spare = 0, 0, 1
        self.asked = ["--moments", args.moments] + ["--twice"] * args.twice
        self.more = ["--cpu", args.cpu, *self.asked]
        out.mkdir(parents=True, exist_ok=True)

    def mapped(self):
        code = play(self.out, self.table, "map", "--map-only", *self.asked,
                    place=self.place)  # fmt: skip
        if code:
            words = last_words(self.out, self.table, "map")
            print(f"[hill] {self.said}: not mapped: {words}")
        return not code

    def game(self):
        """One game more, and once in all a second for a lost one; False: stop, the
        first two are lost."""
        self.n += 1
        name = f"g{self.n}"
        file = self.out / f"{self.table}-{name}.json"
        code = play(self.out, self.table, name, *self.more, "--out", str(file),
                    place=self.place)  # fmt: skip
        print(f"[hill] {self.said} game {self.n}: exit {code}", flush=True)
        if not code:
            return True
        print(f"[hill]   {last_words(self.out, self.table, name)}", flush=True)
        self.lost += 1
        if self.lost == self.n == 2:
            print(f"[hill] {self.said}: stopped, both games lost: mend the step")
            return False
        if self.spare:
            self.spare = 0
            return self.game()
        return True

    def count(self, nth=1):
        name = "count" if nth == 1 else f"count{nth}"
        file = self.out / f"{self.table}-{name}.json"
        play(self.out, self.table, name, *self.more, "--count", "--out", str(file),
             place=self.place)  # fmt: skip

    def trace(self):
        file = self.out / f"{self.table}-trace.json"
        play(self.out, self.table, "trace", *self.more, "--compiling", "--trace",
             str(chrome_of(file)), "--out", str(file), place=self.place)  # fmt: skip


def chrome_of(file):
    """Where Chrome's own trace of a traced game is kept."""
    return file.with_suffix(".chrome.json")


def play_table(out, table, args):
    side = Side(out, table, args)
    if side.mapped() and all(side.game() for _ in range(args.games)):
        if not args.twice:
            side.count()
        elif args.trace:
            side.trace()


def play_sides(out, table, args):
    """Both sides mapped, their games in turns, then their counting games in turns."""
    both = {
        n: Side(out / n, table, args, p) for n, p in zip("AB", args.sides, strict=True)
    }
    mapped = [side.mapped() for side in both.values()]
    if not all(mapped):
        return
    if all(both[n].game() for n in sides.order(args.games)):
        nth = {"A": 0, "B": 0}
        for n in sides.order(COUNTING):
            nth[n] += 1
            both[n].count(nth[n])


def play_openings(out, args):
    """The app opened on a phone that never saw it, and again: as many as the games."""
    file, env = out / "openings.json", {"PHONE_FRAMES_PORT": PORT, **os.environ}
    with open(out / "openings.log", "w") as log:
        code = subprocess.run(
            [str(HERE / "run.sh"), "--openings", "--at", "/", "--cpu", args.cpu,
             "--runs", str(args.games), "--out", str(file)],
            cwd=ROOT, env=env, stdout=log, stderr=log, check=False,
        ).returncode  # fmt: skip
    print(f"[hill] openings: exit {code}", flush=True)


def openings(raw):
    """{visit: its first picture and its first whole screen, ms}."""
    return {
        kind.split()[-1]: {
            "first_picture_ms": hill.spread([round(v["first_frame"]) for v in visits]),
            "first_screen_ms": hill.spread([round(v["screen"]) for v in visits]),
        }
        for kind, visits in raw["visits"].items()
    }


def load(file):
    return json.loads(file.read_text()) if file.exists() else None


def counted(file):
    """{moment: its heaviest frame's counts, and the textures sent in its moves} of a
    counting game; None: no such game, or lost."""
    raw = load(file)
    if not raw or raw["lost"] or not raw.get("drawn"):
        return None
    page, played = (raw["runs"][0][k] for k in ("rec", "moments"))
    out = {}
    for name in hill.wanted(raw.get("moments", ""), raw.get("table")):
        steps = [s for s in played if hill.place(s["name"]) == name]
        heavy = hill.heaviest(raw["drawn"], steps)
        ups = raw["uploads"]
        sent = None if ups is None else hill.uploaded(ups, page, steps) / 1e6
        out[name] = heavy and {**heavy, "uploaded_mb": sent}
    return out


def read(out, table):
    """A table's games as numbers: {moments, games, proof, not counted, heaviest}."""
    games, proof, left_out, again = [], [], [], []
    for file in sorted(
        out.glob(f"{table}-g*.json"), key=lambda f: (len(f.name), f.name)
    ):
        if not file.stem.split("-g")[-1].isdigit():
            continue
        raw = load(file)
        try:
            games.append(hill.game_of(raw))
            if raw.get("twice"):
                again.append(raw)
            proof.append(
                {k: raw["ran"][k] for k in ("build", "own_thread", "isolated")}
            )
        except hill.NoNumber as e:
            left_out.append(f"{file.stem}: {e}")
    if not games:
        return {"games": 0, "left_out": left_out}
    got = {
        "games": len(games),
        "left_out": left_out,
        "proof": proof,
        "moments": hill.table_of(games),
        "each": games,
        "bytes_uploaded": "not measured",
    }
    counting = [
        c for f in sorted(out.glob(f"{table}-count*.json")) if (c := counted(f))
    ]
    got["counting"] = counting
    if counting:
        got["heaviest_frame"] = {
            name: {k: v for k, v in c.items() if k != "uploaded_mb"} if c else None
            for name, c in counting[0].items()
        }
        sent = {n: c["uploaded_mb"] for n, c in counting[0].items() if c}
        if None not in sent.values():
            got["bytes_uploaded"] = {n: v * 1e6 for n, v in sent.items()}
    if again:
        got["twice"], got["compiled"] = twice.paired(again), compiled(out, table)
    got["worst_first"] = hill.worst_first(
        {n: t for n, t in got["moments"].items() if n != "friends sit down"}
    )
    return got


def compiled(out, table):
    """What the table's traced game compiled; None: no such game, or lost."""
    file = out / f"{table}-trace.json"
    raw = load(file)
    if not raw or raw["lost"] or not chrome_of(file).exists():
        return None
    try:
        return twice.compiling(raw, chrome_of(file))
    except hill.NoNumber as e:
        print(f"[hill] {table}: the trace is not read: {e}")
        return None


def said(table, got):
    if not got["games"]:
        return f"{table}: no game counted. " + "; ".join(got["left_out"])
    lines = [hill.text(table, got["moments"], got["games"])]
    isolated = sum(p["isolated"] and p["own_thread"] for p in got["proof"])
    lines.append(
        f"crossOriginIsolated and drawing on its own thread: {isolated} of"
        f" {got['games']} games; build {', '.join({p['build'] for p in got['proof']})}"
    )
    for name, c in (got.get("heaviest_frame") or {}).items():
        lines.append(
            f"  heaviest frame, {name}: "
            + (", ".join(f"{v} {k}" for k, v in c.items()) if c else "nothing drawn")
        )
    lines += [f"  not counted: {x}" for x in got["left_out"]]
    sent = got["bytes_uploaded"]
    if isinstance(sent, dict):
        sent = ", ".join(f"{k} {v / 1e6:.1f}" for k, v in sent.items()) + " MB"
    lines.append(f"  textures uploaded during a move (one counting game): {sent}")
    if got.get("twice"):
        lines.append(
            "\n" + twice.text(table, got["twice"], got["games"], got["compiled"])
        )
    return "\n".join(lines)


def clean(out, table):
    for old in [*out.glob(f"{table}-*"), *out.glob(f"{table}.*")]:
        old.unlink()


def main_sides(out, tables, args):
    """`--sides`: each table played (or read again), the two sides beside each other."""
    whole, short = {}, False
    for table in tables:
        if not args.again:
            for n in "AB":
                clean(out / n, table)
            play_sides(out, table, args)
        both = [read(out / n, table) for n in "AB"]
        for n, got in zip("AB", both, strict=True):
            print(
                f"{n}: {(args.sides or 'AB')['AB'.index(n)]}: "
                + said(table, got)
                + "\n"
            )
        games = [got["games"] for got in both]
        if not all(games):
            short = True
            continue
        a, b = (sides.figures(got["each"], got["counting"]) for got in both)
        rows = sides.compared(a, b)
        print(sides.text(table, rows, args.on, games) + "\n", flush=True)
        verdict = sides.verdict(rows, args.on, games)
        whole[table] = {"games": games, "on": args.on, "A": a, "B": b, "B_is": verdict}
        short = short or min(games) < args.games
    (out / "sides.json").write_text(json.dumps(whole, indent=1))
    print(out / "sides.json")
    return 2 if not whole else 3 if short and not args.again else 0


def main(argv):
    if "--scene" in argv:
        scene = ["uv", "run", "--quiet", "--no-project", *NEEDS]
        return subprocess.run(
            [*scene, str(HERE / "hill_scene.py"), *argv], check=False
        ).returncode
    args = options(argv)
    out = Path(args.again or args.out or ROOT / "frontend" / "build" / "hill").resolve()
    out.mkdir(parents=True, exist_ok=True)
    tables = tables_of(args)
    if args.sides or (args.again and (out / "A").is_dir()):
        return main_sides(out, [t for t in tables if t != "openings"], args)
    if not args.again:
        for table in tables:
            clean(out, table)
            if table == "openings":
                play_openings(out, args)
            else:
                play_table(out, table, args)
    got = {
        t: read(out, t)
        for t in ("five", "ten", "eight")
        if any(out.glob(f"{t}-g*.json"))
    }
    opened = load(out / "openings.json")
    lines = [said(t, g) for t, g in got.items()]
    whole = dict(got)
    if opened:
        whole["openings"] = openings(opened)
        lines += [
            f"opening the app, {k} visit: {v}" for k, v in whole["openings"].items()
        ]
    (out / "hill.json").write_text(json.dumps(whole, indent=1))
    print("\n\n".join(lines))
    print(f"\n{out / 'hill.json'}")
    if tables == ["openings"]:
        return 0 if opened else 2
    counts = [got.get(t, {"games": 0})["games"] for t in tables if t != "openings"]
    if not any(counts):
        return 2
    return 0 if args.again or min(counts) >= args.games else 3


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
