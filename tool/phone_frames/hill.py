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

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PORT = "8931"  # pinned: a new port is a new build


def options(argv):
    a = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    a.add_argument("--games", type=int, default=5, help="games a table (5)")
    a.add_argument(
        "--tables",
        default="five,ten,openings",
        help="what to play: five, ten, openings (the app opened, first and second visit)",
    )
    a.add_argument("--cpu", default="4", help="processor slowdown (4)")
    a.add_argument("--out", default="", help="folder (frontend/build/hill)")
    a.add_argument("--again", default="", help="a folder's games, printed again")
    return a.parse_args(argv)


def play(out, table, name, *more):
    """One game by run.sh: its exit code. Its log is beside its file."""
    env = {"PHONE_FRAMES_PORT": PORT, **os.environ}
    env["PHONE_FRAMES_DRIVER"] = str(HERE / "hill_game.py")
    with open(out / f"{table}-{name}.log", "w") as log:
        return subprocess.run(
            [str(HERE / "run.sh"), "--table", table, "--boxes",
             str(out / f"{table}-map.json"), *more],
            cwd=ROOT, env=env, stdout=log, stderr=log, check=False,
        ).returncode  # fmt: skip


def last_words(out, table, name):
    lines = (out / f"{table}-{name}.log").read_text().strip().splitlines()
    return " / ".join(lines[-2:])


def play_table(out, table, args):
    if play(out, table, "map", "--map-only"):
        print(f"[hill] {table}: not mapped: {last_words(out, table, 'map')}")
        return
    spare, want, n, lost = 1, args.games, 0, 0
    while n < want:
        n += 1
        file = out / f"{table}-g{n}.json"
        code = play(out, table, f"g{n}", "--cpu", args.cpu, "--out", str(file))
        print(f"[hill] {table} game {n}: exit {code}", flush=True)
        if code:
            print(f"[hill]   {last_words(out, table, f'g{n}')}", flush=True)
            want, spare = want + spare, 0
            lost += 1
        if lost == n == 2:
            print(
                f"[hill] {table}: stopped, both games lost: mend the step", flush=True
            )
            return
    file = out / f"{table}-count.json"
    play(out, table, "count", "--cpu", args.cpu, "--count", "--out", str(file))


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


def read(out, table):
    """A table's games as numbers: {moments, games, proof, not counted, heaviest}."""
    games, proof, left_out = [], [], []
    for file in sorted(
        out.glob(f"{table}-g*.json"), key=lambda f: (len(f.name), f.name)
    ):
        if not file.stem.split("-g")[-1].isdigit():
            continue
        raw = load(file)
        try:
            games.append(hill.game_of(raw))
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
    counted = load(out / f"{table}-count.json")
    if counted and counted.get("drawn") and not counted["lost"]:
        page, played = (counted["runs"][0][k] for k in ("rec", "moments"))
        got["heaviest_frame"], sent = {}, {}
        for name, _, _ in hill.MOMENTS:
            steps = [s for s in played if hill.place(s["name"]) == name]
            got["heaviest_frame"][name] = hill.heaviest(counted["drawn"], steps)
            if counted["uploads"] is not None:
                sent[name] = hill.uploaded(counted["uploads"], page, steps)
        got["bytes_uploaded"] = sent or "not measured"
    got["worst_first"] = hill.worst_first(
        {n: t for n, t in got["moments"].items() if n != "friends sit down"}
    )
    return got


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
    return "\n".join(lines)


def main(argv):
    args = options(argv)
    out = Path(args.again or args.out or ROOT / "frontend" / "build" / "hill").resolve()
    out.mkdir(parents=True, exist_ok=True)
    tables = [t for t in args.tables.split(",") if t]
    if not args.again:
        for table in tables:
            for old in [*out.glob(f"{table}-*"), *out.glob(f"{table}.*")]:
                old.unlink()
            if table == "openings":
                play_openings(out, args)
            else:
                play_table(out, table, args)
    got = {t: read(out, t) for t in ("five", "ten") if any(out.glob(f"{t}-g*.json"))}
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
