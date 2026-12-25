"""The hands on the clean game, then on each of the ten spent exam faults."""

import os
import re
import subprocess
import sys

R = "frontend/"
S = os.environ["OUT"] + "/"
P = "lib/features/game/presentation/"
D = "lib/design_system/"
M = {
    "clean": None,
    "a retry": (
        P + "live_game_sending.dart",
        "if (item.leg != Leg.unsent) return sending.outcome;",
        "if (item.leg == Leg.unsent) return sending.outcome;",
    ),
    "c double": (D + "feel/double_press.dart", "kDoubleTapTimeout", "kPressTimeout"),
    "e finger": (
        D + "primitives/hold_to_reveal.dart",
        "    if (_finger != null && _shown == _Shown.held) return;\n",
        "",
    ),
    "f night": (
        P + "shell/talk_screen.dart",
        "  void _shown(bool shown) {\n",
        "  void _shown(bool shown) {\n    if (!shown && widget.tap.held) return;\n",
    ),
    "h picks": (
        D + "night/night_board.dart",
        "    if (_chosen || _onItsWay) return;\n",
        "    if (_chosen) return;\n",
    ),
    "i change": (
        P + "shell/vote_screen.dart",
        "widget.onLock(pick)",
        "widget.onLock(given ?? pick)",
    ),
    "j reach": (
        P + "shell/your_card_screen.dart",
        "!when && super.hitTest",
        "super.hitTest",
    ),
    "d lift": (
        D + "primitives/hold_to_reveal.dart",
        "? _letGo = true :",
        "? _letGo = false :",
    ),
    "b foot": (
        D + "feel/foot_guard.dart",
        "false => Motion.footWakes",
        "false => null",
    ),
    "g vote": (P + "shell/vote_screen.dart", "me = game.settledMe", "me = game.me"),
}
count, first = sys.argv[1], sys.argv[2]
only = sys.argv[3:]
for name, m in M.items():
    if only and name[0] not in [o[0] for o in only]:
        continue
    old = None
    try:
        if m:
            f = R + m[0]
            old = open(f).read()
            if m[1] not in old:
                print("NOPLACE", name, flush=True)
                old = None
                continue
            open(f, "w").write(
                old.replace(m[1], m[2], 1)
                if name != "c double"
                else old.replace(m[1], m[2])
            )
        o = subprocess.run(
            [
                "../tool/heavy.py",
                "--name",
                "dream-hands",
                "--",
                "flutter",
                "test",
                "--no-pub",
                "test/playtest/hands_test.dart",
            ],
            cwd=R,
            env={**os.environ, "COUNT": count, "FROM": first},
            capture_output=True,
            text=True,
        ).stdout
        open(S + "practice-" + name.replace(" ", "-") + ".log", "w").write(o)
        keep = [
            line[:330]
            for line in o.splitlines()
            if re.search(r"^EVENINGS|^FOUND|^   first|Error:", line)
        ]
        print("PRACTICE", name, *keep, sep="\n  ", flush=True)
    finally:
        if old is not None:
            open(f, "w").write(old)
