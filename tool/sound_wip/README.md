# Sound: films and cuts, work in progress

Not wired to any recipe and not meant to merge as it is. `SCRATCH` stands for a working folder
that holds this checkout as `wt`, the scripts in `work`, and wav files decoded from `frontend/assets/sounds/`.

- `fall.cjs`, `heart.cjs`, `night.cjs`, `goon.cjs`, `mem.cjs`, `talk.cjs`: film a web build (`node x.cjs <build>`)
  with the recorded answers in `contract_samples/`, and note when each sound started.
- `cost2.cjs`: frame times in the same films. `len.cjs`: writes a film of 03's lengths from `fall.cjs`.
- `cut*.sh`, `remfilm.sh`: join a film and its sound. `board_*`: where the soundboard's sounds come from, their licences, their cuts.
