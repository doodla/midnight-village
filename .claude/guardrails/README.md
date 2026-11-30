# Guardrails

Every hook here goes through `runner.py`: it runs the rules on in `config.toml` and only **denies**,
**warns** (adds context) or stays **silent**; never `allow` (it could skip auto mode's checks) or `ask` (nobody answers).

## Rules

| Rule | Does |
|---|---|
| `repo_agents_only` | A spawn names a project `.claude/agents/` definition whose `tools:` has no `mcp__`; any other (built-in, plugin, fork) has the lead's connectors. |
| `subagent_connectors` | A subagent's `mcp__` call (its input has `agent_id`) is refused; the lead's goes. |
| `subagent_model_effort` | A spawn pins `model` (one of `allowed_models`, by family) and `effort`, in the call or its definition, never dearer than the definition's. No forks unless `allow_forks = true`. |

## Operating

- **Modes**: `enforce` denies, `warn` tells and lets through, `off` skips.
- **Rule crashes**: `on_error = "closed"` reports the crash at the rule's mode; `"open"` only logs it.
- **Runner crashes** (bad stdin or `config.toml`, Python before 3.11): it says what broke and exits 2, blocking the call
  (a lead's `mcp__` call goes). `GUARDRAILS_OFF=runner` lets it through; `GUARDRAILS_OFF=rule_a,rule_b` turns rules off.
  No `python3`: `onFailure: "block"` blocks.
- **Decision log**: each warn and deny: `logs/decisions.jsonl` (ignored by git) or `$GUARDRAILS_LOG`.

## Adding a rule

1. Add `rules/<name>.py` with `EVENTS`, optional `TOOLS` (or `TOOL_PATTERN`), and `check(hook, opts) -> list[str]` (empty means fine).
2. Add `[rules.<name>]` to `config.toml`, starting with `mode = "warn"`.
3. Route that event and those tools to the runner in `.claude/settings.json` (a test checks the PreToolUse matcher).
4. Test it: `just test-guardrails`.

`runner.render` shapes PreToolUse output only; add another event's with its first rule.
