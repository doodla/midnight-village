"""Explore how a lab change would scale a field slow-frame share in both run orders.

Run with the filtered field report and four --field-samples .raw.json files.
The caller identifies the actual builds. Local builds can lack a commit stamp.
This exercise cannot pass a release target. The target report remains separate.
"""

import argparse
import json
import re
import sys
from pathlib import Path

import field_samples
import report
import runtime_events


def counts(row, over):
    total, long, longer = (row.get(k) for k in ("frames", "over_50", "over_100"))
    if (
        any(type(n) is not int for n in (total, long, longer))
        or not 0 <= longer <= long <= total
        or not total
    ):
        raise ValueError("invalid or missing frame counts")
    slow = row[f"over_{over}"]
    return {"slow": slow, "frames": total, "share": slow / total}


def vote_counts(records, *, grouped=False):
    """Optional context. The recorder cannot attribute a frame to a route."""
    routes = ("socket", "accepted", "fallback", "http")
    totals = {}
    for record in records:
        for key, label, fields in (
            ("vote_transport", "pick", routes),
            ("vote_transport", "lock", routes),
            ("failed", field_samples._VOTE, ("no_answer", "server_error")),
            ("lost_taps", "vote", ("lost", "landed")),
        ):
            data = record.get(key, {})
            entry = (data.get("by", {}) if grouped else data).get(label, {})
            for field in fields:
                if field not in entry:
                    continue
                value = entry[field]
                if type(value) is not int or value < 0:
                    raise ValueError("invalid vote count")
                name = label if key == "vote_transport" else key
                bucket = totals.setdefault(name, {})
                bucket[field] = bucket.get(field, 0) + value
    return totals


def cohort(live, device, screen, over, base, renderer, isolated, reference):
    only = live["filter"]
    if (
        only.get("renderer") != renderer
        or not only.get("commit")
        or len(live["commits"]) != 1
    ):
        raise ValueError("filter field-report to the lab baseline and renderer")
    # The grouped commit is only seven characters. Match every available
    # baseline prefix against the longest to catch conflicts beyond that.
    commit = next(iter(live["commits"]))
    if not same_build(commit, base, only["commit"], reference["commit"] or base):
        raise ValueError("the field and lab baselines differ")
    fallback = reference["fallback"]
    groups = [
        g
        for g in live.get("by", ())
        if g["commit"] == commit
        and g["device"] == device
        and g["renderer"] == renderer
        and g.get("isolated") is isolated
        and g.get("fallback") == fallback
    ]
    if len(groups) != 1:
        raise ValueError("need one matching field group, try field-report --groups 12")
    group = groups[0]
    total, ends = group["summaries"], group["at_game_end"]
    if type(total) is not int or type(ends) is not int or not 0 < ends <= total:
        raise ValueError("need a field group with game-end summaries")
    rows = [
        row
        for row in group["screens"]
        if row["device"] == device and row["screen"] == screen
    ]
    if len(rows) != 1:
        raise ValueError("need one screen row in the matching field group")
    result = {
        "commit": commit,
        "renderer": renderer,
        "device": device,
        "isolated": isolated,
        "fallback": fallback,
        "summaries": total,
        "at_game_end": ends,
        "partial": total - ends,
        **counts(rows[0], over),
    }
    if screen == "vote":
        result["vote_counts"] = vote_counts([group], grouped=True)
        if "vote_windows" in group:
            windows = group["vote_windows"]
            n, seen = windows["windows"], windows["with_frames"]
            if (
                type(n) is not int
                or type(seen) is not int
                or not 0 <= n <= min(ends, seen)
                or not 1 <= seen <= total
                or seen > result["frames"]
                or (
                    not n
                    and any(
                        type(windows.get(k)) is not int or windows[k] != 0
                        for k in ("frames", "over_50", "over_100")
                    )
                )
            ):
                raise ValueError("invalid voting coverage")
            result["vote_windows"] = {"windows": n, "with_frames": seen}
            if n:
                subset = counts(windows, over)
                left = result["frames"] - subset["frames"]
                long = rows[0]["over_50"] - windows["over_50"]
                longer = rows[0]["over_100"] - windows["over_100"]
                if (
                    subset["frames"] < n
                    or not 0 <= longer <= long <= left
                    or left < seen - n
                    or (n == seen and left)
                ):
                    raise ValueError("invalid voting subset")
                result["vote_windows"].update(subset)
    return result


def same_build(*prefixes):
    longest = max(prefixes, key=len)
    return all(
        re.fullmatch("[0-9a-f]{7,40}", c) and longest.startswith(c) for c in prefixes
    )


def lab(raw, screen, over, renderer, base, reference):
    profile = raw["profile"]
    if not profile.get("field_samples") or not profile.get("games"):
        raise ValueError("need --field-samples and at least one game")
    measured = report.results(raw, profile)
    if measured["summary_unavailable"] or not measured["ran"]:
        raise ValueError(measured["summary_unavailable"] or "missing renderer evidence")
    status = measured["bar"]["status"]
    if status not in ("pass", "miss", "partial"):
        raise ValueError("invalid lab recording")
    votes = measured["bar"]["checks"]["vote_ms"]
    if screen == "vote" and (votes["missing"] or votes["measured"] != profile["games"]):
        raise ValueError(
            "each game needs a successful vote, proof of the stored choice and a visible confirmation"
        )
    samples = []
    stamps = set()
    for run in raw["runs"]:
        rec = run["rec"]
        if rec["field_samples_invalid"]:
            raise ValueError("unreadable field sample")
        if screen == "vote":
            # The bar checks each lock's reply and image. A summary from
            # another page cannot supply its missing recorder evidence.
            locks = sum(
                m["kind"] == "tap" and m["name"].rpartition(": ")[-1] == "09 Vote for"
                for m in run["moments"]
            )
            if locks != len(rec["field_samples"]):
                raise ValueError("need one summary per confirmed vote on the same page")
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
    fallbacks = set()
    for sample in samples:
        if (
            sample["renderer"] != renderer
            or sample["isolated"] is not raw["ran"]["isolated"]
        ):
            raise ValueError("recorder and lab renderers or isolation settings differ")
        if renderer == "canvaskit" and "fallback" not in sample:
            raise ValueError("old CanvasKit sample lacks startup fallback evidence")
        fallbacks.add(field_samples.fallback(sample))
        if screen not in sample["frames"]:
            raise ValueError(f"game lacks {screen} frame timings")
        row = counts(sample["frames"][screen], over)
        slow += row["slow"]
        total += row["frames"]
    if len(fallbacks) != 1:
        raise ValueError("mixed renderer fallbacks in one lab run")
    result = {
        "games": ends,
        "commit": stamp,
        "fallback": fallbacks.pop(),
        "bar_status": status,
        "runtime": runtime_events.describe(measured.get("runtime_by_page")),
        "slow": slow,
        "frames": total,
        "share": slow / total,
    }
    if screen == "vote":
        result["vote_counts"] = vote_counts(samples)
        result["vote_windows"] = sum(s.get("both_vote_edges") is True for s in samples)
    return result


def settings(raw):
    ran = raw["ran"]
    return raw["profile"], raw["gpu"], ran["build"], ran["own_thread"], ran["isolated"]


def program_sizes(raw):
    """A mismatch disproves a match. Equal lengths cannot identify a revision."""
    ran = raw["ran"]
    files = ran.get("files") or {}
    main = "main.dart.wasm" if ran["build"] == "wasm" else "main.dart.js"
    if main not in files:
        return None
    sizes = {}
    for name, entry in files.items():
        sent, size = entry.get("sent"), entry.get("unpacked")
        if type(sent) is not int or type(size) is not int or sent <= 0 or size <= 0:
            return None
        sizes[name] = (sent, size)
    return sizes


def compare(live, runs, *, device, base, screen="vote", over=50):
    if len(runs) != 4 or any(settings(r) != settings(runs[0]) for r in runs):
        raise ValueError(
            "need four complete runs with matching settings in A B B A order"
        )
    if any(r == s for i, r in enumerate(runs) for s in runs[:i]):
        raise ValueError("cannot reuse the same recording twice")
    ran = runs[0]["ran"]
    renderer = {"wasm": "skwasm", "js": "canvaskit"}.get(ran["build"])
    if not renderer or type(ran["isolated"]) is not bool:
        raise ValueError("unknown lab renderer or isolation")
    readings = [
        lab(r, screen, over, renderer, base, i in (0, 3)) for i, r in enumerate(runs)
    ]
    if any(r["fallback"] != readings[0]["fallback"] for r in readings):
        raise ValueError("lab renderer fallbacks differ across runs")
    field = cohort(
        live, device, screen, over, base, renderer, ran["isolated"], readings[0]
    )
    gaps = ["Verify the change on phones after release."]
    sizes = [program_sizes(r) for r in runs]
    for i, j in ((0, 3), (1, 2)):
        if sizes[i] and sizes[j] and sizes[i] != sizes[j]:
            raise ValueError("different program sizes for the same build")
    if None in sizes:
        gaps.append("Incomplete program sizes. Check the actual builds in each pair.")
    elif sizes[0] == sizes[1]:
        gaps.append("The two builds have indistinguishable program sizes.")
    if field["partial"]:
        gaps.append(
            "Field frame counts combine game-end and partial summaries. "
            "Repeat with --end end_board to match the completed lab games."
        )
    if any(r["commit"] is None for r in readings):
        gaps.append(
            "At least one local build lacks a stamp. Check the supplied build order."
        )
    if screen == "vote":
        if any("lock" not in r["vote_counts"] for r in [field, *readings]):
            gaps.append("Lock transport counts are unavailable in at least one report.")
        if any(r["vote_counts"] != readings[0]["vote_counts"] for r in readings[1:]):
            gaps.append(
                "Vote counts differ across lab runs. Check coverage, transport, failed "
                "requests and lost taps before attributing the change to rendering."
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
        if (ratio - 1) * (new["slow"] - old["slow"]) < 0:
            gaps.append(
                f"Pair {len(pairs) + 1} has opposite changes in slow frame count and "
                f"share ({old['slow']}/{old['frames']} to {new['slow']}/{new['frames']}). "
                "Only the share is scaled."
            )
        pairs.append(
            {"base": old, "candidate": new, "ratio": ratio, "estimate": projected}
        )
    for i, j in ((0, 3), (1, 2)):
        if readings[i]["commit"] != readings[j]["commit"]:
            raise ValueError("mismatched build stamps across pairs")
    if screen == "vote":
        windows = field.get("vote_windows", {})
        if not windows.get("windows") or any(
            r["vote_windows"] != r["games"] for r in readings
        ):
            gaps.append(
                "No estimate per voting round. Need both vote transitions in the "
                "same end summary in the field and each lab game."
            )
        elif not windows["slow"]:
            gaps.append("No slow frames in voting windows to scale.")
        else:
            # A larger number of fast frames can make the share look better.
            # Independently scale counts from reports with both boundaries.
            for pair in pairs:
                old, new = pair["base"], pair["candidate"]
                ratio = (new["slow"] / new["games"]) / (old["slow"] / old["games"])
                pair["estimate_slow_per_vote_window"] = (
                    windows["slow"] / windows["windows"] * ratio
                )
            gaps.append(
                f"Count estimate uses {windows['windows']} of {windows['with_frames']} "
                "field summaries with vote frames. Rounds can differ in length and revotes."
            )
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
