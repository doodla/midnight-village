---
name: to-spec
description: When work is larger than one builder, or the owner describes something new: the spec, written from what was already said and published as a GitHub issue. Then `to-tickets`.
---

# To spec

Write from what was already said and what the repo shows. Publish it as a GitHub issue titled
`Spec: <name>`, shaped like #232. Done when every section below is filled and the issue is up.

**Problem.** What goes wrong today, from the side of the person it happens to (a player, the
owner). The repo and its issues are public: put the owner's words in your own.

**Solution.** What changes for them, from the same side.

**Stories.** Walked by who is there: "As <who>, I want <what>, so that <why>", each marked
covered (where: a ticket, a test) or open. For the game: the player holding the phone, the
host, a guest, someone who joins late or whose phone slept, the person sitting next to you, the
table, the owner judging it. For tool work: the builder, the builder sent back, the reviewer,
the lead, the owner. Done when everyone on the list has a story or a line saying why none.

**Decisions.** What was decided and why, in words: paths and code go stale. A snippet only
where it carries a decision more precisely (a state table, a data shape), trimmed to it.

**Where it is tested.** The highest place that exists: the play-through, the screen sweep,
contract samples, recorded breaks; a new kind of test only where none of these sees it. Your
decision, written here.

**Acceptance.** The faults it must catch, or the pictures the owner will see. Done when every
story marked covered is held by one of them.

**Out of scope.** What it does not do, and the stories left open on purpose.
