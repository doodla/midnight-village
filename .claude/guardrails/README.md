# Guardrails

Claude Code hooks that keep agents on track in unattended runs.

Every hook goes through `runner.py`. It runs the enabled rules from `config.toml`
and can only **deny**, **warn** (add context for the agent), or stay **silent**,
never `allow` (that could skip auto mode's own checks) or `ask` (nobody is there to answer).

## Rules

| Rule | Does |
|---|---|
| `repo_agents_only` | A spawn names a project `.claude/agents/` definition whose `tools:` has no `mcp__`; any other (built-in, user, plugin, untyped, fork) carries the lead's connectors. |
| `subagent_connectors` | A subagent's `mcp__` call (its input has `agent_id`) is refused; the lead's goes. |
| `subagent_model_effort` | A spawn pins `model` (one of `allowed_models`, by family) and `effort`, in the call or its definition. No forks unless `allow_forks = true`. |

## Operating

- **Modes**: `enforce` denies, `warn` tells the agent and lets the call through, `off` skips.
- **Rule crashes**: `on_error = "closed"` reports the crash at the rule's mode; `"open"` only logs it.
- **Runner crashes** (bad stdin or `config.toml`, Python before 3.11): it prints what broke and exits 2, which blocks
  the call, except a lead's `mcp__` call, which goes. `GUARDRAILS_OFF=runner` lets it through (`GUARDRAILS_OFF=rule_a,rule_b` turns rules off).
  If `python3` is missing, `onFailure: "block"` in `settings.json` blocks.
- **Decision log**: every warn and deny goes to `logs/decisions.jsonl` (gitignored), or `$GUARDRAILS_LOG`.

## Adding a rule

1. Add `rules/<name>.py` with `EVENTS`, optional `TOOLS` (or `TOOL_PATTERN`), and `check(hook, opts) -> list[str]` (empty means fine).
2. Add `[rules.<name>]` to `config.toml`, starting with `mode = "warn"`.
3. Route that event and those tools to the runner in `.claude/settings.json` (a test checks the PreToolUse matcher).
4. Add tests and run `just test-guardrails`.

`runner.render` only implements PreToolUse output; add other events' shapes with their first rule.
