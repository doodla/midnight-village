# The village board

Two kinds of picture stand here. The painted ones were made with openai/gpt-image-2 from
our own drawings as references, composed by our own script. No other source.

- `dusk_*`, `night_*`: the whole board in one light, for three phone shapes,
  at two pixels a point: one clean painting of the board, lit by our script with
  each hour's own light, so nothing but the light differs between them.
- `roofs_*`: the strip of roofs cut out of the same picture, which the moon
  passes behind.
- `moon`, `lantern`: laid over the board by the app.

The paper pieces were made by no image model: `frontend/tool/board_papers.py` cuts them from the
app's own paper, torn edge, grain and shadow, and holds the list of their sizes and papers. Run it
again after a card back changes.

- `eye_*`, `moon_80x100`, `quilt_*`, `teeth_*`, `window_*`: the card backs the players choose from
  (`../scenes/card_back_*`), each on a card with its rim.
- `front_*`: the blank front of the viewer's own card.
- `sign_*`: the paper under a friend's name and under "Center". `own_*`: the one under "You".
- `title_*`: the paper at the top of the board.
- `glow`: the lantern's light on the cloth.

The end's own pieces are laid on the board when the votes are in:

- `sprig`: the leaves on a winner's card, cut from the banner's paper (`../end/banner.webp`).
- `banner_plain`: the same banner with its paper turned grey by our script, for an end nobody wins.
- `rope`, `hank`: a straight strip of rope, and the coil on its nail, made for this game. Under the
  strip, in the same file, lies its shadow, made from it by our script.
