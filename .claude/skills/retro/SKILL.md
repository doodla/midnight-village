---
name: retro
description: After a helper went far past its call budget or was sent back by review, and about one helper session in five: its session read, its findings filed as issues. Give it the agent id.
---

# Retro

About one helper session in five, those where something went wrong first. The target is what
helpers work in.

1. **Read what it did**: its transcript,
   `~/.claude/projects/<the lead's project folder>/<the lead's session id>/subagents/agent-<agent id>.jsonl`
   (the agent id is in its worktree's name), then its hand-over and its review.
2. **Answer all seven**, each with a finding or "none found":
   - **Navigation**: a file it could not find, a hidden link between files.
   - **Automated checks**: read `just check` and the workflows first; a check that already
     exists but sits unwired or silently broken is the finding, not a reinvention.
   - **Rules for the reviewer**: a mechanical mistake (a fixed pattern, a banned call, a file
     in the wrong place) gets a deterministic check; a judgement call goes to the reviewer,
     who has the least to hold in its head.
   - **Standing instructions that should be a check**: a line in a CLAUDE.md, an agent or a
     brief that a check could hold.
   - **Tool economy**: expensive calls (a file read whole, pictures one by one, a long log,
     a wait over five minutes).
   - **No-ops**: instructions that changed nothing it did.
   - **Information it could not reach**: a log, a database, a picture, a decision.
3. **Candidates, most severe first.** Each improves something that exists or, if new, passes
   `docs/claude-architecture.md`, "Adding a check"; else it is dropped with its reason.
4. **File the ones worth building**: friction likely to come back. Drop the rest with a reason.
   The owner hears only what changes for them.

Done when all seven are answered and every candidate is an issue or dropped with its reason.
