#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""PreToolUse hook for Bash: no sleep loop whose purpose is waiting for another job, and no
foreground call that asks to wait past tool/foreground.py's bound (`too_long`: a Bash
timeout over `CALL_LIMIT_MS` without `run_in_background`; a long command is a job).

A helper that polls a queued job with `until ...; do sleep 30; done` spends a step on
every round (one spent 47 of 97). A command started with `run_in_background: true` wakes
the helper about two seconds after it exits, so there is nothing to poll for.

It stops one thing, and says what to do instead: an `until`, `while` or `for` loop with a
`sleep` in it that looks at another job (a process: pgrep, ps, kill -0; a log or marker
file: tail, grep, cat, test -f; the queue: heavy, flock; GitHub: gh). Left alone:

- a loop that waits for a service you started to answer (curl, wget, nc, /dev/tcp);
- a loop with no sleep, a sleep with no loop, and a loop that looks at nothing (`while true`);
- words that only mention these things (a message, a search pattern, a here-document):
  the command is read as the shell reads it (`shell_text.py`), and `bash -c '...'` is read inside.

Not a wall (a script file or another program can still loop): it is a reminder at the moment
the mistake is made. Tests: `.claude/guardrails/tests/test_poll_guard.py`.
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from shell_text import SHELLS, simple_commands, strip_heredocs

LOOPS = {"until", "while", "for"}
# Commands that look at another job's state.
PROBES = {
    "pgrep", "pidof", "ps", "kill", "tail", "grep", "egrep", "rg", "cat", "head", "test",
    "[", "[[", "ls", "stat", "wc", "jobs", "flock", "gh", "heavy", "heavy.py", "just",
    "pstree", "lsof",
}  # fmt: skip
# Commands that wait for a service that was just started: not another job.
SERVICE = {"curl", "wget", "nc", "ncat", "telnet", "http", "httpie"}
LEADERS = {
    "until",
    "while",
    "do",
    "then",
    "else",
    "elif",
    "!",
    "{",
    "time",
    "timeout",
    "exec",
    "nohup",
    "nice",
    "env",
}

MESSAGE = (
    "BLOCKED: this command only waits for another job (a sleep loop that looks at a"
    " process, a log or the queue). Do not poll. Start the job ONCE as a job"
    " (`just heavy --start <command>`; the long recipes are jobs by themselves) or with"
    " the Bash tool's `run_in_background: true`, then carry on or end your turn."
    " `just heavy --ask <job>` answers in pieces within the bound; `just heavy --status`"
    " shows who holds a slot and who waits. Your own work to do meanwhile is fine;"
    " waiting in a loop is not."
)


def name_of(words: list[str]) -> str:
    """The command name of one simple command, past `do`, `!`, `timeout 60` and the like."""
    for word in words:
        if (
            word in LEADERS
            or word.isdigit()
            or word.startswith("-")
            or "=" in word.split("/")[0]
        ):
            continue
        return Path(word).name
    return ""


def inner_text(words: list[str]) -> list[str]:
    """What a `bash -c '...'` (or eval) runs: its string, to be read like any command."""
    name = name_of(words)
    if name == "eval":
        return list(words[words.index("eval") + 1 :])
    if name in SHELLS and "-c" in words:
        at = words.index("-c") + 1
        return [words[at]] if at < len(words) else []
    return []


def polls(command: str, depth: int = 0) -> bool:
    text, _bodies = strip_heredocs(command)
    commands = simple_commands(text)
    names = [name_of(words) for words in commands]
    # each loop: from its keyword to the `done` that closes it (nested loops nest)
    stack: list[list[int]] = []
    found = False
    for at, (words, name) in enumerate(zip(commands, names, strict=False)):
        first = words[0] if words else ""
        if first in LOOPS:
            stack.append([at])
        for opened in stack:
            opened.append(at)
        if name == "done" and stack:
            body = stack.pop()
            kinds = {names[i] for i in body}
            if "sleep" in kinds and kinds & PROBES and not kinds & SERVICE:
                found = True
        for inside in inner_text(words) if depth < 3 else []:
            if polls(inside, depth + 1):
                found = True
    return found


def too_long(asked: dict) -> str:
    """The refusal of a foreground call that asks to wait past the bound, or ""."""
    sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tool"))
    import foreground

    limit = foreground.CALL_LIMIT_MS
    wait = asked.get("timeout") or 0
    if asked.get("run_in_background") or not isinstance(wait, int) or wait <= limit:
        return ""
    return (
        f"BLOCKED: a foreground call may wait at most {limit} ms (tool/foreground.py: a"
        " helper's prompt cache lives five minutes, and a longer wait re-reads all of it)."
        " A long command runs as a job: `just heavy --start <command>` returns at once"
        " with its name (the long recipes do this by themselves), carry on, then"
        " `just heavy --ask <job>` answers within the bound. Or ask for less time."
    )


def main() -> int:
    data = json.load(sys.stdin)
    asked = data.get("tool_input") or {}
    refused = too_long(asked)
    if refused:
        print(refused, file=sys.stderr)
        return 2
    command = asked.get("command") or ""
    if "sleep" not in command:
        return 0
    if polls(command):
        print(MESSAGE, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (
        ValueError,
        OSError,
        KeyError,
        IndexError,
        TypeError,
        AttributeError,
    ) as e:  # a broken input
        print(
            f".claude/hooks/poll_guard.py failed ({e!r}); the command goes on.",
            file=sys.stderr,
        )
        sys.exit(0)
