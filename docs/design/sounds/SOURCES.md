# The soundboard's sounds: where each came from

Recordings from the USC sound effects archive on the Internet Archive. Each source page says
**CC0 1.0 Universal** (<https://creativecommons.org/publicdomain/zero/1.0/>) and states no author. Every page was read
on 24 December 2026.

| Sound (`frontend/assets/sounds/board/`) | What it is | Source page | Recording |
|---|---|---|---|
| `gasp` | a gasp | <https://archive.org/details/Red_Library_Crowds_Indoor_2> | R27-20-Small Crowd Gasps |
| `boo` | a chorus of boos | <https://archive.org/details/Red_Library_Crowds_Indoor_2> | R07-20-Chorus of Boos |
| `crickets` | crickets | <https://archive.org/details/Red_Library_Animals_Misc> | R01-48-Steady Cricket Chirps |
| `drum` | a snare drum roll | <https://archive.org/details/Red_Library_Music> | R16-11-Snare Drum Roll |
| `cat` | a cat | <https://archive.org/details/GOLD_TAPE_12_Animals> | G12-36-Cat-Meows |
| `clock` | one stroke of a clock tower | <https://archive.org/details/GOLD_TAPE_19_20_Bells_Buzzers> | G19-15-Single Clock Tower Hits |
| `door` | a creaking door | <https://archive.org/details/Red_Library_Creaks> | R09-15-Creaky Door |
| `howl` | a wolf's howl | <https://archive.org/details/SSE_Library_ANIMALS> | DOG WILD, Wolf howls with reverb |

Each was cut to at most 2 seconds, starts within 10 ms, made mono at 24 kHz and brought to the same loudness
(-18 LUFS), then saved twice: `.ogg`, and `.m4a` for a browser that cannot read the first.

A sound whose licence cannot be shown does not go in. To drop one: its line in `Sounds.board`, its two files, its
shape (`sound_shapes.dart`), its name (`SpokenCopy.soundNames`) and its row here; a test names whatever is left over.
