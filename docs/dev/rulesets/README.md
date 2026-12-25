# Rules on the live branches

`live-server` and `live-app` are what Vercel deploys from: whatever lands there serves the
players and migrates the one shared database. Only the release job may move them
(`.github/workflows/deployed-check.yml`, `tool/promote_live.py`), and only after main's checks
pass. These files make GitHub hold that, not only our own code.

| File | What it does | Who imports it |
|---|---|---|
| `live-branches-step1.json` | Nobody deletes or rewinds a live branch. No way through, not even for the release job. | The owner. Not on GitHub on 24 December 2026. |
| `live-rehearsal.json` | Step 2, aimed at the scratch branch `live-rehearsal`. | The owner, step 5 below. |
| `live-branches-step2.json` | Nobody but the release job's key moves a live branch at all. | The owner, step 7 below, after the rehearsal passed. |
| `spec-branches.json` | A `spec/<name>` moves by green pull request. | The owner, as step 5. |

The two steps are separate rulesets on purpose: the key may pass step 2, but step 1 has no way
through, so even the key can only move a live branch forward.

## The owner's steps

1. GitHub, Settings, Environments, New environment `live`. Deployment branches: Selected, add `main`.
2. On your computer, in the project folder, run `tool/make_live_key.sh`. It shows two blocks.
3. Settings, Deploy keys, Add: paste block 1, tick "Allow write access".
4. Environments, `live`, Add secret `LIVE_DEPLOY_KEY`: paste block 2.
5. Settings, Rules, Rulesets, New, Import: `live-branches-step1.json`. Create. Then `live-rehearsal.json` the same way.
6. Actions, "Live Branches Rehearsal", Run workflow. Wait for green and three PASS lines.
7. Only then import `live-branches-step2.json` the same way, and delete the rehearsal ruleset.

## Why a deploy key

A required check is matched by its name, so a workflow on any branch can post a green one; a
check rule would not stop `git push origin <unmerged commit>:live-server`. "Restrict updates"
with the release job's deploy key as the only way through does: the key lives in the
environment `live`, which only jobs on `main` may use, and `main` changes only by a green pull
request. Until the owner adds the key, the job pushes with its token as before.

A missing, wrong or read-only key, or an environment that does not allow `main`, refuses the
push: the run is red, `tool/promote_live.py` says so and points here, nothing moves, and players
keep the last good build.

## The rehearsal

`tool/rehearse_live_rule.py` (workflow `live-rehearsal.yml`, on `live-rehearsal`) checks that the
key moves the branch forward to main, and that the workflow's own token is refused both for a
commit main never had and for main's own commit. It also proves what GitHub's docs leave open:
that a personal repository accepts a deploy key as a bypass actor from an imported file, that a
job on a branch the environment does not allow gets no secret, and that a ruleset refusal says
`GH013`. It does not prove that the key moves only to a green main: that is
`tool/promote_live.py`'s job.
