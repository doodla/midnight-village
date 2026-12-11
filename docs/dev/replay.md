# Replaying past incidents

`just replay` puts each past bug back and checks that today's checks still catch it. It is
the yardstick for cutting machinery: take a check or guard away and see which cases are lost.

- `just replay`: every bug and guard case, one narrow test or check each, caught or missed.
- `just replay --list`: every case, with the yes/no question of the ones that cannot be run.
- `just replay --without <check>[,<check>]`: the ablation. Those checks do not run; the cases
  only they catch are listed. `--kind bug|guard` and case ids narrow it.

A case lives in `tool/replay_cases.py`. A bug case names the commit that fixed it and the test
that failed before it; the replay reverses that change on a scratch worktree of main, then
runs the test. A guard case is one small edit (a guard test skipped, words added with no line,
a break dropped) and the description rule that must fail it. The scratch copy uses its own
test database; no run reaches the network or the live server.

Honest limits. Most bug cases are `fix+test`: a regression test written with the fix, so the
replay shows it still holds, not that it once fired in CI. Cases marked `CI red` did fire on
GitHub. Checks that need the live server (Deployed Check) cannot be replayed. Machinery
failures, wrongly blocked changes and review spirals are listed with a question for the new
process, not run.

First run (11 Dec 2026): 15 bug cases, 3 guard cases, 11 asked; all 18 runnable cases caught,
388 s in all (Flutter cases 5 to 220 s each, the rest seconds). Every bug is caught by the
test run alone (Widget Tests or Backend Tests): the description rules (guard_edits,
words_added, prove_guards --description) catch only their own three guard cases, no bug.
Tried and dropped: #202's golden (the golden passes with the fault put back: a real miss),
and the fixes of #39 and #216 (the fault is not a bug the tests catch: a rule loosened, a
test written against the new API).
