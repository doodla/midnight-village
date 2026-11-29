---
name: retro
description: Retro on one helper's session, its findings filed as issues that improve what helpers work in.
disable-model-invocation: true
---

# Retro

About one helper session in five, those where something went wrong first. The target is what
helpers work in.

1. **Read what it did**: its transcript,
   `~/.claude/projects/<the lead's project folder>/<the lead's session id>/subagents/agent-<agent id>.jsonl`
   (the agent id is in its worktree's name), then its hand-over and its review.
2. **Answer all seven**, each with a finding or "none found":
   - **Navigation**: a file it could not find, a hidden link between files. Use when it
     took long to find something.
   - **Automated checks**: read `just check` and the workflows first; a check that already
     exists but sits unwired or silently broken is the finding, not a reinvention. Use when
     it made a mistake a check could catch.
   - **Rules for the reviewer**: a mechanical mistake (a fixed pattern, a banned call, a file
     in the wrong place) gets a deterministic check; a judgement call goes to the reviewer,
     who has the least to hold in its head. Use when the reviewer missed it.
   - **Standing instructions that should be a check**: a line in a CLAUDE.md, an agent or a
     brief that a check could hold. Use when the instructions are long.
   - **Tool economy**: expensive calls (a file read whole, pictures one by one, a long log);
     a builder far past about 150 calls. Use when a call was expensive.
   - **No-ops**: instructions that changed nothing it did. Use when they are long.
   - **Information it could not reach**: a log, a database, a picture, a decision. Use
     when something it needed was not there.
3. **Candidates, most severe first.** Each improves something that exists or, if new, passes
   `docs/claude-architecture.md`, "Adding a check"; else it is dropped with its reason.
4. **File each as an issue.** The owner hears only what changes for them.

Done when all seven are answered and every candidate is an issue or dropped with its reason.
