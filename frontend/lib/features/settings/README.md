# This phone's settings (`frontend/lib/features/settings`)

A cog at the bottom left of every screen opens a sheet with what this phone is set to;
nothing is sent. `PhoneSettings` keeps it, `HomeGate` puts `SettingsLayer` round the screens.

- **A new setting is one more row in `settingRows`**, only where it does something.
- **The sheet is a layer, not a route**: `BackPolicy.place` and `mayReloadNow` do not know of it. Open, it
  takes the screen's foot (`FootTaken`) and Back (`BackMute`), and nothing under it can be tapped.
- **While a face is up the cog is out of sight and takes no press** (`FacesUp`), on 04 until its button
  is back in reach too; the sheet stays under the screen's title and clock (`ScreenHead`).
- **On 08 "Sound" is the horn's** (`Sounds.heard`), never the tune's.
- **Movement is `MediaQuery.disableAnimations`** (`LessMovement`, `ChosenMovement`); vibration is `Haptics`.
