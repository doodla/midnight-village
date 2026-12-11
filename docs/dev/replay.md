# Replaying past incidents

`just replay` puts each past bug back and checks that today's checks still catch it. It is
the yardstick for cutting machinery: take a check or guard away and see which cases are lost.

- `just replay`: every bug and guard case, one narrow test or check each: caught, missed or broken.
- `just replay --list`: every case, with the yes/no question of the ones that cannot be run.
- `just replay --without <check>[,<check>]`: the ablation. Every run still runs; a case is lost
  without those checks when they caught it and no other check did. Check ids have no spaces
  (`backend-tests`, `widget-tests`, `guard-edits`, `words-added`, `prove-guards-b7`,
  `prove-guards-description`). `--kind bug|guard` and case ids narrow it. A flag with no
  value, an unknown kind, case, check or flag is refused (exit 2), never a crash or an empty run.

`just replay` goes through the heavy queue and, in a helper's shell, is a job (`just heavy --ask
<job>`), as `prove-guards` is: a full run is longer than a foreground limit. Each run is a
process group of its own, so a timeout or the queue's SIGTERM stops everything it started, drops
its test databases (`test_replay_<pid>_*`) and removes the scratch worktree. A replay killed
outright leaves its `replay-*` folder (it holds a pid file) and databases; the next start
removes those of a replay that is gone.

A case lives in `tool/replay_cases.py`. The scratch worktree is made from the HEAD of the
checkout that runs it. A bug case names the commit that fixed it; the replay reverses that
change there (fetching the pull request's commits from origin if they are missing). A guard
case is one small edit (a guard test skipped, words added with no line, a break dropped) and
the description rule that must fail it.

A case is caught only when: its run passes on the clean scratch tree first; then, with the
fault in, it fails and the runner's own failure line names the expected test (pytest
`FAILED file::test - assert ...` or `- AssertionError`, flutter `[E]`, the guard tools' own line). Red without that
line, or a timeout, is broken, never caught; so is a pytest test that crashes (an AttributeError,
say) or whose reason is cut off: only an assertion is a catch. Flutter's `[E]` is still
credited for any failure of the named test. Runs use the tests' own throwaway databases and never the
live server; fetching pull requests and flutter resolving packages use the network.

Honest limits. Checks that need the live server (Deployed Check) cannot be replayed.
Machinery failures, wrongly blocked changes and review spirals are listed with a question for
the new process, not run. Of the 15 bug cases, 2 fired on GitHub when the bug was made (b02:
Widget Tests on #377; b03: Web page smoke on #294, replayed here by its widget test). b01 is
not one: its parent commit had no check runs, and the red Widget Tests at 425f8973 were b02's.
b07 (the Doppelganger, #376) was found by the owner and turned Deployed Check red, which is
not replayed. The other 12 are a regression test written with the fix: the replay shows the
test still holds, not that it once fired in CI. The three guard cases are made-up edits.
A prove-guards run that prints FAIL is a catch only for the reason the case names (a break
that SURVIVED; a description line missing), never for a broken run or a break that moved.
The description rules ran only on those three; no check but the named test run ever ran on
a bug case, so nothing is claimed about the description rules on bugs.

First run, after the fix round (11 Dec 2026), on a loaded machine: 15 bug cases, 3 guard
cases, 11 asked. 17 of 18 caught in 1019 s (Flutter cases 13 to 571 s, backend 4 to 25 s,
the guard tools 0 to 18 s); b12 was broken on a test name that no failure line carried, fixed
and rerun alone: caught, 28 s. Each case also ran its clean tree first, which is in those
times. Tried and dropped: #202's golden (it passes with the fault put back: a real miss) and
the fixes of #39 and #216 (a rule loosened, a test written against the new API: no bug the
tests catch).
