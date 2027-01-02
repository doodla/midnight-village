# This phone's settings (`frontend/lib/features/settings`)

A cog at the bottom left of every screen opens what this phone is set to.
`PhoneSettings` keeps it; `HomeGate` holds the `SettingsLayer`.

- **A new setting is one more row in `settingRows`**, only where it does something.
- **The sheet is a layer, not a route**: `BackPolicy.place` and `mayReloadNow` do not know of it. Open, it
  takes the screen's foot (`FootTaken`) and Back (`BackMute`).
- **While a face is up the cog is away** (`FacesUp`); the sheet stays under the screen's title and clock (`ScreenHead`).
- **On 08 "Sound" is the horn's** (`Sounds.heard`).
- **Movement is `MediaQuery.disableAnimations`** (`LessMovement`, `ChosenMovement`); vibration is `Haptics`.
