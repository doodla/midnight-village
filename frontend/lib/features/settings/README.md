# This phone's settings (`frontend/lib/features/settings`)

A cog at the bottom left of every screen opens a sheet of paper with what this phone is set to. It is the
phone's, never the table's or the game's: nothing here is sent, and nothing of the game is shown.

| Part | File |
|---|---|
| What is set, and kept on this phone | `frontend/lib/features/settings/phone_settings.dart` (`PhoneSettings`, read once at start) |
| Movement: what the app draws | `frontend/lib/features/settings/presentation/less_movement.dart`: `MediaQuery.disableAnimations` for the whole app; the phone's own setting until the player chooses |
| Movement: Flutter's own animations | `ChosenMovement` in `frontend/lib/core/host/app_binding.dart`, the app's binding: they ask it and never the page; the same choice |
| Sound | `Sounds` in `frontend/lib/design_system/feel/sounds.dart`, never here: the row listens to `Sounds.heard` and taps `Sounds.turnHeard`. That is 02's switch (`Sounds.on`, the tune), but on 08 the horn: see below |
| The one place vibration is decided | `Haptics` in `frontend/lib/design_system/feel/haptics.dart`; which phones can, `frontend/lib/core/host/vibration.dart` |
| The cog and the sheet over every screen | `frontend/lib/features/settings/presentation/settings_layer.dart`, put round the screens once, in `HomeGate` |
| The cog itself | `frontend/lib/features/settings/presentation/settings_opener.dart`: one piece, so it can move |
| The rows | `settingRows` in `frontend/lib/features/settings/presentation/settings_sheet.dart` |

- **A new setting is one more row in `settingRows`**, there only where it does something on this phone.
- **"Sound" is there only at a table, on a phone that can sound** (`Sounds.available`): `Sounds.on` is always off where there is no table, so on 01 the row would do nothing.
- **"Vibration" turned on gives one light sample**, turned off nothing; on a night screen it stays still, by `Haptics`' own rule
  (`HomeGate` tells the layer which screens are the night's).
- **The sheet takes nothing from the screen under it**: it is a layer, not a route or a screen, so `BackPolicy.place` and `mayReloadNow`
  do not know of it. While it is open the screen's foot is away (`FootTaken`) and its answers to Back are muted (`BackMute`).
- **What lies under the open sheet is out of reach** for a finger and a screen reader. The sweep's rules leave it out by `FootTaken`
  (`inFront`, `frontend/test/helpers/in_front.dart`), and `underSettingsProblems` there holds that it really is.
- **A double tap that closes it does nothing more**: for a double tap's length (300 ms) a tap where the closing one fell does
  nothing. A tap elsewhere and any hold on the board count at once.
- **What a screen draws over itself is under the sheet too** (a held face, a night result, the card flying to 06): the screens have an
  overlay of their own inside the layer (`Overlay.wrap`). A dialog or a sheet of the screen's is a route, over all of it.
- **While a face is up the cog is out of sight and takes no press**: every `HoldToReveal`, and a card carried over from the night's board to the morning (`NightCardOver`), tells `FacesUp`
  (`frontend/lib/design_system/primitives/face_up.dart`). A sheet already open keeps its cog and "Close".
  A night's card that opens only in the morning lies clear of the foot: the cog stays and answers.
- **The sheet and the dimming stay under the screen's title and clock**: a screen's title stands in a `ScreenHead`
  (`frontend/lib/design_system/primitives/screen_head.dart`); one with none, or with a face over it
  (`OverHeads`), is dimmed from the top.
- **One sheet at a time**: a screen's own sheet (02's name, a card on 03) lies over the cog and closes the settings if two fingers opened both;
  the second tap of a double tap that closed it never opens the settings.
- **The cog and "Close" are outside every screen's foot**, so what holds a foot for a moment after a change never holds them.
- The corner is kept free by `FootRow` (`frontend/lib/design_system/primitives/foot_row.dart`), which every screen's foot is laid out by.
- **On 08 the soundboard's horn stands at the right as the cog does at the left** (`SquareFoot.beside`). Its strip closes as the sheet opens,
  also when a screen reader opens it; a finger that slides off the cog leaves it open. The horn hangs still with "Less movement" on.
- **On 08 "Sound" is the horn's**: on for every phone not turned off, also one that does not play the tune. One tap takes the horn
  away, one brings it back. A phone that did not play the tune, or gave it up on 02, still does not after that; the one that
  opened the table does.
