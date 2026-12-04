# MSAA zoom pictures (issue #321)

Each picture is the same spot of the Table screen, eight times bigger, pixel for pixel:
the live app (`/`) on the left, the `/next-msaa/` try-it link on the right.

- `msaa-zoom-torn-edge.png`: the torn bottom edge of the code card.
- `msaa-zoom-small-text.png`: the small "Code" label on paper.
- `msaa-zoom-sigil.png`: the player's sigil beside their name.

Taken as screenshots from the local try-it smoke server (`frontend/tool/web_smoke/try_it.cjs`
serves the build), at 411x915 with device pixel ratio 2.625, one guest at a new table.
Headless Chrome draws WebGL in software (SwiftShader), so a phone's GPU may differ.

What changed, counting pixels that moved by more than 8 of 255: torn edge 54 of 3,840,
small text 7 of 4,000, sigil 81 of 5,184 (at most 38 of 255). The text is drawn alike;
the difference is along the drawn edges.
