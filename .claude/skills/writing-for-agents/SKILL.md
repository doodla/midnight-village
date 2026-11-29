---
name: writing-for-agents
description: Writing for agents. Use when creating or editing a skill, an agent definition, a CLAUDE.md, or a document a brief quotes.
---

# Writing for agents

One set of levers for every document an agent reads, so it takes the same process every run.
Done when every line you wrote or touched has passed each lever below.

**Context pointer.** A line in context that names material outside it and says when to reach
it: a skill's description, a CLAUDE.md line naming a doc. Its wording, not its target, decides
whether the agent gets there: sharpen the wording before inlining the material. Front-load the
leading word; one trigger per branch (synonyms are one branch twice); cut what the body says.

**The two loads.** Context load: what sits in the window every turn (a CLAUDE.md line, a
model-invoked skill's description); here it is measured by `tool/context_budget.py`. Cognitive
load: what the owner must remember exists; spend it where his judgement matters. A skill only
he starts (`disable-model-invocation: true`) pays no context load, and its description is a
one-line summary for him.

**Information hierarchy.** In-file steps, then in-file reference, then disclosed reference
behind a pointer. Progressive disclosure: inline what every branch needs, disclose what only
some reach. Co-location: a concept's definition, rules and caveats under one heading. Sprawl:
too long even when every line is live; cure it by disclosing and splitting by branch.

**Completion criterion.** Every step ends on one that is checkable and exhaustive: "every
actor has a story or a line saying why none", where "write the stories" invites premature
completion. Sharpen the bound first; hide later steps only across a real hand-off. Demand
drives legwork: "every rule applied" binds flat reference as "every step done" binds steps.

**Leading word.** A compact word the model already knows (frontier, tracer bullet, relentless),
repeated as a token and defined once, so it anchors the same behaviour wherever it appears.
Reach for an existing word before coining one; collapse a phrase repeated at several sites into
one word.

**Negation.** A prohibition puts the forbidden behaviour into context. Prompt the positive:
"write one-line comments". A prohibition only as a hard guardrail, paired with its positive
target.

**Pruning.**
- Single source of truth: each meaning in one place. Duplication costs tokens and lifts a
  meaning above its rank.
- The environment is a source of truth (the justfile, a script's docstring or `--help`, the
  folder layout, what `just brief` prints); a document that restates it is a cache, worth its
  load only when the lookup is expensive. Cache what looking cannot find: the reason, the
  gotcha.
- Relevance: a line that never bears on the task, or has gone stale, goes. Unpruned, stale
  layers settle as sediment.
- No-op: a sentence the model already obeys by default. Delete the whole sentence. A leading
  word too weak to beat the default is a no-op too: use a stronger word.
