# OpenPD2

Play **POWER DoLLS 2 plus DASH** (Kogado Studio, Windows, 1998) and **Advanced POWER
DoLLS 2** (PC-98, 1996) with a new engine built on Godot 4. The engine follows the original
programs' rules, including the random-number generator, the combat formulas and the
computer's AI, and was checked against the original code.

OpenPD2 contains **nothing from the original games**. It reads the data from your own
copy. You need the POWER DoLLS 2 plus DASH CD: the CD image (`.img` / `.cue` / `.ccd` /
`.iso`), a copy of the CD's files, or an installed game folder. Advanced POWER DoLLS 2 is
optional, and is imported on top of it.

> POWER DoLLS © Kogado Studio. OpenPD2 is a fan project, not affiliated with or endorsed
> by Kogado Studio.

## Status

Both games can be played from the title to their endings:
- **POWER DoLLS 2 plus DASH**: its 22 missions, as campaigns or one at a time;
- **Advanced POWER DoLLS 2**: its 17 missions in three campaigns (Grand Cross, Deadfall,
  P-Works), shown in the Windows game's screens;
- the briefings, equipment and sortie screens, battles, mission events, debriefings, saves,
  openings, endings, sound and music.

What to expect:
- **The text is in Japanese.** The engine can show English and French, but the translations
  are not part of this repository. Without them, the port's own texts show their internal
  names, such as `UI_OPT_LANGUAGE`; the table under "Options" says what they mean.
- There is no ready-made build: you run it from Godot.
- Most of the testing was done by automatic play, not by people, and mostly with squads
  that take little or no damage. Advanced's mission 1-4 has not been won that way yet.
  Reports are welcome.
- Advanced's template menu on the equipment screen is missing.

## 1. Import your game

Needs Python 3.10 or later. From this folder:

```
python -X utf8 importer/pd2_import.py "path/to/Power Dolls 2+dash.cue"
```

The importer checks `Pd2.exe` against `importer/versions.json`, and accepts only the
original Windows CD release. It writes to Godot's user folder for OpenPD2:
- Windows: `%APPDATA%\Godot\app_userdata\OpenPD2\import`
- Linux: `~/.local/share/godot/app_userdata/OpenPD2/import`

**Advanced POWER DoLLS 2** (optional). Give the folder that holds the nine floppy images
(`.fdd` / `.vfd`, each zipped or not), their files, or the installed game:

```
python -X utf8 importer/adv_import.py "path/to/the floppy images"
```

**Music** (optional):
- The CD tracks are imported when the source is the CD image. With another source, add
  `--cd "path/to/image"` to `pd2_import.py`.
- The MIDI music needs [FluidSynth](https://www.fluidsynth.org/), on the PATH or given to
  either importer with `--fluidsynth`. Outside Windows, also give a SoundFont with
  `--soundfont`.
- Advanced's FM music needs the Python package `numpy`.
- With `numpy` and `soundfile`, the CD and MIDI music is stored as OGG; otherwise as WAV,
  which takes more space.
- If you own Advanced's Windows CD, `adv_import.py --windows "path/to/image"` adds its
  recorded music.

## 2. Run

Open `godot/` in Godot 4.7 and press Play. Advanced is in the title's START list once it is
imported (`UI_ADVANCED`; `UI_OPENING` is the opening).

The game is played with the mouse, as the original: a left click selects or acts, and a right
click opens the selected unit's commands or cancels.

The port adds these keys in battle:

| Key | Action |
|---|---|
| E | End the turn |
| W | Withdraw |
| Tab | Next unit (Advanced: the unit list) |
| Esc | System menu (saves) |
| M | Move |
| F / A / Q | Fire / aimed fire / anti-air fire |
| S / C | Search / conceal |
| K | Carry or release |
| I | The mission's own command |
| G / P | Weapon slot / machine status |

In Advanced, only E, W, Tab and Esc work.

### Options

OPTIONS on the title opens the port's own settings:

| Shown as | Setting |
|---|---|
| `UI_OPT_LANGUAGE` | Language |
| `UI_OPT_WINDOW` | Window size or full screen |
| `UI_OPT_PACE` | Battle pace: as the game, fast, fastest |
| `UI_OPT_AUTO_TEXT` | Messages go on by themselves |
| `UI_OPT_MUSIC`, `UI_OPT_SFX` | Music and sound volume |
| `UI_OPT_SOURCE` | Music: CD, MIDI, or ask at the start |
| `UI_OPT_ADV_MUSIC` | Advanced's music: MIDI, FM, CD or its Windows recordings |
| `UI_OPT_LOGOS` | Play or skip the logos at the start |
| `UI_OPT_MAP_WINDOW` | Battle map: full, or the game's 8 x 10 hexes |
| `UI_OPT_MAP_ZOOM` | The wheel zooms the map; a right or middle drag moves it |
| `UI_OPT_FIX_BUGS` | Correct the original's known bugs (off: kept as they are) |
| `UI_OPT_RULES` | AI and combat rules: each game's own, Plus Dash's or Advanced's |
| `UI_OPT_STRIKE` | Advanced's hidden strike event (missions 1 and 2), which a file on the original disk turned on |

### Translations

The engine looks for CSV files (`keys,en,fr`) in `godot/translations/`, in `translations/`
next to the `import` folder above, or in the folder named by `PD2_TRANSLATIONS`.

### Check the installation

This loads every Plus Dash mission and plays two turns, without a window. The first command
prepares the project, and is needed only if it was never opened in Godot:

```
godot --headless --path godot --import
godot --headless --path godot -s tests/smoke_battle.gd
```

## How it is built

- `importer/`: `pd2_import.py`, `adv_import.py` and the format readers in `formats/`. They
  read the CD's ISO 9660 track, the InstallShield `data.z`, the PC-98 floppy images, the
  `.PCK` / `.SLD` archives, the map layers, and the record tables in the programs.
- `godot/core/`: the rules, pure GDScript with no UI. The game state is laid out like the
  original's memory, so each rule reads the same bytes the game reads. The core is a
  line-for-line port of the project's Python reference implementation. That
  implementation was checked against the original code under emulation, and the port is
  checked against it case by case. The reference and its checks are not part of OpenPD2.
- `godot/ui/`: the title, the briefing, equipment and sortie screens, the battle and the
  debriefing.
- `docs/RULES.md`: the rules, written out.

## Licence

GPL-3.0 (see `LICENSE`).
