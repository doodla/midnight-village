# Replaying past incidents

`just replay` puts each past bug back and checks that today's checks still catch it. It is
the yardstick for cutting machinery: take a check or guard away (`--without <check>`) and see which
cases are lost. Its flags, what counts as caught, missed or broken, and what a stopped run cleans up:
the docstring of `tool/replay.py`. The cases: `tool/replay_cases.py`. By hand only, never on GitHub;
it goes through the heavy queue and, in a helper's shell, is a job (`just heavy --ask <job>`).

- A bug case names the commit that fixed it; the replay reverses that change in a scratch worktree.
  A guard case is one small edit (a guard test skipped, words added with no line) and the rule that must fail it.
- Only a failed assertion of the expected test is a catch; Flutter's `[E]` is credited for any
  failure of the named test.

What it cannot tell:

- Checks that need the live server (Deployed Check) cannot be replayed. Machinery failures, wrongly
  blocked changes and review spirals are listed with a question, not run.
- Of the 15 bug cases, 2 fired on GitHub when the bug was made (b02, b03). b07 was found by the owner and
  turned Deployed Check red. The other 12 are a regression test written with the fix: the replay shows
  the test still holds, not that it once fired.
- No bug case runs the description rules, so nothing is claimed about them on bugs.
- Not cases, since no test catches them: #202's golden (it passes with the fault put back), and the fixes of
  #39 and #216.
