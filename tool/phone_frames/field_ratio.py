"""Explore how a lab change would scale a field frame rate, in both run orders.

Run with the filtered field report and four --field-samples .raw.json files.
The caller identifies the actual builds. Local builds can lack a commit stamp.
This exercise cannot pass a release target. The target report remains separate.
"""

import argparse
import json
import re
import sys
from pathlib import Path

import report


def counts(row, over):
    slow, total = row[f"over_{over}"], row["frames"]
    if (
        type(slow) is not int
        or type(total) is not int
        or not 0 <= slow <= total
        or not total
    ):
        raise ValueError("invalid or missing frame counts")
    return {"slow": slow, "frames": total, "share": slow / total}


def cohort(live, device, screen, over, base):
    only = live["filter"]
    renderer = only.get("renderer")
    if not renderer or not only.get("commit") or len(live["commits"]) != 1:
        raise ValueError("filter field-report to one build and renderer")
    commit = next(iter(live["commits"]))
    if not same_build(commit, base) or not same_build(commit, only["commit"]):
        raise ValueError("the field and lab baselines differ")
    rows = [
        row
        for row in live["screens"]
        if row["device"] == device and row["screen"] == screen
    ]
    if len(rows) != 1 or not live["devices"].get(device):
        raise ValueError("need one field row for this device and screen")
    return {
        "commit": commit,
        "renderer": renderer,
        "device": device,
        "summaries": live["devices"][device],
        **counts(rows[0], over),
    }


def same_build(a, b):
    return all(re.fullmatch("[0-9a-f]{7,40}", c) for c in (a, b)) and (
        a.startswith(b) or b.startswith(a)
    )


def lab(raw, screen, over, renderer, base, reference):
    profile = raw["profile"]
    if not profile.get("field_samples") or not profile.get("games"):
        raise ValueError("need --field-samples and at least one game")
    result = report.results(raw, profile)
    if result["summary_unavailable"] or not result["ran"]:
        raise ValueError(result["summary_unavailable"] or "missing renderer evidence")
    votes = result["bar"]["checks"]["vote_ms"]
    if screen == "vote" and (votes["missing"] or votes["measured"] != profile["games"]):
        raise ValueError("each game needs a successful vote and a visible confirmation")
    samples = []
    stamps = set()
    for run in raw["runs"]:
        rec = run["rec"]
        if rec["field_samples_invalid"]:
            raise ValueError("unreadable field sample")
        if rec["field_samples"]:
            stamps.add(rec.get("field_commit"))
        samples.extend(rec["field_samples"])
    hidden = sum(s["end"] == "hidden" for s in samples)
    ends = sum(s["end"] == "end_board" for s in samples)
    if hidden or len(samples) != ends or ends != profile["games"]:
        raise ValueError(
            f"expected {profile['games']} end summaries, got {ends} and {hidden} hidden"
        )
    if len(stamps) != 1:
        raise ValueError("multiple build stamps in one run")
    stamp = stamps.pop()
    if stamp and same_build(stamp, base) != reference:
        raise ValueError("build stamp disagrees with run order")
    slow = total = 0
    for sample in samples:
        if (
            sample["renderer"] != renderer
            or sample["isolated"] != raw["ran"]["isolated"]
        ):
            raise ValueError("field and lab renderers or isolation settings differ")
        if screen not in sample["frames"]:
            raise ValueError(f"game lacks {screen} frame timings")
        row = counts(sample["frames"][screen], over)
        slow += row["slow"]
        total += row["frames"]
    return {
        "games": ends,
        "commit": stamp,
        "slow": slow,
        "frames": total,
        "share": slow / total,
    }


def settings(raw):
    ran = raw["ran"]
    return raw["profile"], raw["gpu"], ran["build"], ran["own_thread"], ran["isolated"]


def compare(live, runs, *, device, base, screen="vote", over=50):
    field = cohort(live, device, screen, over, base)
    if len(runs) != 4 or any(settings(r) != settings(runs[0]) for r in runs):
        raise ValueError(
            "need four complete runs with matching settings in A B B A order"
        )
    if any(r == s for i, r in enumerate(runs) for s in runs[:i]):
        raise ValueError("cannot reuse the same recording twice")
    readings = [
        lab(r, screen, over, field["renderer"], base, i in (0, 3))
        for i, r in enumerate(runs)
    ]
    gaps = ["Verify the change on phones after release."]
    if any(r["commit"] is None for r in readings):
        gaps.append(
            "At least one local build lacks a stamp. Check the supplied build order."
        )
    pairs = []
    for i, j in ((0, 1), (3, 2)):
        old, new = readings[i], readings[j]
        if not old["slow"] or not field["slow"]:
            raise ValueError("a zero baseline cannot support a proportional estimate")
        ratio = new["share"] / old["share"]
        projected = field["share"] * ratio
        if projected > 1:
            raise ValueError("ratio would imply a share above 100%")
        pairs.append(
            {"base": old, "candidate": new, "ratio": ratio, "estimate": projected}
        )
    for i, j in ((0, 3), (1, 2)):
        if readings[i]["commit"] != readings[j]["commit"]:
            raise ValueError("mismatched build stamps across pairs")
    if any(r["share"] in (0, 1) for r in [field, *readings]):
        gaps.append(
            "A measured share hit 0% or 100%. Check for a floor or ceiling effect."
        )
    if min(p["ratio"] for p in pairs) <= 1 <= max(p["ratio"] for p in pairs):
        gaps.append("The two run orders do not show a consistent direction.")
    return {
        "screen": screen,
        "over_ms": over,
        "field": field,
        "pairs": pairs,
        "gaps": gaps,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--base", required=True, help="lab baseline commit")
    parser.add_argument("--screen", default="vote")
    parser.add_argument("--over", choices=(50, 100), type=int, default=50)
    parser.add_argument("live", type=Path)
    parser.add_argument("runs", type=Path, nargs=4, metavar="RAW")
    args = vars(parser.parse_args(argv))
    try:
        paths = args.pop("runs")
        if len({p.resolve() for p in paths}) != 4:
            raise ValueError("give each run its own recording")
        result = compare(
            json.loads(args.pop("live").read_text()),
            [json.loads(p.read_text()) for p in paths],
            **args,
        )
    except (
        OSError,
        ValueError,
        KeyError,
        TypeError,
        AttributeError,
        IndexError,
    ) as exc:
        print(f"Cannot estimate from this evidence ({exc}).", file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
