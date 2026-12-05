# Design partner, round 1 (3 December 2026): rough moving mocks

Everything here is ROUGH: real screens and the game's own art, moved by hand in a browser page
(`source/`), filmed at phone size. No new art was generated. Nothing is built in the app.

## Scenes between phases (spec #272): one family, the sky turns on a paper stage

Each film plays the change three times: real speed (1 second), held (a slow server), slow motion.

| Film | Night to day | The game starts |
|---|---|---|
| 1 Pop-up: the screen's pieces fold flat where they stand, the sky turns behind them, the next screen's pieces stand up | `scene-dawn-1.mp4` | `scene-dusk-1.mp4` |
| 2 Houses close: a sky drops a short way from the top, two rows of roofs close from the sides, then open | `scene-dawn-2.mp4` | `scene-dusk-2.mp4` |
| 3 The sky pulls across: the sun or moon crosses the top and a torn paper edge follows it across the screen | `scene-dawn-3.mp4` | `scene-dusk-3.mp4` |

The pop-up direction on the other three hard changes: `scene-vote-1.mp4` (the vote opens: day to day, the sun steps on, no new sky),
`scene-end-1.mp4` (the vote ends: the sun goes down, the sky reddens), `scene-again-1.mp4` (Play again: the red sky gives way to night, the moon comes round).

## Waiting signs

`waits-today.png` and `waits-today.mp4`: every sign a player sees today.
`waits-A.mp4` one lantern, swinging; `waits-B.mp4` moths at the lantern; `waits-C.mp4` a crow carries it.
Each shows four places: loading, a tap on its way, not sent, the server lost.

`source/` needs the stills from `just screens` and the art from `docs/design/art/` copied beside it.

## Round 2 (the lead's pick: pop-up with the sky turning in the top band; one lantern)

`round2-scene-dawn.mp4`, `round2-scene-dusk.mp4`, `round2-scene-end.mp4`: each plays twice at real speed, then once held.
The screen's parts fold flat where they stand; one disc leaves, a sheet of sky paper turns down from the top edge behind
the roofs, one disc arrives; the next screen's parts stand up. No tear, no wipe, one disc at a time.
`round2-lantern.mp4`: the server lost with the table still showing (the lantern is let down from the header, goes out,
"Try again" alone, relit, drawn back up), then a tap on its way (the button itself lights).

`art/`: made by hand in code (by a throwaway script, since dropped; this branch's history has it), no image model: `sun_warm.png` (cut shapes, the grain of the moon's
own paper), `sky_evening.png`, `sky_reddusk.png`, `sky_night.png` (torn bands, the grain of the dawn sky plate). The roofs
are the dawn picture's own two roof layers; the gallows only in the vote's end.
