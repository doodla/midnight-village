# The village board

Two kinds of picture stand here. The painted ones were made with openai/gpt-image-2 from
our own drawings as references, composed by our own script. No other source.

- `dusk_*`, `night_*`, `day_*`, `sunset_*`: the whole board in one light, for three phone shapes,
  at two pixels a point: one clean painting of the board, lit by our script with
  each hour's own light, so nothing but the light differs between them.
- `roofs_*`: the strip of roofs cut out of the same picture, which the moon
  passes behind.
- `moon`: laid over the board by the app.
- `lamp_*`: the lantern alone with its halo, off its bracket, in each hour's light, laid over the board by
  the app; bracket and pool of light are in the board.
- `windows/*`: a lit window, 120 pixels with its frame in the middle 64, with each token's own sign
  (`../tokens/`) cut dark into its glass by our script.

The ten houses and the hill behind them are two paintings by the same model, from our own board
and row of houses. Our script cuts each house out, sets it on the hill and lights it from the
hour's side. What was asked for: ten different houses in one row in the board's own hand (slate,
old timber, plaster), one window each, plain light, no outline, on flat green; then the same
picture without the houses.

The paper pieces were made by no image model: `frontend/tool/board_papers.py` cuts them from the
app's own paper, torn edge, grain and shadow, and holds the list of their sizes and papers. Run it
again after a card back changes.

- `eye_*`, `moon_80x100`, `quilt_*`, `teeth_*`, `window_*`: the card backs the players choose from
  (`../scenes/card_back_*`), each on a card with its rim.
- `front_*`: the blank front of the viewer's own card.
- `sign_*`: the paper under a friend's name and under "Center". `own_*`: the one under "You".
- `title_*`: the paper at the top of the board.
